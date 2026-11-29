import QtQuick
import Quickshell.Widgets
import "../../../components"

// A video in the answer (see overview.js videoCards), as Google shows it: a
// card with its thumbnail (its length over it), its title and its lines
// (views, "YouTube · channel"); a click opens it in the browser.
Rectangle {
  id: card
  // The answer (see AnswerView) and the block it draws.
  required property var answer
  required property var block
  readonly property var theme: answer.host.theme
  readonly property var video: block.kind === "video" ? block.modelData : ({})
  visible: block.kind === "video"
  width: parent.width
  height: visible ? 96 : 0
  radius: 14
  color: theme.fill(cardHover.hovered ? "strong" : "raised")
  Behavior on color { MotionColorAnimation { theme: card.theme } }
  scale: cardMouse.pressed ? 0.98 : 1
  Behavior on scale { id: cardScale; MotionAnimation { theme: card.theme; pace: towards(cardScale.targetValue, cardMouse.pressed ? "press" : "standard") } }

  // The thumbnail, 16:9, its corners the card's on the left.
  ClippingRectangle {
    id: thumb
    width: Math.round(card.height * 16 / 9)
    height: card.height
    topLeftRadius: card.radius
    bottomLeftRadius: card.radius
    color: card.theme.fill("strong")
    Picture {
      anchors.fill: parent
      answer: card.answer
      file: card.video.img || ""
      fillMode: Image.PreserveAspectCrop
      sourceSize.width: Math.round(thumb.width * 2)
      sourceSize.height: Math.round(thumb.height * 2)
    }
    // A play mark in the middle.
    Rectangle {
      anchors.centerIn: parent
      width: 30
      height: 30
      radius: 15
      color: Qt.rgba(0, 0, 0, 0.55)
      Text {
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: 1
        text: "󰐊"
        color: "white"
        font.family: card.theme.fontFamily
        font.pixelSize: card.theme.px(18)
      }
    }
    // Its length, bottom right.
    Rectangle {
      visible: !!card.video.duration
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: 6
      width: lengthText.implicitWidth + 10
      height: 18
      radius: 5
      color: Qt.rgba(0, 0, 0, 0.7)
      Text {
        id: lengthText
        anchors.centerIn: parent
        text: card.video.duration || ""
        color: "white"
        font.family: card.theme.textFontFamily
        font.pixelSize: card.theme.size.footnote
        font.weight: Font.Medium
      }
    }
  }
  Column {
    anchors.left: thumb.right
    anchors.leftMargin: 14
    anchors.right: parent.right
    anchors.rightMargin: 14
    anchors.verticalCenter: parent.verticalCenter
    spacing: 4
    Text {
      width: parent.width
      text: card.video.title || ""
      wrapMode: Text.Wrap
      maximumLineCount: 2
      elide: Text.ElideRight
      color: card.theme.text
      font.family: card.theme.textFontFamily
      font.pixelSize: card.theme.size.body
      font.weight: Font.Medium
    }
    Repeater {
      model: card.video.details || []
      delegate: Text {
        required property string modelData
        width: parent.width
        text: modelData
        elide: Text.ElideRight
        color: card.theme.secondary
        font.family: card.theme.textFontFamily
        font.pixelSize: card.theme.size.footnote
      }
    }
  }
  HoverHandler { id: cardHover; cursorShape: Qt.PointingHandCursor }
  MouseArea {
    id: cardMouse
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: card.answer.openUrl(card.video.href)
  }
}
