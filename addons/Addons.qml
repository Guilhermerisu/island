import QtQuick
import Quickshell.Io

// Addons: niche features kept out of the core, each switched on in Settings →
// Addons and kept in its own folder here. An addon's files are only read
// while it's enabled: its root (an Addon) is loaded from its file then, and
// everything it adds to the island is declared inside that root.
Item {
  id: addons
  required property var host
  required property var settings

  // Each addon: id, name, icon (and its color, and optionally iconLayers drawn
  // in its place, see PaneIcon), description, whether it starts enabled, its
  // root file (relative to this folder), and its options
  // ({ key, label, detail, type: "switch" | "popup" | "segmented" | "text"
  // | "button", default, choices, placeholder, icon (a text field's leading
  // glyph) }). A button's label and press are the addon's own (its
  // buttonLabel(key) and buttonPressed(key)).
  // `describedWith` ({ key, text }) shows that option in the description
  // once it's set, `text`'s %1 standing for its value. Its views' keybindings are tagged with its id in
  // companion/bindings.sh. `zone` offers the addon as a zone of the control
  // center (what it shows is the addon's own first view or Settings page, or
  // a `zone` it draws, see Addon.qml): `true` for a zone named for the addon,
  // else { title, minWidth } to name it differently, and to size it where the
  // view's own width (less its padding) isn't what a column needs; it is
  // shown only in columns at least `minWidth` wide. An addon with several
  // lists them as `zones: [{ key, title, about, minWidth, editable }]`, `about`
  // being its line in the add panel (else the addon's description).
  // A new addon gets its zone with this one line, `zone: true`, none in its
  // own files. Meetings, Keyboard Layout and Ask AI have none: nothing of
  // theirs but a pill or a one-off answer is on screen to put in a column.
  readonly property var entries: [
    { id: "weather", name: "Weather", icon: "󰖐", color: "#1f8ef1", default: false, source: "weather/WeatherAddon.qml",
      searchAliases: ["forecast"],
      zone: { minWidth: 320 },
      iconLayers: [
        { circle: true, color: "#ffd60a", x: 0.65, y: 0.37, size: 0.36 },
        { glyph: "󰅟", color: "#ffffff", opacity: 0.9, x: 0.45, y: 0.57, size: 0.74 }
      ],
      description: "Current conditions for your city, or for where you are",
      describedWith: { key: "city", text: "Current conditions in %1" },
      options: [
        { key: "city", label: "City", detail: "Looked up on Open-Meteo", type: "text", default: "", placeholder: "e.g. Lisbon", icon: "󰟙" },
        // Off to keep an empty City from asking a third party where you are.
        { key: "autoLocate", label: "Find my location", detail: "With no city set, asks get.geojs.io (or ipwho.is) once, using your IP address", type: "switch", default: false },
        { key: "fahrenheit", label: "Temperature", detail: "The unit shown on the island", type: "segmented", default: false,
          choices: [{ label: "°C", value: false }, { label: "°F", value: true }] }
      ] },
    { id: "calendar", name: "Calendar", icon: "󰃭", color: "#f7f7f7", default: false, source: "calendar/CalendarAddon.qml",
      searchAliases: ["events"],
      zone: { minWidth: 400 },
      iconLayers: [
        { rect: true, color: "#f2564f", x: 0.5, y: 0.13, width: 1, height: 0.36 },
        { date: "month", color: "#ffffff", weight: Font.Bold, x: 0.5, y: 0.17, size: 0.2 },
        { date: "day", color: "#2c2c2e", weight: Font.Light, x: 0.5, y: 0.63, size: 0.56 }
      ],
      description: "This month and today's events",
      options: [
        { key: "urls", label: "Calendars", detail: "ICS links, separated by spaces", type: "text", default: "", placeholder: "https://…/basic.ics" }
      ] },
    // Before the timer, so a call holds the island over a countdown.
    { id: "meetings", name: "Meetings", icon: "󰏲", color: "#30d158", default: false, source: "meetings/MeetingsAddon.qml",
      searchAliases: ["calls"],
      description: "Your calls on the island, with mute and hang up",
      options: [
        { key: "teams", label: "Teams", detail: "Calls and meetings, in the app or a browser", type: "switch", default: true },
        { key: "zoom", label: "Zoom", detail: "Meetings, in the app or a browser", type: "switch", default: true },
        { key: "meet", label: "Google Meet", detail: "Meetings in a browser", type: "switch", default: true },
        { key: "discord", label: "Discord", detail: "Calls and voice channels, in the app or a browser", type: "switch", default: false },
        { key: "slack", label: "Slack", detail: "Huddles, in the app or a browser", type: "switch", default: true }
      ] },
    { id: "timer", name: "Timer", icon: "󰔛", color: "#1c1c1e", default: false, source: "timer/TimerAddon.qml",
      searchAliases: ["countdown"],
      zone: { minWidth: 340 },
      iconLayers: [
        { rect: true, color: "#ff9f0a", x: 0.5, y: 0.13, width: 0.2, height: 0.08, radius: 0.5 },
        { circle: true, color: "#ff9f0a", x: 0.5, y: 0.56, size: 0.68 },
        { circle: true, color: "#1c1c1e", x: 0.5, y: 0.56, size: 0.52 },
        { rect: true, color: "#ffffff", x: 0.5, y: 0.47, width: 0.07, height: 0.2, radius: 0.5 },
        { circle: true, color: "#ffffff", x: 0.5, y: 0.56, size: 0.1 }
      ],
      description: "A countdown on the island" },
    { id: "stats", name: "System Stats", icon: "󰓅", color: "#232325", default: true, source: "stats/StatsAddon.qml",
      searchAliases: ["activity monitor", "system monitor"],
      zone: { minWidth: 300 },
      // Activity Monitor's: a red and a blue wave either side of a line,
      // over a faint grid.
      iconLayers: [1, 2, 3, 4, 5, 6, 7].reduce(function(grid, n) {
        return grid.concat([
          { rect: true, color: "#ffffff", opacity: 0.07, x: 0.5, y: n / 8, width: 1, height: 0.01 },
          { rect: true, color: "#ffffff", opacity: 0.07, x: n / 8, y: 0.5, width: 0.01, height: 1 }
        ])
      }, []).concat([
        { line: wave(-1, [0.22, 0.34, 0.49, 0.63, 0.76], [0.07, 0.15, 0.25, 0.12, 0.15]), color: "#ff6b5e", fill: true },
        { line: wave(1, [0.3, 0.42, 0.55, 0.67, 0.77], [0.08, 0.17, 0.27, 0.15, 0.08]), color: "#3d8bff", fill: true },
        { rect: true, color: "#ff6b5e", x: 0.5, y: 0.492, width: 1, height: 0.03 },
        { rect: true, color: "#3d8bff", x: 0.5, y: 0.518, width: 1, height: 0.025 }
      ]),
      description: "Live CPU, memory, GPU, and disk use" },
    { id: "displays", name: "Displays", icon: "󰖨", color: "#0a84ff", default: true, source: "displays/DisplaysAddon.qml",
      searchAliases: ["monitors", "screens"],
      zone: { minWidth: 480 },
      // macOS's: a white sun, a disc ringed by eight rounded rays.
      iconLayers: [{ circle: true, color: "#ffffff", x: 0.5, y: 0.5, size: 0.32 }]
        .concat([0, 1, 2, 3, 4, 5, 6, 7].map(function(i) {
          var a = i * Math.PI / 4, c = Math.cos(a), s = Math.sin(a)
          return { line: [[0.5 + 0.25 * c, 0.5 + 0.25 * s], [0.5 + 0.33 * c, 0.5 + 0.33 * s]], color: "#ffffff", width: 0.075 }
        })),
      description: "Arrange your monitors and set their resolution and scale" },
    { id: "tray", name: "System Tray", icon: "󰀻", color: "#5e5ce6", default: false, source: "tray/TrayAddon.qml",
      searchAliases: ["tray"],
      zone: { minWidth: 260 },
      iconLayers: [
        { rect: true, color: "#ffffff", opacity: 0.95, x: 0.5, y: 0.26, width: 0.8, height: 0.14, radius: 0.5 },
        { circle: true, color: "#34c759", x: 0.56, y: 0.26, size: 0.07 },
        { circle: true, color: "#ff9f0a", x: 0.68, y: 0.26, size: 0.07 },
        { circle: true, color: "#5e5ce6", x: 0.8, y: 0.26, size: 0.07 },
        { rect: true, color: "#ffffff", opacity: 0.95, x: 0.66, y: 0.61, width: 0.52, height: 0.46, radius: 0.16 },
        { rect: true, color: "#c7c7cc", x: 0.66, y: 0.47, width: 0.34, height: 0.05, radius: 0.5 },
        { rect: true, color: "#5e5ce6", x: 0.66, y: 0.61, width: 0.44, height: 0.12, radius: 0.3 },
        { rect: true, color: "#ffffff", x: 0.66, y: 0.61, width: 0.34, height: 0.05, radius: 0.5 },
        { rect: true, color: "#c7c7cc", x: 0.66, y: 0.75, width: 0.34, height: 0.05, radius: 0.5 }
      ],
      description: "Your apps' tray icons and menus" },
    { id: "plugins", name: "Plugins", icon: "󰐱", color: "#ff9f0a", default: true, source: "plugins/PluginsAddon.qml",
      zones: [
        { key: "pinned", title: "Plugins", about: "The plugins you pin, as tiles", minWidth: 260, editable: true }
      ],
      iconLayers: [
        { rect: true, color: "#ffffff", x: 0.33, y: 0.33, width: 0.3, height: 0.3, radius: 0.28 },
        { rect: true, color: "#ffffff", x: 0.67, y: 0.33, width: 0.3, height: 0.3, radius: 0.28 },
        { rect: true, color: "#ffffff", x: 0.33, y: 0.67, width: 0.3, height: 0.3, radius: 0.28 },
        { rect: true, color: "#ffffff", opacity: 0.4, x: 0.67, y: 0.67, width: 0.3, height: 0.3, radius: 0.28 },
        { glyph: "󰐕", color: "#ffffff", x: 0.67, y: 0.67, size: 0.28 }
      ],
      description: "Open and switch between Omarchy plugins" },
    { id: "keyboard", name: "Keyboard Layout", icon: "󰌌", color: "#30b0c7", default: false, source: "keyboard/KeyboardAddon.qml",
      searchAliases: ["layout"],
      iconLayers: [{ rect: true, color: "#ffffff", x: 0.5, y: 0.55, width: 0.8, height: 0.5, radius: 0.16 }]
        .concat([0.41, 0.55].reduce(function(keys, y) {
          return keys.concat([0.23, 0.365, 0.5, 0.635, 0.77].map(function(x) {
            return { rect: true, color: "#a9bcc2", x: x, y: y, width: 0.1, height: 0.09, radius: 0.25 }
          }))
        }, []))
        .concat([{ rect: true, color: "#a9bcc2", x: 0.5, y: 0.69, width: 0.5, height: 0.09, radius: 0.4 }]),
      description: "Shows the layout on the island when it changes",
      options: [
        { key: "clockCode", label: "Layout beside the clock", detail: "Its code (\"US\") next to the resting clock, with 2+ layouts", type: "switch", default: false }
      ] },
    // All Models' robot; its Settings pane takes the picked agent's logo.
    { id: "agents", name: "Agents", icon: "󰚩", color: "#5e5ce6", default: false, source: "agents/AgentsAddon.qml",
      searchAliases: ["ai agents"],
      zone: { minWidth: 340 },
      description: "Usage limits, tokens by day, and your coding agents at work",
      options: [
        { key: "live", label: "Live activity", detail: "Shows Claude Code's and Codex's steps on the island while they work", type: "switch", default: true },
        { key: "expandedPill", label: "Expanded live activity", detail: "Grows the pill into the turn's steps when hovered, or when the agent asks you something", type: "switch", default: false },
        { key: "agent", label: "Agent", detail: "The tabs to show; Ctrl+click to pick more than one", type: "popup", multiSelect: true, default: "claude",
          choices: [{ label: "Claude", value: "claude" }, { label: "Codex", value: "codex" }, { label: "Gemini", value: "agy" }, { label: "All Models", value: "all" }] }
      ] },
    { id: "ask", name: "Ask AI", icon: "󰚩", color: "#000000", default: true, source: "ask/AskAddon.qml",
      searchAliases: ["ask ai"],
      // Siri's: a glass sphere on black, with a ribbon of light across it,
      // white in the middle and tinted orange and blue at its edges.
      iconLayers: [
        { circle: true, color: "#e5e5ea", opacity: 0.9, x: 0.5, y: 0.5, size: 0.78 },
        { circle: true, color: "#7c7c82", x: 0.5, y: 0.5, size: 0.75 },
        { circle: true, color: "#2c2c2e", opacity: 0.75, x: 0.5, y: 0.47, size: 0.62 },
        { circle: true, color: "#ffffff", opacity: 0.12, x: 0.42, y: 0.32, size: 0.3 },
        siriWave(0.2, 0.8, 0.012, "#ff9f0a", 0.45, 0.035),
        siriWave(0.2, 0.8, -0.012, "#64d2ff", 0.45, 0.035),
        siriWave(0.16, 0.84, 0, "#ffffff", 0.3, 0.09),
        siriWave(0.24, 0.76, 0, "#ffffff", 0.55, 0.045),
        siriWave(0.34, 0.66, 0, "#ffffff", 0.95, 0.03)
      ],
      description: "Answers questions from the app launcher on the island",
      options: [
        { key: "with", label: "Ask with", detail: "Google needs nothing; the AIs use the tool you're signed in to", type: "popup", default: "google",
          choices: [{ label: "Google (AI Overview)", value: "google" }, { label: "Claude", value: "claude" }, { label: "Codex", value: "codex" }, { label: "Gemini", value: "gemini" }] },
        { key: "account", label: "Google account", detail: "The account Google answers as (and makes images with)", type: "popup", visibleWith: "google" },
        { key: "webkit", label: "WebKit", detail: "Google's answers are read in WebKitGTK, which isn't installed", type: "button" },
        { key: "geminiModel", label: "Gemini model", detail: "Faster answers, or more reasoning", type: "popup", default: "gemini-3.8-flash-low", visibleWith: "gemini",
          choices: [
            { label: "Gemini 3.8 Flash Low (Fastest)", value: "gemini-3.8-flash-low" },
            { label: "Gemini 3.8 Flash Medium (Balanced)", value: "gemini-3.8-flash-medium" },
            { label: "Gemini 3.8 Flash High (Deep Thinking)", value: "gemini-3.8-flash-high" }
          ] },
        { key: "claudeModel", label: "Claude model", detail: "Faster answers, or more reasoning", type: "popup", default: "haiku", visibleWith: "claude",
          choices: [
            { label: "Claude Haiku (Fastest)", value: "haiku" },
            { label: "Claude Sonnet (Balanced)", value: "sonnet" },
            { label: "Claude Opus (Deep Thinking)", value: "opus" }
          ] },
        { key: "codexModel", label: "Codex Model", detail: "Model profile for Codex", type: "popup", default: "gpt-5.6-terra", visibleWith: "codex",
          choices: [
            { label: "GPT-5.6 Luna (Fastest)", value: "gpt-5.6-luna" },
            { label: "GPT-5.6 Terra (Balanced)", value: "gpt-5.6-terra" },
            { label: "GPT-5.6 Sol (Deep Thinking)", value: "gpt-5.6-sol" },
            { label: "GPT-6 Sol (Next-Gen)", value: "gpt-6-sol" }
          ] },
        { key: "menuSearch", label: "Omarchy Menu", detail: "Also search and ask from the Omarchy menu", type: "switch", default: false }
      ] }
  ]

  // A smooth wave off the icon's middle line, rising (sign -1) or falling,
  // with a bump of each height at each x; for the System Stats icon.
  function wave(sign, centers, heights) {
    var points = [[0, 0.5]]
    for (var x = 0; x <= 1.0001; x += 0.0125) {
      var y = 0
      for (var i = 0; i < centers.length; i++) y += heights[i] * Math.exp(-Math.pow((x - centers[i]) / 0.042, 2))
      points.push([x, 0.5 + sign * Math.min(0.34, y)])
    }
    points.push([1, 0.5])
    return points
  }
  // Part of Siri's ribbon of light, from x `from` to `to`, shifted down by
  // `dy`: an S across the sphere, for the Ask AI icon.
  function siriWave(from, to, dy, color, opacity, width) {
    var points = []
    for (var x = from; x <= to + 0.0001; x += 0.01)
      points.push([x, 0.54 + dy - 0.045 * Math.sin((x - 0.2) / 0.6 * 2 * Math.PI)])
    return { line: points, color: color, opacity: opacity, width: width }
  }
  function entry(id) {
    for (var i = 0; i < entries.length; i++) if (entries[i].id === id) return entries[i]
    return null
  }
  function isEnabled(id) {
    var saved = settings.addons || {}
    if (saved[id] !== undefined) return !!saved[id]
    var e = entry(id)
    return !!(e && e.default)
  }
  function setEnabled(id, on) {
    var next = Object.assign({}, settings.addons || {})
    next[id] = !!on
    settings.addons = next
  }
  function option(id, key) {
    var saved = (settings.addonOptions || {})[id] || {}
    if (saved[key] !== undefined) return saved[key]
    var e = entry(id)
    var options = e && e.options || []
    for (var i = 0; i < options.length; i++) if (options[i].key === key) return options[i].default
    return undefined
  }
  function setOption(id, key, value) {
    var next = Object.assign({}, settings.addonOptions || {})
    next[id] = Object.assign({}, next[id] || {})
    next[id][key] = value
    settings.addonOptions = next
  }

  // A disabled addon's keybindings are switched off in island-bindings.lua,
  // their keys kept (see companion/bindings.sh). Synced on start and on
  // each change; the script does nothing when the list is unchanged.
  readonly property string enabledIds: entries.filter(function(e) { return addons.isEnabled(e.id) })
    .map(function(e) { return e.id }).join(",")
  onEnabledIdsChanged: syncBindings()
  Component.onCompleted: syncBindings()
  property bool bindingsStale: false
  Process {
    id: bindingSync
    onExited: if (addons.bindingsStale) addons.syncBindings()
  }
  function syncBindings() {
    if (bindingSync.running) { bindingsStale = true; return }
    bindingsStale = false
    bindingSync.command = ["bash", host.setup.companionDir + "/bindings.sh", "addons", enabledIds]
    bindingSync.running = true
  }

  // The enabled addons' roots, in registry order.
  property var loaded: []
  onLoadedChanged: queueAddonOpen()
  function collect() {
    var roots = []
    for (var i = 0; i < slots.count; i++) {
      var slot = slots.itemAt(i)
      if (slot && slot.item) roots.push(slot.item)
    }
    loaded = roots
  }
  Repeater {
    id: slots
    model: addons.entries
    delegate: Loader {
      id: slot
      required property var modelData
      readonly property bool wanted: addons.isEnabled(modelData.id)
      onWantedChanged: load()
      Component.onCompleted: load()
      function load() {
        if (!wanted) { source = ""; return }
        // Already made: onWantedChanged and Component.onCompleted both call
        // this, and making it again drops the root that zones, pages and the
        // sampler already hold.
        if (item) return
        var e = modelData
        slot.setSource(String(Qt.resolvedUrl(e.source)).replace(/^qs:/, "file:"), {
          host: addons.host,
          addon: {
            id: e.id, name: e.name,
            option: function(key) { return addons.option(e.id, key) },
            setOption: function(key, value) { addons.setOption(e.id, key, value) }
          }
        })
      }
      onItemChanged: addons.collect()
      onStatusChanged: if (status === Loader.Error) addons.queueAddonOpen()
    }
  }

  // An enabled addon's root by id, or null.
  // Whether an option shows, when the addon decides (its optionShown(key)).
  function optionShown(id, key) {
    var own = root(id)
    return own && own.optionShown ? own.optionShown(key) : true
  }
  // A "popup" option whose choices are the addon's own (its
  // optionChoices(key)), its value (optionValue(key)) and what a pick does
  // (optionPicked(key, value), true when handled).
  function optionChoices(id, key) {
    var own = root(id)
    return own && own.optionChoices ? own.optionChoices(key) : null
  }
  function optionValue(id, key) {
    var own = root(id)
    var v = own && own.optionValue ? own.optionValue(key) : undefined
    return v === undefined ? option(id, key) : v
  }
  function pickOption(id, key, value) {
    var own = root(id)
    if (!(own && own.optionPicked && own.optionPicked(key, value))) setOption(id, key, value)
  }
  // A "button" option's label, and its press, both the addon's own.
  function buttonLabel(id, key) {
    var own = root(id)
    return own && own.buttonLabel ? own.buttonLabel(key) : ""
  }
  function pressButton(id, key) {
    var own = root(id)
    if (own && own.buttonPressed) own.buttonPressed(key)
  }
  function root(id) {
    for (var i = 0; i < loaded.length; i++) if (loaded[i].addon.id === id) return loaded[i]
    return null
  }

  property string requestedAddon: ""
  Connections {
    target: addons.host
    function onSurfaceNamesChanged() { addons.queueAddonOpen() }
    function onViewChanged() { addons.requestedAddon = "" }
  }
  function queueAddonOpen() {
    if (requestedAddon) Qt.callLater(finishAddonOpen)
  }
  function openAddon(id) {
    requestedAddon = id
    if (!isEnabled(id)) setEnabled(id, true)
    queueAddonOpen()
  }
  function finishAddonOpen() {
    var id = requestedAddon
    if (!id) return
    var addon = root(id)
    if (!addon) {
      var slot = slots.itemAt(entries.findIndex(entry => entry.id === id))
      if (slot?.status === Loader.Error) {
        requestedAddon = ""
        host.openSettings("Addons", id)
      }
      return
    }
    // A view sharing the addon's ID is its entry point. Ask AI's answer,
    // for example, needs a question and is opened by its own action.
    if (addon.views.some(view => view.name === id)) {
      if (!host.surfaceOpenFor(id)) return
      requestedAddon = ""
      host.view = id
    } else {
      requestedAddon = ""
      if (addon.settingsPages.length) host.openSettings(addon.settingsPages[0].title)
      else host.openSettings("Addons", id)
    }
  }

  function addonSearchRow(entry, query) {
    var names = [entry.id, entry.name].concat(entry.searchAliases || []).map(name => name.toLowerCase())
    if (!names.some(name => name.includes(query))) return null
    return {
      addonRow: true, label: entry.name, glyph: entry.icon, tile: entry.color,
      detail: entry.id && !isEnabled(entry.id) ? "Enable and Open" : "Island Addon",
      first: names.includes(query),
      run: function() {
        if (entry.id) addons.openAddon(entry.id)
        else host.openSettings("Addons")
      }
    }
  }

  function searchResults(text, results, includeQuestions, includeAddons) {
    var query = text.trim().toLowerCase()
    // Pictures pasted in: only the rows that ask about them (Ask's), typed
    // words or not; nothing else would take pictures.
    if (includeQuestions && (host.searchImages || []).length) {
      var asking = []
      for (var k = 0; k < loaded.length; k++) {
        var picturesRow = loaded[k].launcherRow(text.trim())
        if (picturesRow) asking.push(Object.assign({ addonRow: true }, picturesRow))
      }
      return asking
    }
    if (!query) return results
    var rows = []
    if (includeAddons) {
      var catalog = { id: "", name: "Addons", icon: "󰐕", color: "#0a84ff",
        searchAliases: ["addon", "add-ons", "extensions"] }
      rows = [catalog].concat(entries).map(entry => addonSearchRow(entry, query)).filter(Boolean)
    }
    if (includeQuestions) {
      for (var i = 0; i < loaded.length; i++) {
        var row = loaded[i].launcherRow(text)
        if (row) rows.push(Object.assign({ addonRow: true }, row))
      }
    }
    var first = rows.filter(row => row.first)
    return first.concat(results, rows.filter(row => !row.first))
  }
  readonly property var launcherHints: loaded.map(function(own) { return own.launcherHint })
    .filter(function(hint) { return hint !== "" })

  // The live activity on the island now, if an addon's: the feedback kind
  // "addon:<id>" names it.
  function pillFor(kind) {
    if (String(kind).indexOf("addon:") !== 0) return null
    var id = String(kind).slice(6)
    for (var i = 0; i < loaded.length; i++)
      if (loaded[i].addon.id === id && loaded[i].pill) return loaded[i]
    return null
  }

  // The addon whose ongoing activity holds the resting island, if any: the
  // first in registry order with `ongoing` set, one asking (`pillAsks`)
  // before the rest.
  readonly property var ongoing: {
    var first = null
    for (var i = 0; i < loaded.length; i++) {
      if (!loaded[i].ongoing || !loaded[i].pill) continue
      if (loaded[i].pillAsks) return loaded[i]
      if (!first) first = loaded[i]
    }
    return first
  }

  // The addon whose background work rings the island (see Addon's `halo`),
  // if any: the first in registry order.
  readonly property var halo: {
    for (var i = 0; i < loaded.length; i++) if (loaded[i].halo) return loaded[i]
    return null
  }

  // Every enabled addon's views, and its control center tiles keyed
  // "<addon id>.<tile key>".
  readonly property var views: {
    var result = []
    for (var i = 0; i < loaded.length; i++) result = result.concat(loaded[i].views || [])
    return result
  }
  readonly property var tiles: {
    var result = []
    for (var i = 0; i < loaded.length; i++) {
      var own = loaded[i].tiles || []
      for (var j = 0; j < own.length; j++)
        result.push(Object.assign({}, own[j], { key: loaded[i].addon.id + "." + own[j].key }))
    }
    return result
  }
  // Every enabled addon's Settings panes, in registry order.
  readonly property var settingsPages: {
    var result = []
    for (var i = 0; i < loaded.length; i++) {
      // Drawn with its addon's icon unless it has its own.
      var own = entry(loaded[i].addon.id)
      result = result.concat((loaded[i].settingsPages || []).map(function(page) {
        return Object.assign({ icon: own.icon, color: own.color, iconLayers: own.iconLayers }, page)
      }))
    }
    return result
  }
  function settingsPage(title) {
    for (var i = 0; i < settingsPages.length; i++) if (settingsPages[i].title === title) return settingsPages[i]
    return null
  }
  function tileFor(key) {
    for (var i = 0; i < tiles.length; i++) if (tiles[i].key === key) return tiles[i]
    return null
  }
}
