pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../../../components"
import "../controls"

ColumnLayout {
  id: page
  required property var view
  readonly property var addons: view.host.addons
  readonly property string settingsPageName: "Addons"
  visible: view.currentPage === settingsPageName
  Layout.fillWidth: true
  spacing: page.view.groupSpacing

  property string expanded: ""
  property string requestedAddon: ""
  // Picks of `confirm` options waiting for Apply ("id/key": value); what
  // shows meanwhile (the rows of that choice too) is the pick.
  property var pending: ({})
  function shownOption(id, key) {
    var k = id + "/" + key
    return pending.hasOwnProperty(k) ? pending[k] : addons.option(id, key)
  }
  // An addon's picks applied (those it can take now: see optionBlocked).
  function applyPending(id) {
    var next = Object.assign({}, pending)
    for (var k in pending) {
      var key = k.slice(id.length + 1)
      if (k.indexOf(id + "/") !== 0 || addons.optionBlocked(id, key, pending[k])) continue
      addons.setOption(id, key, pending[k])
      delete next[k]
    }
    pending = next
  }
  function setPending(id, key, value) {
    var next = Object.assign({}, pending)
    if (value === addons.option(id, key)) delete next[id + "/" + key]
    else next[id + "/" + key] = value
    pending = next
  }
  // An addon option's control, whatever kind, so they line up in its card.
  readonly property int optionWidth: 200
  // An addon asked to be shown (host.openSettings("Addons", id)) opens with
  // its options out.
  Connections {
    target: page.view.host
    function onSettingsAddonChanged() { page.takeAddon() }
  }
  Component.onCompleted: takeAddon()
  function takeAddon() {
    if (view.host.settingsAddon === "") return
    expanded = requestedAddon = view.host.settingsAddon
    view.host.settingsAddon = ""
  }

  // As System Settings' lists: what's added, then what isn't, each in its
  // own group.
  Repeater {
    model: [{ title: "Added", on: true }, { title: "Available", on: false }]
    delegate: SettingsGroup {
      id: group
      required property var modelData
      readonly property var items: page.addons.entries.filter(function(entry) { return page.addons.isEnabled(entry.id) === group.modelData.on })
      view: page.view
      title: modelData.title
      count: String(items.length)
      visible: items.length > 0
      Repeater {
        model: group.items
        delegate: ColumnLayout {
          id: addon
          required property var modelData
          required property int index
          readonly property bool on: page.addons.isEnabled(modelData.id)
          readonly property var options: modelData.options || []
          readonly property var shortcuts: !page.view.keybinds ? []
            : modelData.shortcutsWith && page.shownOption(modelData.id, "with") !== modelData.shortcutsWith ? []
            : page.view.keybinds.addonEntries(modelData.id)
          // Options that wait for Apply (see `confirm`), and those picked,
          // waiting.
          readonly property bool confirms: options.some(function(o) { return !!o.confirm })
          readonly property var waiting: options.filter(function(o) {
            var k = modelData.id + "/" + o.key
            return o.confirm && page.pending.hasOwnProperty(k) && page.pending[k] !== page.addons.option(modelData.id, o.key)
          })
          // Only an enabled addon has its options and shortcuts to open.
          readonly property bool hasOptions: on && (options.length > 0 || shortcuts.length > 0)
          readonly property bool open: hasOptions && page.expanded === modelData.id
          Layout.fillWidth: true
          readonly property bool last: index === group.items.length - 1
          spacing: 0

          Timer {
            // A search result can open Settings from cold. Wait for its
            // page and row geometry before scrolling to the requested card.
            interval: page.view.host.theme.motionDuration("standard")
            running: page.visible && page.view.active && page.requestedAddon === addon.modelData.id
            onTriggered: {
              page.view.revealSettingsItem(entryRow)
              page.requestedAddon = ""
            }
          }

          Item {
            id: entryRow
            Layout.fillWidth: true
            // As every Settings row: at least 48, 8 over and under the text.
            implicitHeight: Math.max(48, entryText.implicitHeight + 16)

            Rectangle {
              anchors.fill: parent
              anchors.margins: 4
              radius: page.view.host.theme.radii.large
              visible: !addon.on && page.expanded === addon.modelData.id
              color: page.view.host.theme.accentFill("soft")
            }

            HoverHandler { id: rowHover }
            MouseArea {
              anchors.fill: parent
              enabled: addon.hasOptions
              cursorShape: addon.hasOptions ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: page.expanded = addon.open ? "" : addon.modelData.id
            }

            PaneIcon {
              id: entryIcon
              view: page.view
              x: 12
              anchors.verticalCenter: parent.verticalCenter
              width: 24
              height: 24
              // Drawn in its layers: some addons' flat colour (Calendar's
              // white) wouldn't hold a white glyph.
              glyph: addon.modelData.icon || ""
              layers: addon.modelData.iconLayers || []
              tint: addon.modelData.color || page.view.accent
            }
            Column {
              id: entryText
              anchors.left: entryIcon.right
              anchors.leftMargin: 12
              anchors.right: entryControls.left
              anchors.rightMargin: 12
              anchors.verticalCenter: parent.verticalCenter
              spacing: 2
              Text {
                width: parent.width
                text: addon.modelData.name
                elide: Text.ElideRight
                color: page.view.text
                font.family: page.view.host.theme.textFontFamily
                font.letterSpacing: page.view.host.theme.tracking(page.view.host.theme.textFontFamily, page.view.rowTitleFontSize)
                font.pixelSize: page.view.rowTitleFontSize
              }
              Text {
                width: parent.width
                visible: text !== ""
                readonly property var describedWith: addon.modelData.describedWith
                readonly property string shown: describedWith ? String(page.addons.option(addon.modelData.id, describedWith.key) || "") : ""
                text: shown !== "" ? describedWith.text.arg(shown) : addon.modelData.description || ""
                elide: Text.ElideRight
                color: page.view.textMuted
                font.family: page.view.host.theme.textFontFamily
                font.letterSpacing: page.view.host.theme.tracking(page.view.host.theme.textFontFamily, page.view.detailCaptionFontSize)
                font.pixelSize: page.view.detailCaptionFontSize
              }
            }
            Row {
              id: entryControls
              anchors.right: parent.right
              anchors.rightMargin: 12
              anchors.verticalCenter: parent.verticalCenter
              spacing: 10
              // Remove waits for the row to be hovered (or opened), as in
              // System Settings, so the Added list isn't a column of
              // buttons; it keeps its room so the text doesn't reflow.
              Item {
                readonly property bool shown: !addon.on || rowHover.hovered || addon.open
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: storeButton.implicitWidth
                implicitHeight: storeButton.implicitHeight
                enabled: shown
                opacity: shown ? 1 : 0
                Behavior on opacity { MotionAnimation { theme: page.view.host.theme; pace: "fade"; curve: "fade" } }
                StoreButton {
                  id: storeButton
                  view: page.view
                  added: addon.on
                  onClicked: {
                    if (addon.on && page.expanded === addon.modelData.id) page.expanded = ""
                    page.addons.setEnabled(addon.modelData.id, !addon.on)
                  }
                }
              }
              // Only added addons have options, so only their group keeps a
              // slot for it and the buttons line up in both.
              Chevron {
                visible: group.modelData.on
                anchors.verticalCenter: parent.verticalCenter
                width: 12
                opacity: addon.hasOptions ? (rowHover.hovered || addon.open ? 1 : 0.55) : 0
                theme: page.view.host.theme
                open: addon.open
                color: page.view.textMuted
                pixelSize: page.view.host.theme.px(14)
              }
            }
          }

          // Its options, in an inset card under the addon's name.
          Rectangle {
            visible: addon.open
            Layout.fillWidth: true
            Layout.leftMargin: entryText.x
            Layout.rightMargin: 12
            Layout.bottomMargin: addon.confirms ? 10 : 12
            Layout.preferredHeight: optionList.implicitHeight
            radius: page.view.host.theme.radii.large
            color: page.view.host.theme.solid("quiet")
            ColumnLayout {
              id: optionList
              anchors.left: parent.left
              anchors.right: parent.right
              spacing: 0
              Repeater {
                model: addon.open ? addon.options : []
                delegate: SettingsRow {
                  id: optionRow
                  required property var modelData
                  required property int index
                  readonly property var value: page.addons.option(addon.modelData.id, modelData.key)
                  // An option for one choice of "with" (Ask AI's model for its AI),
                  // or one the addon shows only at times.
                  visible: (!modelData.visibleWith || page.shownOption(addon.modelData.id, "with") === modelData.visibleWith)
                    && page.addons.optionShown(addon.modelData.id, modelData.key)
                  function pick(value) { page.addons.setOption(addon.modelData.id, modelData.key, value) }
                  view: page.view
                  label: modelData.label || modelData.key
                  detail: modelData.detail || ""
                  last: index === addon.options.length - 1 && addon.shortcuts.length === 0
                  Loader {
                    sourceComponent: optionRow.modelData.type === "popup" ? popUpOption
                      : optionRow.modelData.type === "segmented" ? segmentedOption
                      : optionRow.modelData.type === "text" ? textOption
                      : optionRow.modelData.type === "button" ? buttonOption : switchOption
                    Component {
                      id: switchOption
                      SettingsSwitch {
                        view: page.view
                        checked: !!optionRow.value
                        onToggled: function(on) { optionRow.pick(on) }
                      }
                    }
                    // A button: its label and press are the addon's own.
                    Component {
                      id: buttonOption
                      SettingsButton {
                        view: page.view
                        label: page.addons.buttonLabel(addon.modelData.id, optionRow.modelData.key) || optionRow.modelData.label
                        onClicked: page.addons.pressButton(addon.modelData.id, optionRow.modelData.key)
                      }
                    }
                    Component {
                      id: textOption
                      SettingsTextField {
                        view: page.view
                        value: optionRow.value === undefined ? "" : String(optionRow.value)
                        placeholder: optionRow.modelData.placeholder || ""
                        icon: optionRow.modelData.icon || ""
                        implicitWidth: page.optionWidth
                        onCommitted: function(v) { optionRow.pick(v) }
                      }
                    }
                    // (With `confirm`: the pick waits for the card's Apply.)
                    Component {
                      id: popUpOption
                      SettingsPopUp {
                        view: page.view
                        minWidth: page.optionWidth
                        options: optionRow.modelData.choices || []
                        multiSelect: optionRow.modelData.multiSelect === true
                        value: page.shownOption(addon.modelData.id, optionRow.modelData.key)
                        onPicked: function(v) {
                          if (optionRow.modelData.confirm) page.setPending(addon.modelData.id, optionRow.modelData.key, v)
                          else optionRow.pick(v)
                        }
                      }
                    }
                    Component {
                      id: segmentedOption
                      SettingsSegmented {
                        view: page.view
                        minWidth: page.optionWidth
                        options: optionRow.modelData.choices || []
                        value: optionRow.value
                        onPicked: function(v) { optionRow.pick(v) }
                      }
                    }
                  }
                }
              }
              // Its shortcuts, recorded by the Keybinds page (which leaves them out).
              Repeater {
                model: addon.open ? addon.shortcuts : []
                delegate: ShortcutRow {
                  required property var modelData
                  required property int index
                  view: page.view
                  keybinds: page.view.keybinds
                  entry: addon.shortcuts.length === 1 ? Object.assign({}, modelData, { label: "Keyboard shortcut" }) : modelData
                  // What it opens; the boxed keys show they can be clicked to change.
                  detail: (modelData.command.indexOf("addonSettings") !== -1 ? "Opens its Settings pane" : "Opens the " + addon.modelData.name.toLowerCase() + " view")
                  boxed: true
                  fieldWidth: page.optionWidth
                  last: index === addon.shortcuts.length - 1
                }
              }
            }
          }
          // Apply, under the options on the right, for an addon whose picks
          // wait for it: dimmed with none waiting, or one it can't take yet,
          // why beside it ("Install WebKit first": Google without WebKit).
          Row {
            visible: addon.open && addon.confirms
            Layout.alignment: Qt.AlignRight
            Layout.rightMargin: 12
            Layout.bottomMargin: 12
            spacing: 10
            readonly property string blocked: {
              for (var i = 0; i < addon.waiting.length; i++) {
                var why = page.addons.optionBlocked(addon.modelData.id, addon.waiting[i].key, page.pending[addon.modelData.id + "/" + addon.waiting[i].key])
                if (why) return why
              }
              return ""
            }
            Text {
              visible: parent.blocked !== ""
              anchors.verticalCenter: parent.verticalCenter
              text: parent.blocked
              color: page.view.textMuted
              font.family: page.view.host.theme.textFontFamily
              font.letterSpacing: page.view.host.theme.tracking(page.view.host.theme.textFontFamily, page.view.detailCaptionFontSize)
              font.pixelSize: page.view.detailCaptionFontSize
            }
            StoreButton {
              anchors.verticalCenter: parent.verticalCenter
              view: page.view
              label: "Apply"
              glyph: "󰄬"
              enabled: addon.waiting.length > 0 && parent.blocked === ""
              onClicked: page.applyPending(addon.modelData.id)
            }
          }
          // The hairline between addons, inset past the icon as the rows'.
          Rectangle {
            visible: !addon.last
            Layout.fillWidth: true
            Layout.leftMargin: entryText.x
            Layout.preferredHeight: 1
            color: page.view.divider
          }
        }
      }
    }
  }

  Text {
    visible: page.addons.entries.length === 0
    Layout.fillWidth: true
    Layout.topMargin: 12
    horizontalAlignment: Text.AlignHCenter
    text: "No addons available"
    color: page.view.textMuted
    font.family: page.view.host.theme.textFontFamily
    font.letterSpacing: page.view.host.theme.tracking(page.view.host.theme.textFontFamily, page.view.detailFontSize)
    font.pixelSize: page.view.detailFontSize
  }
}
