import QtQuick
import Quickshell
import Quickshell.Io
import "../../components"
import "../../components/IconSource.js" as IconSource
// Omarchy's own menu model: parsing, merging your overrides, conditions,
// labels, and search ranking all behave exactly like its menu.
import "file:///usr/share/omarchy/shell/plugins/menu/MenuModel.js" as MenuModel
import "file:///usr/share/omarchy/shell/services/AppSearch.js" as AppSearch

// The Omarchy menu in the island: Omarchy's default menu merged with your
// ~/.config/omarchy/extensions/omarchy-menu.jsonc. Enter (or →) opens a
// submenu or runs an entry; Esc, ←, or Backspace on an empty search goes
// back (Esc at the top closes). Searching covers the current menu and
// everything under it, showing where each result lives.
ListPicker {
  id: menu
  // Its search takes pictures pasted in, for Ask (when it asks from here).
  takesImages: activeMenu === "root" && host.addons.isEnabled("ask") && !!host.addons.option("ask", "menuSearch")
    && !!host.addons.root("ask") && host.addons.root("ask").takesPictures
  placeholder: activeMenu === "root"
    ? (host.addons.option("ask", "menuSearch") ? ["Search"].concat(host.addons.launcherHints).join(" or ") : "Search")
    : MenuModel.pathFor(items_, activeMenu)
  emptyText: "Nothing matches"
  // 36 px rows, 2 px apart, lit one at a time: the pointer moves the
  // keyboard's selection rather than lighting a second row.
  rowHeight: 36
  rowGap: 2
  rowRadius: 8
  hoverSelects: true
  visibleRows: 9
  items: rows
  onChosen: function(entry) { if (entry && entry.addonRow) entry.run(); else activate(entry) }
  onKeyFilter: function(event) {
    var empty = query === ""
    if (event.key === Qt.Key_Escape && activeMenu !== "root") { goBack(); event.accepted = true }
    else if (empty && (event.key === Qt.Key_Backspace || event.key === Qt.Key_Left) && activeMenu !== "root") { goBack(); event.accepted = true }
    else if (empty && event.key === Qt.Key_Right && selected && (selected.kind === "menu" || selected.kind === "link")) { activate(selected); event.accepted = true }
  }
  onActiveChanged: {
    if (!active) {
      providerQueue = []
      return
    }
    var route = MenuModel.resolveRoute(items_, itemOrder, host.menuRoute || "root")
    activeMenu = MenuModel.item(items_, route) ? route : "root"
    navStack = []
    evaluateGuards()
    loadProvider(activeMenu, true)
  }
  onQueryChanged: if (active && query.trim()) loadProvidersForSearch()

  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  property var launcher: null

  // ---------- Menu data ----------

  property var defaultItems: []
  property var userItems: []
  property var items_: ({})
  property var itemOrder: []
  property var whenResults: ({})
  property var checkedResults: ({})
  property var disabledResults: ({})
  property bool guardsPending: false

  FileView {
    path: menu.omarchyPath + "/default/omarchy/omarchy-menu.jsonc"
    watchChanges: true
    printErrors: false
    onLoaded: { menu.defaultItems = MenuModel.parseMenuJsonc(text()); menu.rebuild() }
    onFileChanged: reload()
  }
  FileView {
    path: menu.host.home + "/.config/omarchy/extensions/omarchy-menu.jsonc"
    watchChanges: true
    printErrors: false
    onLoaded: { menu.userItems = MenuModel.parseMenuJsonc(text()); menu.rebuild() }
    onLoadFailed: { menu.userItems = []; menu.rebuild() }
    onFileChanged: reload()
  }

  function rebuild() {
    providerRevision++
    loadedProviders = Object.create(null)
    providerQueue = []
    var merged = MenuModel.mergeMenuSources(defaultItems, userItems)
    items_ = merged.items
    itemOrder = merged.itemOrder
    mergeApps()
    evaluateGuards()
    if (active) {
      loadProvider(activeMenu)
      if (query.trim()) loadProvidersForSearch()
    }
  }

  readonly property bool searchApps: !!host.settings.menuApps && !!launcher && typeof MenuModel.mergeAppRows === "function"
  readonly property var hiddenApps: launcher ? launcher.hiddenIds : ({})
  onSearchAppsChanged: mergeApps()
  onHiddenAppsChanged: mergeApps()
  Connections {
    target: DesktopEntries.applications
    function onValuesChanged() { menu.mergeApps() }
  }
  function mergeApps() {
    if (typeof MenuModel.mergeAppRows !== "function") return
    var rows = []
    if (searchApps) {
      var hidden = hiddenApps
      AppSearch.sortedEntries(DesktopEntries.applications.values || [], "", function(entry) {
        return !!hidden[String(entry.id || "")]
      }).forEach(function(row) {
        var app = row.entry
        var appId = String(app.id || "")
        if (!appId) return
        var subtext = AppSearch.entrySubtext(app)
        var aliases = subtext ? [subtext] : []
        try {
          if (app.keywords && typeof app.keywords.join === "function") aliases = aliases.concat(app.keywords)
        } catch (e) { }
        rows.push({ id: "apps." + appId, parent: "apps", kind: "app", icon: "", appIcon: String(app.icon || ""),
          appId: appId, label: AppSearch.entryName(app), title: "", target: "", description: subtext,
          action: "", provider: "", aliases: aliases, when: "", checked: "", order: 0 })
      })
    }
    var merged = MenuModel.mergeAppRows(items_, itemOrder, rows)
    items_ = merged.items
    itemOrder = merged.itemOrder
  }

  // `when` (show/hide) and `checked` (✓) conditions, run as one batch the
  // way Omarchy's menu does. A row only hides on an explicit false.
  Process {
    id: guardProc
    property string collected: ""
    stdout: SplitParser { onRead: function(data) { guardProc.collected += data + "\n" } }
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0 || exitStatus !== 0) return
      var nextWhen = ({}), nextChecked = ({}), nextDisabled = ({})
      guardProc.collected.split("\n").forEach(function(line) {
        line = line.trim()
        var colon = line.lastIndexOf(":")
        if (colon < 0) return
        var value = line.substring(colon + 1) === "1"
        var rest = line.substring(0, colon)
        var tagAt = rest.lastIndexOf(":")
        if (tagAt < 0) return
        var id = rest.substring(0, tagAt), tag = rest.substring(tagAt + 1)
        if (tag === "w") nextWhen[id] = value
        else if (tag === "c") nextChecked[id] = value
        else if (tag === "d") nextDisabled[id] = value
      })
      menu.whenResults = nextWhen
      menu.checkedResults = nextChecked
      menu.disabledResults = nextDisabled
      if (menu.guardsPending) Qt.callLater(function() { menu.evaluateGuards() })
    }
  }
  function evaluateGuards() {
    // Process ignores a command change while it is running, so a second
    // evaluation has to wait for the batch in flight rather than be dropped.
    if (guardProc.running) {
      guardsPending = true
      return
    }
    guardsPending = false
    var script = MenuModel.guardScript(items_)
    if (!script) {
      whenResults = ({})
      checkedResults = ({})
      disabledResults = ({})
      return
    }
    guardProc.collected = ""
    guardProc.command = ["bash", "-lc", script]
    guardProc.running = true
  }

  // ---------- Providers (submenus filled at runtime) ----------

  property int providerRevision: 0
  property var providerQueue: []
  property var loadedProviders: Object.create(null)

  function shellQuote(value) { return "'" + String(value).replace(/'/g, "'\\''") + "'" }
  readonly property var providers: ({
    "fonts": {
      script: "set -o pipefail; current=$(omarchy-font-current 2>/dev/null); omarchy-font-list 2>/dev/null | while read -r f; do [[ -z $f ]] && continue; printf '%s\\t%s\\t%s\\n' \"$f\" \"$f\" \"$current\"; done",
      icon: "",
      actionFor: function(value) { return "omarchy-font-set " + menu.shellQuote(value) }
    },
    "power-profiles": {
      script: "set -o pipefail; current=$(powerprofilesctl get 2>/dev/null); omarchy-powerprofiles-list 2>/dev/null | while read -r p; do [[ -z $p ]] && continue; printf '%s\\t%s\\t%s\\n' \"$p\" \"$p\" \"$current\"; done",
      icon: "󰐋",
      actionFor: function(value) { return "omarchy-powerprofiles-set autodetect " + menu.shellQuote(value) }
    }
  })
  Process {
    id: providerProc
    property string menuId: ""
    property string providerKey: ""
    property int revision: 0
    property string collected: ""
    stdout: SplitParser { onRead: function(line) { providerProc.collected += line + "\n" } }
    onExited: function(code, status) {
      if (providerProc.revision === menu.providerRevision) {
        // A failed run counts as loaded too, so search doesn't retry it on
        // every keystroke; opening its submenu still refreshes it.
        menu.loadedProviders[providerProc.menuId] = true
        if (code === 0 && status === 0)
          menu.mergeProviderRows(providerProc.collected, providerProc.menuId, providerProc.providerKey)
      }
      Qt.callLater(menu.startNextProvider)
    }
  }
  function loadProvider(id, refresh) {
    var entry = MenuModel.item(items_, id)
    if (!entry || !Object.prototype.hasOwnProperty.call(providers, entry.provider)) return
    if (refresh) delete loadedProviders[id]
    if (loadedProviders[id] || providerQueue.indexOf(id) !== -1) return
    if (providerProc.running && providerProc.menuId === id && providerProc.revision === providerRevision) return
    providerQueue = providerQueue.concat([id])
    startNextProvider()
  }
  function startNextProvider() {
    if (providerProc.running || !providerQueue.length) return
    var id = providerQueue[0]
    providerQueue = providerQueue.slice(1)
    var entry = MenuModel.item(items_, id)
    providerProc.menuId = id
    providerProc.providerKey = entry.provider
    providerProc.revision = providerRevision
    providerProc.collected = ""
    providerProc.command = ["bash", "-lc", providers[entry.provider].script]
    providerProc.running = true
  }
  function loadProvidersForSearch() {
    var scope = MenuModel.item(items_, activeMenu) ? activeMenu : "root"
    for (var i = 0; i < itemOrder.length; i++) {
      var entry = MenuModel.item(items_, itemOrder[i])
      if (!entry || !entry.provider || !isVisible(entry)) continue
      if (entry.id === scope || MenuModel.isDescendantOf(items_, entry.id, scope)) loadProvider(entry.id)
    }
  }
  function mergeProviderRows(raw, menuId, providerKey) {
    var spec = providers[providerKey]
    if (!spec) return
    var rows = [], taken = ({})
    String(raw || "").split("\n").forEach(function(line) {
      line = line.trim()
      if (!line) return
      var parts = line.split("\t")
      var label = parts[0] || "", value = parts[1] || parts[0] || "", current = parts[2] || ""
      if (!label) return
      var rowId = menuId + "." + MenuModel.slugify(value)
      while (taken[rowId]) rowId += "-"
      taken[rowId] = true
      rows.push({ id: rowId, parent: menuId, kind: "action", icon: value === current ? "✓" : spec.icon,
        label: label, title: "", target: "", description: "", action: spec.actionFor(value),
        provider: "", aliases: [], when: "", checked: "", order: 0 })
    })
    var merged = MenuModel.swapProviderRows(items_, itemOrder, menuId, rows)
    items_ = merged.items
    itemOrder = merged.itemOrder
  }

  // ---------- Navigation ----------

  property string activeMenu: "root"
  property var navStack: []
  function isVisible(entry) { return MenuModel.isVisible(items_, itemOrder, whenResults, entry, 0) }

  // Newer MenuModel builds slot disabledResults (the `disabled:` guard) into
  // displayRow before the entry, older ones don't. Route through one wrapper
  // so the island runs against either instead of shifting every argument.
  function displayRow(entry, detail, score, section) {
    if (MenuModel.displayRow.length >= 8)
      return MenuModel.displayRow(items_, itemOrder, checkedResults, disabledResults, entry, detail, score, section)
    return MenuModel.displayRow(items_, itemOrder, checkedResults, entry, detail, score)
  }
  // Same for the `disabled:` guard check: older MenuModel builds don't have
  // isDisabled, and their guard script never reports one anyway.
  function entryDisabled(entry) {
    if (typeof MenuModel.isDisabled === "function") return MenuModel.isDisabled(disabledResults, entry)
    return !!(entry && disabledResults[entry.id])
  }

  readonly property var rows: {
    var q = query.trim()
    var active = MenuModel.item(items_, activeMenu) ? activeMenu : "root"
    var list = []
    for (var i = 0; i < itemOrder.length; i++) {
      var entry = MenuModel.item(items_, itemOrder[i])
      if (!entry || entry.id === "root") continue
      if (q) {
        if (!MenuModel.isDescendantOf(items_, entry.id, active)) continue
        if (!MenuModel.matchesQuery(entry, q, isVisible(entry) && !entryDisabled(entry))) continue
        list.push(displayRow(entry, MenuModel.parentPathFor(items_, entry.id), MenuModel.searchScore(items_, entry, q)))
      } else {
        if (entry.parent !== active || !isVisible(entry)) continue
        list.push(displayRow(entry, "", entry.order))
      }
    }
    if (q) list.sort(function(a, b) { return a.score !== b.score ? a.score - b.score : a.path.localeCompare(b.path) })
    var results = list.map(function(r) { r.key = r.itemId; return r })
    return host.addons.searchResults(q, results, host.addons.option("ask", "menuSearch"), active === "root")
  }

  function openMenu(id, push) {
    if (push && id !== activeMenu) navStack = navStack.concat([activeMenu])
    activeMenu = id
    clearSearch()
    loadProvider(id, true)
  }
  function goBack() {
    if (navStack.length) {
      var previous = navStack[navStack.length - 1]
      navStack = navStack.slice(0, -1)
      openMenu(previous, false)
    } else {
      var entry = MenuModel.item(items_, activeMenu)
      openMenu(entry && entry.parent ? entry.parent : "root", false)
    }
  }

  // Close first so the action lands on your session, not the island.
  Process { id: runner }
  function run(command) {
    host.view = "rest"
    runner.command = ["bash", "-lc", "sleep 0.15; " + command]
    runner.startDetached()
  }
  function activate(row) {
    if (!row || row.disabled) return
    // The Apps submenu is a native list in Omarchy's menu; the island's
    // launcher covers it.
    if (row.provider === "apps") { host.view = "apps"; return }
    if (row.kind === "app") { if (launcher) launcher.launch({ id: row.appId }); return }
    if (row.kind === "menu" || row.kind === "link") openMenu(row.target || row.itemId, true)
    else if (row.action) run(row.action)
  }

  row: Component {
    Item {
      id: menuRow
      property var entry: ({})
      property bool selected: false
      // Apps opens the launcher's list, so it reads as a submenu too.
      readonly property bool isMenu: entry.kind === "menu" || entry.kind === "link" || entry.provider === "apps"
      readonly property bool isAddon: !!(entry && entry.addonRow)
      readonly property bool isApp: entry.kind === "app"

      Rectangle {
        id: addonTile
        visible: menuRow.isAddon
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: 28; height: 28; radius: 8
        color: menuRow.isAddon && menuRow.entry.tile ? menuRow.entry.tile : menu.host.theme.fill("subtle")
        Text {
          anchors.centerIn: parent
          visible: menuRow.isAddon && !menuRow.entry.icon
          text: menuRow.isAddon ? String(menuRow.entry.glyph || "") : ""
          color: (menuRow.entry && menuRow.entry.ink) || "#ffffff"
          font.family: menu.host.theme.fontFamily
          font.pixelSize: menu.host.theme.px(15)
        }
        // An addon row's own picture (a logo), in place of its glyph.
        Image {
          anchors.centerIn: parent
          visible: menuRow.isAddon && !!menuRow.entry.icon
          width: 20; height: 20
          source: menuRow.isAddon && menuRow.entry.icon ? menuRow.entry.icon : ""
          sourceSize.width: 48
          sourceSize.height: 48
          fillMode: Image.PreserveAspectFit
        }
      }
      Image {
        id: appIcon
        anchors.centerIn: icon
        width: 20; height: 20
        visible: menuRow.isApp && status === Image.Ready
        source: menuRow.isApp ? IconSource.source(menuRow.entry.appIcon) : ""
        sourceSize.width: 48
        sourceSize.height: 48
        fillMode: Image.PreserveAspectFit
        asynchronous: true
      }
      Text {
        id: icon
        visible: !menuRow.isAddon
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: 18
        horizontalAlignment: Text.AlignHCenter
        text: menuRow.isApp ? "󰀻" : String(menuRow.entry.icon || "")
        opacity: appIcon.visible ? 0 : 1
        color: menu.host.theme.secondary
        font.family: menuRow.entry.iconFont || menu.host.theme.fontFamily
        font.pixelSize: menu.host.theme.px(17)
      }
      Column {
        anchors.left: menuRow.isAddon ? addonTile.right : icon.right
        anchors.leftMargin: 12
        anchors.right: trailing.left
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1
        Text {
          width: parent.width
          text: String(menuRow.entry.label || "")
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: menu.host.theme.text
          font.family: menu.host.theme.textFontFamily
          font.letterSpacing: menu.host.theme.tracking(menu.host.theme.textFontFamily, menu.host.theme.px(14))
          font.pixelSize: menu.host.theme.px(14)
        }
        Text {
          width: parent.width
          visible: text !== ""
          text: String(menuRow.entry.detail || "")
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: menu.host.theme.muted
          font.family: menu.host.theme.textFontFamily
          font.letterSpacing: menu.host.theme.tracking(menu.host.theme.textFontFamily, menu.host.theme.size.subheadline)
          font.pixelSize: menu.host.theme.size.subheadline
        }
      }
      // A hairline over About, apart from the rest of the top menu.
      Rectangle {
        visible: menuRow.entry.itemId === "about" && menu.query.trim() === "" && menu.activeMenu === "root"
        x: -menu.rowPadding + 10
        y: -1
        width: parent.width + 2 * menu.rowPadding - 20
        height: 1
        color: menu.host.theme.hairline
      }
      // The selected row's ↵ keycap; else a chevron on rows that open a
      // submenu (one that runs an action has none).
      Item {
        id: trailing
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: keycap.visible ? keycap.width : chevron.visible ? chevron.width : 0
        height: parent.height
        Chevron {
          id: chevron
          theme: menu.host.theme
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          visible: menuRow.isMenu && !keycap.visible
          pixelSize: 14
          color: menu.host.theme.tertiary
        }
        Rectangle {
          id: keycap
          visible: menuRow.selected && !menuRow.entry.disabled
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: 24
          height: 20
          radius: 5
          color: menu.host.theme.fill("strong")
          Text {
            anchors.centerIn: parent
            text: "↵"
            color: menu.host.theme.secondary
            font.family: menu.host.theme.textFontFamily
            font.pixelSize: menu.host.theme.px(11)
          }
        }
      }
    }
  }
}
