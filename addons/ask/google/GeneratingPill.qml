import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import "../../../components"

// While Google makes an image: a pill with its line ("Generating image…"),
// Google's four colours, a touch softened, circling its edge as a solid
// line, and a faint wash of them inside.
Item {
  id: pill
  required property var answer
  property string text: ""
  property bool running: true
  readonly property var theme: answer.host.theme
  readonly property real rim: 1.5
  implicitWidth: label.implicitWidth + 36
  implicitHeight: 38

  // Fading in where it shows (never drawn in as the island grows to it).
  opacity: 0
  onVisibleChanged: if (visible) { opacity = 0; appear.restart() }
  Component.onCompleted: if (visible) appear.restart()
  MotionAnimation { id: appear; theme: pill.theme; target: pill; property: "opacity"; from: 0; to: 1; pace: "fade"; curve: "fade" }

  // The edge: a conical sweep of Google's colours, turning, with the pill's
  // middle laid over it (so only its rim shows).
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
          GradientStop { position: 0.00; color: "#488fed" }
          GradientStop { position: 0.25; color: "#e15951" }
          GradientStop { position: 0.50; color: "#fabc33" }
          GradientStop { position: 0.75; color: "#4ba565" }
          GradientStop { position: 1.00; color: "#488fed" }
        }
        PathRectangle { width: pill.width; height: pill.height; radius: pill.height / 2 }
      }
    }
  }
  QtObject {
    id: sweep
    property real angle: 0
    NumberAnimation on angle { running: pill.running; from: 0; to: 360; duration: 3600; loops: Animation.Infinite }
  }
  MultiEffect {
    anchors.fill: sweepShape
    source: sweepShape
    opacity: 0.85
  }

  // The middle: the island's background under a faint wash of the colours.
  Rectangle {
    anchors.fill: parent
    anchors.margins: pill.rim
    radius: height / 2
    color: pill.theme.isLiquidGlass ? pill.theme.popoverSurface : pill.theme.background
    clip: true
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      opacity: 0.04
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.00; color: "#488fed" }
        GradientStop { position: 0.33; color: "#e15951" }
        GradientStop { position: 0.66; color: "#fabc33" }
        GradientStop { position: 1.00; color: "#4ba565" }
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
