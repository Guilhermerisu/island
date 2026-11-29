import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../../components"

// The answer's photo carousel: three photos and a bit of the next, moved by
// arrows on its edges; its corners rounded, and as wide as its photos.
Item {
  // The answer (see AnswerView), and its turn's photos (files, or
  // "pending" while they come).
  required property var answer
  property var images: []
  id: carouselBox
  visible: images.length > 0
  // As wide as its photos (up to the column), so its rounded end is
  // the last photo's, however few there are.
  readonly property real tileWidth: (parent.width - 3 * 4) / 3.3
  width: Math.min(parent.width, images.length * (tileWidth + 4) - 4)
  height: Math.round(tileWidth * 0.75)
// The rounded shape the whole carousel is cut to.
Rectangle {
  id: carouselShape
  anchors.fill: parent
  radius: 14
  visible: false
  layer.enabled: true
}
ListView {
  id: carousel
  anchors.fill: parent
  // Cut to carouselShape: its corners round, the pictures inside square.
  layer.enabled: true
  layer.effect: MultiEffect {
    maskEnabled: true
    maskSource: carouselShape
    maskThresholdMin: 0.5
    maskSpreadAtMin: 1.0
  }
  readonly property real tileWidth: carouselBox.tileWidth
  orientation: ListView.Horizontal
  spacing: 4
  clip: true
  // Moved by its arrows only.
  interactive: false
  model: carouselBox.images
  delegate: Item {
    id: tile
    required property string modelData
    width: carousel.tileWidth
    height: carousel.height
    Picture {
      id: picture
      answer: carouselBox.answer
      anchors.fill: parent
      file: tile.modelData
      // Decoded at the size it's shown (twice, for sharp HiDPI), not
      // the photo's own: a large picture never sits in memory whole.
      sourceSize.width: Math.round(tile.width * 2)
      sourceSize.height: Math.round(tile.height * 2)
    }
  }
  // Gliding to a spot for an arrow, rather than jumping there.
  readonly property real maxX: Math.max(0, contentWidth - width)
  readonly property real step: tileWidth + spacing
  function glide(to) {
    glider.stop()
    glider.to = Math.max(0, Math.min(maxX, to))
    glider.start()
  }
  MotionAnimation { id: glider; target: carousel; property: "contentX"; theme: answer.host.theme; pace: "morph"; curve: "morph" }
}
  // Arrows at the sides, as on Google's: a tile further each click,
  // shown only when there's more that way.
  Repeater {
    model: [-1, 1]
    delegate: Rectangle {
      id: arrow
      required property int modelData
      readonly property bool more: modelData < 0 ? carousel.contentX > 1 : carousel.contentX < carousel.maxX - 1
      z: 2
      width: 28
      height: 28
      radius: 14
      // Inside the carousel's ends, over its pictures (the answer's column
      // is as wide as the reply box: nothing past it).
      x: modelData < 0 ? 8 : carouselBox.width - width - 8
      anchors.verticalCenter: parent.verticalCenter
      // The island's own greys, opaque over the picture, like its chips.
      color: arrowMouse.containsMouse ? answer.host.theme.solid("stronger") : answer.host.theme.solid("raised")
      Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
      scale: arrowMouse.pressed ? 0.92 : 1
      Behavior on scale { MotionAnimation { theme: answer.host.theme; pace: arrowMouse.pressed ? "press" : "standard" } }
      opacity: more ? 1 : 0
      visible: opacity > 0.01
      Behavior on opacity { MotionAnimation { theme: answer.host.theme; pace: "quick"; curve: "fade" } }
      Chevron {
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: arrow.modelData < 0 ? -1 : 1
        theme: answer.host.theme
        angle: arrow.modelData < 0 ? 180 : 0
        color: answer.host.theme.text
        pixelSize: answer.host.theme.px(15)
      }
      MouseArea {
        id: arrowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          var from = glider.running ? glider.to : carousel.contentX
          // Snap to a tile's edge, a whole tile further.
          carousel.glide(Math.round(from / carousel.step) * carousel.step + arrow.modelData * carousel.step)
        }
      }
    }
  }
}
