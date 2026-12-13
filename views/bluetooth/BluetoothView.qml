import QtQuick
import QtQuick.Layouts
import "../../components"
import Quickshell
import Quickshell.Bluetooth

// Bluetooth devices, opened from the Control Center's Bluetooth tile, laid out
// like the Wi-Fi view and macOS's Bluetooth module: My Devices (connected
// first, then remembered) and a collapsible Other Devices, found while the
// view scans. Bluetooth itself turns on and off from the Control Center's
// tile. Actions use omarchy-bluetooth-device.
// A connected headset shows its audio mode under its name, High Quality
// (A2DP) or Headset (HFP/HSP, mono with the microphone), to switch by hand
// when it comes back in headset mode with no call going on.
// Keyboard: ↑/↓ (or Tab, j/k) to move, Enter/Space to connect, disconnect, or
// open Other Devices; ←/→ (h/l) to pick a connected headset's mode; Delete/x
// to forget; Esc to go back to the Control Center.
ColumnLayout {
  id: bt
  required property var host
  property bool active: false

  readonly property color accent: host.theme.accent
  readonly property color accentInk: host.theme.accentText
  readonly property color text: host.theme.text
  readonly property color textMuted: host.theme.secondary
  readonly property color tile: host.theme.tile
  readonly property color card: host.theme.card
  readonly property color edge: host.theme.fill("quiet")
  readonly property color well: host.theme.well
  readonly property color wellHover: host.theme.wellHover
  readonly property string iconFont: host.theme.fontFamily

  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property bool powered: !!(adapter && adapter.enabled)
  readonly property bool scanning: !!(adapter && adapter.discovering)
  // Set once we start a scan, cleared once BlueZ reports it down. Nothing
  // else ends the scan quickshell holds, and a lingering one starves A2DP.
  property bool owesDiscoveryStop: false
  // Address -> "connecting" | "disconnecting" | "forgetting".
  property var pending: ({})

  // Rows hold plain values only: a live BlueZ Device in a delegate can be
  // destroyed mid-incubation during discovery churn and crash quickshell.
  // Actions look the device up again by address.
  readonly property var rows: {
    var devs = Bluetooth.devices ? Bluetooth.devices.values : []
    var groups = { connected: [], known: [], nearby: [] }
    for (var i = 0; i < devs.length; i++) {
      var d = devs[i]
      if (!d) continue
      var name = String(d.deviceName || d.name || "").trim()
      if (!name || /^([0-9a-f]{2}[:-]){5}[0-9a-f]{2}$/i.test(name) || /^[0-9a-f-]{32,36}$/i.test(name)) continue
      var section = d.connected ? "connected" : (d.paired || d.bonded || d.trusted) ? "known" : "nearby"
      var action = pending[d.address] || ""
      if ((action === "connecting" && d.connected) || (action === "disconnecting" && !d.connected)
          || (action === "forgetting" && section === "nearby")) action = ""
      groups[section].push({
        address: String(d.address || ""),
        name: name,
        section: section,
        connected: !!d.connected,
        battery: d.batteryAvailable ? Math.round(d.battery * 100) : -1,
        pending: action,
        audio: d.connected ? audio.forAddress(d.address) : null
      })
    }
    var byName = function(a, b) { return a.name.localeCompare(b.name) }
    return groups.connected.sort(byName)
      .concat(groups.known.sort(byName))
      .concat(scanning ? groups.nearby.sort(byName) : [])
  }

  // What the list shows: My Devices (connected first, then remembered) and
  // Other Devices, which starts collapsed while a device is connected, as the
  // Wi-Fi view's Other Networks does.
  readonly property bool anyConnected: rows.some(function(r) { return !!r.connected })
  property var otherOpenChoice: null
  readonly property bool otherOpen: otherOpenChoice !== null ? otherOpenChoice : !anyConnected
  readonly property var displayRows: {
    var mine = rows.filter(function(r) { return r.address && r.section !== "nearby" })
    var other = rows.filter(function(r) { return r.address && r.section === "nearby" })
    var out = []
    if (mine.length) out = out.concat([{ header: "My Devices" }], mine)
    if (other.length || scanning) {
      out.push({ header: "Other Devices", toggle: true })
      if (otherOpen) out = out.concat(other)
    }
    return out
  }

  // Keyboard cursor, by address so it survives rows reordering; "other" is the
  // Other Devices header, "settings" the footer.
  property string selectedKey: ""
  // The keyboard highlight appears once the keys are used, as on macOS.
  property bool usingKeys: false
  readonly property var navKeys: {
    var keys = []
    for (var i = 0; i < displayRows.length; i++) {
      if (displayRows[i].address) keys.push(displayRows[i].address)
      else if (displayRows[i].toggle) keys.push("other")
    }
    keys.push("settings")
    return keys
  }
  readonly property string cursor: navKeys.indexOf(selectedKey) !== -1 ? selectedKey : navKeys[0] || ""
  onCursorChanged: {
    for (var i = 0; i < displayRows.length; i++) {
      var r = displayRows[i]
      if (r.address === cursor || (cursor === "other" && r.toggle)) { list.positionViewAtIndex(i, ListView.Contain); return }
    }
  }
  function move(delta) {
    if (!usingKeys) { usingKeys = true; return }
    var i = navKeys.indexOf(cursor)
    if (i !== -1) selectedKey = navKeys[Math.max(0, Math.min(navKeys.length - 1, i + delta))]
  }
  function rowFor(address) {
    for (var i = 0; i < rows.length; i++) if (rows[i].address === address) return rows[i]
    return null
  }

  function deviceFor(address) {
    var devs = Bluetooth.devices ? Bluetooth.devices.values : []
    for (var i = 0; i < devs.length; i++) if (devs[i] && devs[i].address === address) return devs[i]
    return null
  }
  function setPending(address, action) {
    var next = {}
    for (var k in pending) next[k] = pending[k]
    if (action) next[address] = action
    else delete next[address]
    pending = next
    if (action) pendingTimeout.restart()
  }
  // Omarchy's own Bluetooth panel, closing the island first.
  function openSettings() {
    host.view = "rest"
    Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.bluetooth"])
  }
  function run(row, action, label) {
    setPending(row.address, label)
    Quickshell.execDetached(["omarchy-bluetooth-device", action, row.address])
  }
  function activate(row) {
    if (row.pending) return
    if (row.connected) {
      var d = deviceFor(row.address)
      if (d && d.disconnect) d.disconnect()
      run(row, "disconnect", "disconnecting")
    } else run(row, row.section === "known" ? "connect" : "pair", "connecting")
  }

  BluetoothAudio { id: audio; active: bt.active }

  // Pairing gives up after ~20s in omarchy-bluetooth-device; drop any spinner
  // that never saw its state change.
  Timer { id: pendingTimeout; interval: 25000; onTriggered: bt.pending = ({}) }

  // BlueZ rejects StartDiscovery while the adapter powers up, and scans time
  // out on their own: keep nudging it on while the view is open.
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: bt.active && bt.powered && !bt.scanning
    onTriggered: { bt.owesDiscoveryStop = true; bt.adapter.discovering = true }
  }
  // Stop bound to BlueZ's confirmed state, not a write at close: quickshell
  // drops a write matching the last reported value, so a stop sent before a
  // start is confirmed would be swallowed.
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    property int attempts: 0
    running: !bt.active && bt.owesDiscoveryStop && bt.scanning
    onRunningChanged: if (running) attempts = 0
    onTriggered: {
      if (++attempts > 3) { bt.owesDiscoveryStop = false; return }
      bt.adapter.discovering = false
    }
  }
  Connections {
    target: bt.adapter
    function onDiscoveringChanged() { if (!bt.adapter.discovering) bt.owesDiscoveryStop = false }
  }

  onActiveChanged: if (active) { selectedKey = ""; otherOpenChoice = null; usingKeys = false; Qt.callLater(function() { bt.forceActiveFocus() }) }
  Keys.onPressed: function(event) {
    var k = event.key
    var row = bt.rowFor(bt.cursor)
    if (k === Qt.Key_Down || k === Qt.Key_J || (k === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier))) bt.move(1)
    else if (k === Qt.Key_Up || k === Qt.Key_K || k === Qt.Key_Backtab) bt.move(-1)
    else if (!bt.usingKeys && (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space || k === Qt.Key_Delete || k === Qt.Key_X))
      bt.usingKeys = true
    else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
      if (bt.cursor === "other") bt.otherOpenChoice = !bt.otherOpen
      else if (bt.cursor === "settings") bt.openSettings()
      else if (row) bt.activate(row)
    } else if (k === Qt.Key_Left || k === Qt.Key_H || k === Qt.Key_Right || k === Qt.Key_L) {
      if (!row || !row.audio) return
      audio.set(row.address, k === Qt.Key_Left || k === Qt.Key_H ? "hifi" : "headset")
    } else if (k === Qt.Key_Delete || k === Qt.Key_X) {
      if (row && row.section !== "nearby" && !row.pending) bt.run(row, "forget", "forgetting")
    } else if (k === Qt.Key_Escape) bt.host.view = "controls"
    else return
    event.accepted = true
  }

  spacing: 8

  // Header: back to the Control Center and the title.
  RowLayout {
    Layout.fillWidth: true
    Layout.preferredHeight: 28
    Layout.leftMargin: 4
    Layout.rightMargin: 6
    spacing: 10
    Rectangle {
      scale: backMouse.pressed ? 0.92 : 1
      Behavior on scale { id: scaleMotion; MotionAnimation { theme: bt.host.theme; pace: towards(scaleMotion.targetValue, backMouse.pressed ? "press" : "standard") } }
      Layout.preferredWidth: 28
      Layout.preferredHeight: 28
      radius: height / 2
      color: backMouse.containsMouse ? bt.tile : bt.card
      Tooltip { theme: bt.host.theme; text: "Control Center" }
      Text { anchors.centerIn: parent; text: "󰅁"; color: bt.text; font.family: bt.iconFont; font.pixelSize: bt.host.theme.px(14) }
      MouseArea { id: backMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bt.host.view = "controls" }
    }
    Text {
      text: "Bluetooth"
      color: bt.text
      font.family: bt.host.theme.textFontFamily
      font.letterSpacing: bt.host.theme.tracking(bt.host.theme.textFontFamily, bt.host.theme.px(15))
      font.pixelSize: bt.host.theme.px(15)
      font.weight: Font.DemiBold
    }
    Item { Layout.fillWidth: true }
  }

  // Nothing to list: drawn straight on the island, as in the Wi-Fi view.
  EmptyState {
    visible: !bt.displayRows.length
    Layout.fillWidth: true
    host: bt.host
    glyph: !bt.adapter || !bt.powered ? "󰂲" : "󰂯"
    text: !bt.adapter ? "No Bluetooth adapter" : !bt.powered ? "Bluetooth is off" : "Looking for devices…"
    detail: bt.adapter ? "" : "Plug in a Bluetooth adapter to pair devices."
  }

  // The card: the devices, then Bluetooth Settings, as the Wi-Fi view's.
  Rectangle {
    Layout.fillWidth: true
    Layout.preferredHeight: body.implicitHeight + 12
    radius: 14
    color: bt.card
    border.width: 1
    border.color: bt.edge

    ColumnLayout {
      id: body
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: 6
      spacing: 0

      ListView {
        id: list
        OverlayScrollbar { flickable: list; parent: list; theme: bt.host.theme }
        visible: bt.displayRows.length > 0
        Layout.fillWidth: true
        // Grows and shrinks with the rows as they fade in and out, instead
        // of jumping to the new content height. Off until the list has been
        // showing for a moment, so opening the view or its first rows don't
        // grow it from nothing.
        property bool heightSettled: false
        readonly property bool settleWanted: bt.active && bt.displayRows.length > 0
        onSettleWantedChanged: {
          heightSettled = false
          if (settleWanted) heightSettleTimer.restart()
        }
        Timer {
          id: heightSettleTimer
          interval: bt.host.theme.motionDuration("morph")
          onTriggered: list.heightSettled = list.settleWanted
        }
        property real frameHeight: Math.min(contentHeight, 460)
        Behavior on frameHeight { enabled: list.heightSettled; MotionAnimation { theme: bt.host.theme; pace: "standard" } }
        Layout.preferredHeight: frameHeight
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        model: rowModel.model
        // Kept by key, so a scan or opening Other Devices fades rows in
        // and out and slides the rest, instead of rebuilding the list; the
        // first fill just appears.
        KeyedListModel {
          id: rowModel
          values: bt.displayRows
          keyOf: function(r) { return r.header !== undefined ? "header:" + r.header : r.address }
        }
        add: Transition {
          enabled: rowModel.primed && bt.active
          MotionAnimation { theme: bt.host.theme; property: "opacity"; from: 0; to: 1; pace: "fade"; curve: "fade" }
        }
        remove: Transition {
          enabled: bt.active
          MotionAnimation { theme: bt.host.theme; property: "opacity"; to: 0; pace: "exit"; curve: "exit" }
        }
        move: Transition {
          enabled: bt.active
          MotionAnimation { theme: bt.host.theme; property: "y"; pace: "standard" }
        }
        // Also settles opacity, in case a row was still fading in.
        displaced: Transition {
          enabled: bt.active
          MotionAnimation { theme: bt.host.theme; property: "y"; pace: "standard" }
          MotionAnimation { theme: bt.host.theme; property: "opacity"; to: 1; pace: "fade"; curve: "fade" }
        }
        delegate: Item {
          id: row
          required property var entry
          required property int index
          readonly property var modelData: entry
          readonly property bool isHeader: modelData.header !== undefined
          readonly property bool isSelected: bt.usingKeys && (isHeader ? (!!modelData.toggle && bt.cursor === "other") : modelData.address === bt.cursor)
          width: ListView.view.width
          height: isHeader ? 38 : modelData.audio ? 82 : 48

          // Section header; Other Devices opens and closes, with a spinner
          // while Bluetooth scans.
          Rectangle {
            visible: row.isHeader
            anchors.fill: parent
            // index is -1 while a removed header fades out; it keeps its gap.
            anchors.topMargin: row.index !== 0 ? 4 : 0
            radius: 8
            color: row.modelData.toggle && (headerMouse.containsMouse || row.isSelected) ? bt.tile : "transparent"
            Behavior on color { MotionColorAnimation { theme: bt.host.theme } }
            Rectangle {
              visible: row.index !== 0
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: 8
              anchors.rightMargin: -6
              anchors.bottom: parent.top
              anchors.bottomMargin: 2
              height: 1
              color: bt.host.theme.fill("subtle")
            }
            Text {
              anchors.left: parent.left
              anchors.leftMargin: 8
              anchors.verticalCenter: parent.verticalCenter
              text: row.modelData.header || ""
              color: bt.textMuted
              font.family: bt.host.theme.textFontFamily
              font.letterSpacing: bt.host.theme.tracking(bt.host.theme.textFontFamily, bt.host.theme.size.body)
              font.pixelSize: bt.host.theme.size.body
              font.weight: Font.DemiBold
            }
            Row {
              anchors.right: parent.right
              anchors.rightMargin: 8
              anchors.verticalCenter: parent.verticalCenter
              spacing: 8
              visible: !!row.modelData.toggle
              Text {
                id: spinner
                anchors.verticalCenter: parent.verticalCenter
                visible: bt.scanning
                text: "󰑓"
                color: bt.textMuted
                font.family: bt.iconFont
                font.pixelSize: bt.host.theme.px(14)
                AmbientRotation {
                  target: spinner
                  period: 1200
                  running: spinner.visible && bt.active
                }
              }
              Chevron {
                anchors.verticalCenter: parent.verticalCenter
                theme: bt.host.theme
                open: bt.otherOpen
                color: bt.textMuted
                pixelSize: bt.host.theme.px(17)
              }
            }
            MouseArea {
              id: headerMouse
              anchors.fill: parent
              enabled: !!row.modelData.toggle
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: bt.otherOpenChoice = !bt.otherOpen
            }
          }

          // A device: round Bluetooth icon (accent when connected), the name
          // and what it's doing, and its battery on the right.
          Rectangle {
            visible: !row.isHeader
            anchors.fill: parent
            radius: 8
            color: rowMouse.pressed ? bt.well : rowHover.hovered || row.isSelected ? bt.tile : "transparent"
            Behavior on color { MotionColorAnimation { theme: bt.host.theme } }
            // One passive hover for the whole row, × included. The row's and the
            // ×'s MouseAreas (and the ×'s Tooltip) each took the hover from the
            // other, so the × kept fading out and back in and a click could land
            // on the row instead of the × (or the other way round).
            HoverHandler { id: rowHover; blocking: false }
            // The device's own line; a headset's mode goes under it.
            Item { id: deviceLine; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; height: 48 }

            Rectangle {
              id: badge
              anchors.left: parent.left
              anchors.leftMargin: 8
              anchors.verticalCenter: deviceLine.verticalCenter
              width: 34; height: 34; radius: 17
              color: row.modelData.connected ? bt.accent : bt.well
              Text {
                anchors.centerIn: parent
                text: "󰂯"
                color: row.modelData.connected ? bt.accentInk : bt.text
                font.family: bt.iconFont
                font.pixelSize: bt.host.theme.px(18)
              }
            }
            Column {
              anchors.left: badge.right
              anchors.leftMargin: 10
              anchors.right: trailing.left
              anchors.rightMargin: 8
              anchors.verticalCenter: deviceLine.verticalCenter
              Text {
                width: parent.width
                text: row.modelData.name || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: bt.text
                font.family: bt.host.theme.textFontFamily
                font.letterSpacing: bt.host.theme.tracking(bt.host.theme.textFontFamily, bt.host.theme.size.title3)
                font.pixelSize: bt.host.theme.size.title3
              }
              Text {
                width: parent.width
                readonly property string status: row.modelData.pending === "connecting" ? "Connecting…"
                  : row.modelData.pending === "disconnecting" ? "Disconnecting…"
                  : row.modelData.pending === "forgetting" ? "Forgetting…"
                  : row.modelData.audio && row.modelData.audio.switching ? "Switching…"
                  : row.modelData.audio ? row.modelData.audio.codec
                  : ""
                visible: status !== ""
                text: status
                color: bt.textMuted
                font.family: bt.host.theme.textFontFamily
                font.letterSpacing: bt.host.theme.tracking(bt.host.theme.textFontFamily, bt.host.theme.size.callout)
                font.pixelSize: bt.host.theme.size.callout
              }
            }
            MouseArea {
              id: rowMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: row.modelData.pending ? Qt.BusyCursor : Qt.PointingHandCursor
              onClicked: bt.activate(row.modelData)
            }
            // Trailing: the battery of a connected device, as macOS shows it,
            // then forget (remembered devices, on hover).
            Row {
              id: trailing
              anchors.right: parent.right
              anchors.rightMargin: 8
              anchors.verticalCenter: deviceLine.verticalCenter
              spacing: 8
              Row {
                visible: !!row.modelData.connected && row.modelData.battery >= 0 && !row.modelData.pending
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                readonly property bool low: row.modelData.battery <= 20
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: row.modelData.battery + "%"
                  color: parent.low ? bt.host.theme.system.red : bt.textMuted
                  font.family: bt.host.theme.textFontFamily
                  font.letterSpacing: bt.host.theme.tracking(bt.host.theme.textFontFamily, bt.host.theme.size.body)
                  font.pixelSize: bt.host.theme.size.body
                  font.features: { "tnum": 1 }
                }
                BatteryIcon {
                  anchors.verticalCenter: parent.verticalCenter
                  level: row.modelData.battery || 0
                  low: parent.low
                  color: bt.text
                }
              }
              Rectangle {
                id: forgetButton
                scale: forgetMouse.pressed ? 0.9 : 1
                Behavior on scale { id: scaleMotion2; MotionAnimation { theme: bt.host.theme; pace: towards(scaleMotion2.targetValue, forgetMouse.pressed ? "press" : "standard") } }
                // Fades in on hover and out quicker, and takes no clicks
                // while it fades out.
                readonly property bool shown: row.modelData.section !== "nearby" && !row.modelData.pending
                  && (rowHover.hovered || row.isSelected)
                opacity: shown ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { id: opacityMotion; MotionAnimation { theme: bt.host.theme; pace: towards(opacityMotion.targetValue, forgetButton.shown ? "fade" : "exit"); curve: towards(opacityMotion.targetValue, forgetButton.shown ? "fade" : "exit") } }
                anchors.verticalCenter: parent.verticalCenter
                width: 26; height: 26; radius: 13
                color: forgetTip.hovered ? bt.wellHover : "transparent"
                Tooltip { id: forgetTip; theme: bt.host.theme; text: "Forget This Device" }
                Cross {
                  anchors.centerIn: parent
                  color: forgetTip.hovered ? bt.text : bt.textMuted
                  pixelSize: bt.host.theme.px(15)
                }
                MouseArea {
                  id: forgetMouse
                  anchors.fill: parent
                  enabled: forgetButton.shown
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: bt.run(row.modelData, "forget", "forgetting")
                }
              }
            }
            // The audio mode: High Quality or Headset, on a chip that glides
            // between them, as Settings' segmented controls. Above the row's
            // MouseArea, so picking a mode doesn't disconnect.
            Rectangle {
              id: modeSwitch
              visible: !!row.modelData.audio
              readonly property string mode: row.modelData.audio ? row.modelData.audio.mode : ""
              readonly property var options: [
                { label: "High Quality", value: "hifi", tip: "Stereo, best codec · no microphone" },
                { label: "Headset", value: "headset", tip: "Mono, with the microphone · for calls" }
              ]
              readonly property int currentIndex: mode === "hifi" ? 0 : mode === "headset" ? 1 : -1
              readonly property real chipWidth: Math.max(modeFont.advanceWidth("High Quality"), modeFont.advanceWidth("Headset")) + 24
              FontMetrics {
                id: modeFont
                font.family: bt.host.theme.textFontFamily
                font.pixelSize: bt.host.theme.size.callout
                font.weight: Font.DemiBold
              }
              anchors.left: parent.left
              anchors.leftMargin: 52
              anchors.top: deviceLine.bottom
              anchors.topMargin: 1
              width: chipWidth * 2 + 4
              height: 26
              radius: 7
              color: bt.well
              Rectangle {
                visible: modeSwitch.currentIndex >= 0
                x: 2 + Math.max(0, modeSwitch.currentIndex) * modeSwitch.chipWidth
                y: 2
                width: modeSwitch.chipWidth
                height: parent.height - 4
                radius: 5
                color: row.modelData.connected ? bt.accent : bt.tile
                Behavior on x { MotionAnimation { theme: bt.host.theme; pace: "quick" } }
              }
              Row {
                x: 2; y: 2
                Repeater {
                  model: modeSwitch.options
                  Item {
                    required property var modelData
                    required property int index
                    readonly property bool current: index === modeSwitch.currentIndex
                    width: modeSwitch.chipWidth
                    height: modeSwitch.height - 4
                    Tooltip { id: modeTip; theme: bt.host.theme; text: parent.modelData.tip }
                    Text {
                      anchors.centerIn: parent
                      text: parent.modelData.label
                      color: parent.current ? bt.accentInk : modeTip.hovered ? bt.text : bt.textMuted
                      font.family: bt.host.theme.textFontFamily
                      font.letterSpacing: bt.host.theme.tracking(bt.host.theme.textFontFamily, bt.host.theme.size.callout)
                      font.pixelSize: bt.host.theme.size.callout
                      font.weight: parent.current ? Font.DemiBold : Font.Normal
                      Behavior on color { MotionColorAnimation { theme: bt.host.theme } }
                    }
                    MouseArea {
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: parent.current ? Qt.ArrowCursor : Qt.PointingHandCursor
                      onClicked: audio.set(row.modelData.address, parent.modelData.value)
                    }
                  }
                }
              }
            }
          }
        }
      }

      // Footer: Bluetooth Settings, Omarchy's own Bluetooth panel, below a
      // hairline when devices are listed.
      Rectangle {
        visible: list.visible
        Layout.fillWidth: true
        Layout.leftMargin: 8
        Layout.rightMargin: -6
        Layout.topMargin: 4
        Layout.bottomMargin: 4
        Layout.preferredHeight: 1
        color: bt.host.theme.fill("subtle")
      }
      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 44
        radius: 8
        color: settingsMouse.pressed ? bt.well : settingsMouse.containsMouse || (bt.usingKeys && bt.cursor === "settings") ? bt.tile : "transparent"
        Behavior on color { MotionColorAnimation { theme: bt.host.theme } }
        Chevron {
          theme: bt.host.theme
          anchors.right: parent.right
          anchors.rightMargin: 8
          anchors.verticalCenter: parent.verticalCenter
          pixelSize: 14
          color: bt.host.theme.tertiary
        }
        Text {
          anchors.left: parent.left
          anchors.leftMargin: 8
          anchors.verticalCenter: parent.verticalCenter
          text: "Bluetooth Settings…"
          color: bt.text
          font.family: bt.host.theme.textFontFamily
          font.letterSpacing: bt.host.theme.tracking(bt.host.theme.textFontFamily, bt.host.theme.size.title3)
          font.pixelSize: bt.host.theme.size.title3
        }
        MouseArea {
          id: settingsMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: bt.openSettings()
        }
      }
    }
  }
}
