import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

// While Google makes an image: a pill with its line ("Generating image…"),
// Google's four colours circling its edge as a soft glow, and a faint wash
// of them inside.
Item {
  id: pill
  required property var answer
  property string text: ""
  property bool running: true
  readonly property var theme: answer.host.theme
  readonly property real rim: 2
  implicitWidth: label.implicitWidth + 36
  implicitHeight: 38

  // The edge: a conical sweep of Google's colours, turning, blurred to a
  // glow, with the pill's middle laid over it (so only its rim shows).
  Item {
    id: sweepShape
    anchors.fill: parent
    visible: false
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        strokeWidth: 0
        strokeColor: "transparent"
        fillGradient: ConicalGradient {
          centerX: pill.width / 2
          centerY: pill.height / 2
          angle: sweep.angle
          GradientStop { position: 0.00; color: "#4285f4" }
          GradientStop { position: 0.25; color: "#ea4335" }
          GradientStop { position: 0.50; color: "#fbbc04" }
          GradientStop { position: 0.75; color: "#34a853" }
          GradientStop { position: 1.00; color: "#4285f4" }
        }
        PathRectangle { width: pill.width; height: pill.height; radius: pill.height / 2 }
      }
    }
  }
  QtObject {
    id: sweep
    property real angle: 0
    NumberAnimation on angle { running: pill.running; from: 0; to: 360; duration: 2400; loops: Animation.Infinite }
  }
  MultiEffect {
    anchors.fill: sweepShape
    source: sweepShape
    blurEnabled: true
    blur: 0.35
    blurMax: 12
  }

  // The middle: the island's background under a faint wash of the colours.
  Rectangle {
    anchors.fill: parent
    anchors.margins: pill.rim
    radius: height / 2
    color: pill.theme.background
    clip: true
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      opacity: 0.08
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.00; color: "#4285f4" }
        GradientStop { position: 0.33; color: "#ea4335" }
        GradientStop { position: 0.66; color: "#fbbc04" }
        GradientStop { position: 1.00; color: "#34a853" }
      }
    }
    Text {
      id: label
      anchors.centerIn: parent
      text: pill.text
      color: pill.theme.text
      font.family: pill.theme.textFontFamily
      font.pixelSize: pill.theme.size.body
      font.weight: Font.Medium
      SequentialAnimation on opacity {
        running: pill.running
        loops: Animation.Infinite
        NumberAnimation { from: 1; to: 0.55; duration: 900; easing.type: Easing.InOutSine }
        NumberAnimation { from: 0.55; to: 1; duration: 900; easing.type: Easing.InOutSine }
      }
    }
  }
}
