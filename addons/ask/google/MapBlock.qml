import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../../components"

// A map, as Google draws it (its picture, pins included), and its legend.
// The page has no link to the map, so a click opens Google Maps searching
// the question.
Column {
  id: mapBlock
  // The answer (see AnswerView) and the block it draws (an answer's block
  // delegate: its modelData and kind).
  required property var answer
  required property var block
  visible: block.kind === "map"
  width: parent.width
  spacing: 8
  ClippingRectangle {
    id: mapPicture
    readonly property bool lit: mapHover.hovered || mapMouse.containsMouse
    width: parent.width
    // Always the shape Google gives its maps (652 by 276), the picture cut
    // to it: the page grows the map open as it writes, so its size then is
    // no guide, and the place it keeps never moves.
    height: block.kind === "map" ? Math.round(width * 276 / 652) : 0
    radius: 12
    color: answer.host.theme.fill("subtle")
    Picture {
      answer: mapBlock.answer
      anchors.fill: parent
      // Held in place while the answer's written, picture or not yet.
      file: block.kind !== "map" ? "" : block.modelData.src || (answer.streaming && block.live ? "pending" : "")
    }
    // Lit under the pointer, and the corner's "open" mark.
    Rectangle {
      anchors.fill: parent
      color: answer.host.theme.text
      opacity: mapPicture.lit ? 0.08 : 0
      Behavior on opacity { MotionAnimation { theme: answer.host.theme; pace: "quick"; curve: "fade" } }
    }
    Rectangle {
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: 10
      width: 30
      height: 30
      radius: 15
      color: answer.host.theme.solid(mapPicture.lit ? "stronger" : "raised")
      Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
      Text {
        anchors.centerIn: parent
        text: "󰏌"
        color: answer.host.theme.text
        font.family: answer.host.theme.fontFamily
        font.pixelSize: answer.host.theme.px(15)
      }
    }
    HoverHandler { id: mapHover; cursorShape: Qt.PointingHandCursor }
    MouseArea {
      id: mapMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      // On Google Maps, searching the question (the places the answer maps).
      onClicked: answer.openUrl("https://www.google.com/maps/search/" + encodeURIComponent(answer.question))
    }
  }
  Flow {
    visible: block.kind === "map" && (block.modelData.legend || []).length > 0
    width: parent.width
    spacing: 14
    Repeater {
      model: block.kind === "map" ? (block.modelData.legend || []) : []
      delegate: Row {
        required property var modelData
        spacing: 6
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: 10
          height: 10
          radius: 5
          // Google's colour for the kind, lifted only if it would be
          // hard to see on the island (see readableColours).
          color: modelData.colour ? answer.readable(modelData.colour) : answer.host.theme.secondary
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          text: modelData.label
          color: answer.host.theme.text
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.callout
        }
      }
    }
  }
}
