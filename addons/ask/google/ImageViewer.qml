import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import "../../../components"

// An image shown large, over everything on the screen: the screen dimmed,
// the image at its full size (smaller only if it doesn't fit), rounded, with its
// download and close buttons. Esc, the close button or a click outside it
// closes it.
PanelWindow {
  id: viewer
  required property var answer
  property string file: ""
  signal dismissed()
  readonly property var theme: answer.host.theme

  color: "transparent"
  anchors { top: true; bottom: true; left: true; right: true }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "omarchy-island-image"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

  Item {
    id: stage
    anchors.fill: parent
    focus: true
    Keys.onEscapePressed: viewer.dismissed()
    opacity: 0
    Component.onCompleted: opacity = 1
    Behavior on opacity { MotionAnimation { theme: viewer.theme; pace: "standard"; curve: "fade" } }

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.78)
    }
    MouseArea { anchors.fill: parent; onClicked: viewer.dismissed() }

    // The image at its own size (never stretched: that blurs it), made
    // smaller only when it doesn't fit most of the screen.
    Image {
      id: probe
      visible: false
      source: viewer.file ? "file://" + viewer.file : ""
    }
    readonly property real fit: probe.implicitWidth > 0
      ? Math.min(1, width * 0.9 / probe.implicitWidth, height * 0.84 / probe.implicitHeight) : 1
    ClippingRectangle {
      id: frame
      width: Math.round(probe.implicitWidth * stage.fit)
      height: Math.round(probe.implicitHeight * stage.fit)
      // Centred on whole pixels: half a pixel off blurs it.
      x: Math.round((stage.width - width) / 2)
      y: Math.round((stage.height - height) / 2 + 18)
      radius: 18
      color: viewer.theme.fill("subtle")
      scale: stage.opacity < 1 ? 0.97 : 1
      Behavior on scale { MotionAnimation { theme: viewer.theme; pace: "standard" } }
      Image {
        anchors.fill: parent
        source: viewer.file ? "file://" + viewer.file : ""
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
      }
      // A click on the image itself doesn't close it.
      MouseArea { anchors.fill: parent }
    }
    Row {
      anchors.right: frame.right
      anchors.bottom: frame.top
      anchors.bottomMargin: 10
      spacing: 6
      CopyImageButton { answer: viewer.answer; file: viewer.file; onPicture: true }
      DownloadButton { answer: viewer.answer; file: viewer.file; onPicture: true }
      IconButton {
        answer: viewer.answer
        glyph: "󰅖"
        label: "Close"
        onPicture: true
        onClicked: viewer.dismissed()
      }
    }
  }
}
