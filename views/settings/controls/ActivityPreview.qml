pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import "../../../components"

// Static samples only: no live trackers, personal data, or ambient animations.
Item {
  id: preview
  required property var view
  required property string kind
  readonly property color accent: view.accent
  readonly property string iconFont: view.host.theme.fontFamily
  readonly property bool colorfulActivities: !!view.settings.colorfulLiveActivities
  readonly property bool transfer: kind === "downloads" || kind === "updates"
  readonly property color positiveColor: colorfulActivities ? preview.view.host.theme.system.green : accent
  readonly property color recordingColor: colorfulActivities ? preview.view.host.theme.system.red : accent
  // Each kind's sample: the leading glyph (in glyphColor, accent by default),
  // the label after it (centred and bold, as the pill's clock, with
  // `clock`), and the status trailing (in statusColor). Kinds with
  // their own layout (bluetooth, media, workspace, volume) draw the rest below.
  readonly property var sample: ({
    media: { glyph: "󰝚", glyphColor: preview.view.text },
    bluetooth: { glyph: "󰋋", glyphColor: preview.view.text },
    playback: { glyph: "󰏤", glyphColor: preview.view.text, label: "Song Title - Artist" },
    clipboard: { glyph: "󰆏", label: "Hello, world!", status: "Copied", statusColor: accent },
    downloads: { glyph: "󰁅", glyphColor: positiveColor, label: "12:34", clock: true, status: "2 MB/s", statusColor: positiveColor },
    updates: { glyph: "󰏗", glyphColor: positiveColor, label: "12:34", clock: true, status: "Updating", statusColor: positiveColor },
    network: { glyph: "󰤨", label: "Home", status: "Connected", statusColor: accent },
    battery: { label: "Charging", status: "64%", statusColor: positiveColor },
    recording: { label: "12:34", clock: true, status: "01:23", statusColor: recordingColor }
  })[kind] || ({})
  readonly property string glyph: sample.glyph || ""

  Rectangle {
    id: pill
    anchors.centerIn: parent
    width: 196
    height: preview.kind === "bluetooth" ? 52 : 40
    scale: Math.min(1.06, preview.width / width)
    radius: height / 2
    color: preview.view.host.theme.surfaceBackground
    border.width: preview.view.host.theme.isLiquidGlass ? 0 : (preview.view.host.theme.isLight ? 1 : 0)
    border.color: preview.view.host.theme.hairline
    clip: true
    LiquidGlassOverlay {
      anchors.fill: parent
      theme: preview.view.host.theme
      topRadius: pill.radius
      bottomRadius: pill.radius
      strengthScale: 0.9
      interactive: false
    }
    layer.enabled: visible
    layer.effect: MultiEffect {
      shadowEnabled: true
      shadowColor: "#000000"
      shadowOpacity: 0.28
      shadowBlur: 0.55
      shadowVerticalOffset: 3
    }

    VolumeLevel {
      anchors.fill: parent
      visible: preview.kind === "volume" || preview.kind === "brightness"
      theme: preview.view.host.theme
      level: preview.kind === "brightness" ? 0.4 : 0.18
      icon: preview.kind === "brightness" ? "󰍹" : ""
      animateLevel: false
    }
    Row {
      anchors.centerIn: parent
      visible: preview.kind === "workspace"
      // As WorkspacePill: 18px slots 8 apart, 6px dots (the text colour at
      // 0.75 with windows, 0.2 empty), and a capsule just past its slot.
      spacing: 8
      Repeater {
        model: 5
        delegate: Item {
          id: workspace
          required property int index
          width: 18; height: 18
          Rectangle {
            anchors.centerIn: parent
            width: workspace.index === 1 ? 22 : 6
            height: workspace.index === 1 ? 18 : 6
            radius: height / 2
            color: workspace.index === 1 ? (preview.colorfulActivities ? preview.view.text : preview.accent) : preview.view.host.theme.withAlpha(preview.view.host.theme.text, workspace.index < 3 ? 0.75 : 0.2)
            Text {
              anchors.centerIn: parent
              visible: workspace.index === 1
              text: "2"
              color: preview.colorfulActivities ? preview.view.panel : preview.view.accentInk
              font.family: preview.view.host.theme.textFontFamily
              font.letterSpacing: preview.view.host.theme.tracking(preview.view.host.theme.textFontFamily, preview.view.host.theme.size.callout)
              font.pixelSize: preview.view.host.theme.size.callout
              font.weight: Font.Medium
              font.features: { "tnum": 1 }
            }
          }
        }
      }
    }

    // Shared leading glyph: album-cover tile, transfer ring, or device icon.
    Rectangle {
      id: leading
      x: preview.kind === "media" ? 8 : 12
      anchors.verticalCenter: parent.verticalCenter
      width: 28; height: 28
      visible: preview.glyph !== ""
      radius: preview.transfer ? 14 : 7
      color: preview.kind === "media" ? Qt.tint(preview.view.well, preview.view.host.theme.accentFill("ring")) : "transparent"
      border.width: preview.transfer ? 2 : 0
      border.color: preview.transfer ? preview.positiveColor : preview.accent
      Text {
        anchors.centerIn: parent
        visible: preview.glyph !== ""
        text: preview.glyph
        color: preview.sample.glyphColor || preview.accent
        font.family: preview.iconFont
        font.pixelSize: preview.kind === "bluetooth" ? preview.view.host.theme.px(27) : preview.transfer ? preview.view.host.theme.px(13) : preview.view.host.theme.px(17)
      }
    }
    Rectangle {
      x: 17
      anchors.verticalCenter: parent.verticalCenter
      visible: preview.kind === "recording"
      width: 10; height: 10; radius: 5
      color: preview.recordingColor
    }
    BatteryIcon {
      x: 12
      anchors.verticalCenter: parent.verticalCenter
      visible: preview.kind === "battery"
      width: 25; height: 12
      level: 64
      charging: true
      color: preview.view.text
      chargingColor: preview.positiveColor
      lowColor: preview.colorfulActivities ? preview.view.host.theme.system.red : preview.accent
    }
    Text {
      readonly property bool clock: !!preview.sample.clock
      x: clock ? (parent.width - width) / 2 : preview.kind === "battery" ? 47 : 43
      anchors.verticalCenter: parent.verticalCenter
      visible: !!preview.sample.label
      text: preview.sample.label || ""
      color: preview.view.host.theme.text
      font.family: preview.view.host.theme.textFontFamily
      font.letterSpacing: preview.view.host.theme.tracking(preview.view.host.theme.textFontFamily, clock ? preview.view.host.theme.px(12) : preview.view.host.theme.px(10))
      font.pixelSize: clock ? preview.view.host.theme.px(12) : preview.view.host.theme.px(10)
      font.weight: clock ? Font.DemiBold : Font.Normal
    }
    Text {
      anchors.right: parent.right
      anchors.rightMargin: 12
      anchors.verticalCenter: parent.verticalCenter
      visible: !!preview.sample.status
      text: preview.sample.status || ""
      color: preview.sample.statusColor || preview.view.text
      font.family: preview.view.host.theme.textFontFamily
      font.letterSpacing: preview.view.host.theme.tracking(preview.view.host.theme.textFontFamily, preview.view.host.theme.size.footnote)
      font.pixelSize: preview.view.host.theme.size.footnote
      font.weight: Font.DemiBold
    }
    Column {
      x: 52
      anchors.verticalCenter: parent.verticalCenter
      visible: preview.kind === "bluetooth"
      spacing: 1
      Text {
        text: "Connected"
        color: preview.view.textMuted
        font.family: preview.view.host.theme.textFontFamily
        font.letterSpacing: preview.view.host.theme.tracking(preview.view.host.theme.textFontFamily, preview.view.host.theme.size.footnote)
        font.pixelSize: preview.view.host.theme.size.footnote
      }
      Text { text: "Headphones"; color: preview.view.host.theme.text; font.family: preview.view.host.theme.textFontFamily; font.letterSpacing: preview.view.host.theme.tracking(preview.view.host.theme.textFontFamily, preview.view.host.theme.size.callout); font.pixelSize: preview.view.host.theme.size.callout }
    }
    Rectangle {
      anchors.right: parent.right
      anchors.rightMargin: 12
      anchors.verticalCenter: parent.verticalCenter
      visible: preview.kind === "bluetooth"
      width: 30; height: 30; radius: 15
      color: "transparent"
      border.width: 2
      border.color: preview.colorfulActivities ? preview.view.host.theme.system.green : preview.accent
      Text { anchors.centerIn: parent; text: "72"; color: preview.colorfulActivities ? preview.view.host.theme.system.green : preview.accent; font.family: preview.view.host.theme.textFontFamily; font.letterSpacing: preview.view.host.theme.tracking(preview.view.host.theme.textFontFamily, preview.view.host.theme.size.footnote); font.pixelSize: preview.view.host.theme.size.footnote }
    }
    Text {
      anchors.centerIn: parent
      visible: preview.kind === "media"
      text: "12:34"
      color: preview.view.host.theme.text
      font.family: preview.view.host.theme.textFontFamily
      font.letterSpacing: preview.view.host.theme.tracking(preview.view.host.theme.textFontFamily, preview.view.host.theme.size.callout)
      font.pixelSize: preview.view.host.theme.size.callout
      font.weight: Font.DemiBold
    }
    Row {
      anchors.right: parent.right
      anchors.rightMargin: 15
      anchors.verticalCenter: parent.verticalCenter
      visible: preview.kind === "media"
      spacing: 3
      Repeater {
        model: [8, 16, 22, 12, 18]
        delegate: Rectangle {
          required property int modelData
          anchors.verticalCenter: parent.verticalCenter
          width: 3; height: modelData; radius: 1.5
          color: preview.accent
        }
      }
    }
  }
}
