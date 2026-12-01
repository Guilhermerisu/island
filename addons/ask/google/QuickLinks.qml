import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../../components"

// Quick web results (for a name: a brand, a site): two cards across the
// width, each with its site, title and a line of description.
ListView {
  // The answer (see AnswerView), and its turn's quick results.
  required property var answer
  property var links: []
  id: linkCards
  visible: links.length > 0
  width: parent.width
  height: 72
  orientation: ListView.Horizontal
  spacing: 8
  clip: true
  // Google gives two; never more than two, side by side across the width.
  model: links.slice(0, 2)
  interactive: false
  delegate: Rectangle {
    id: card
    required property var modelData
    width: (linkCards.width - linkCards.spacing) / 2
    height: linkCards.height
    radius: 10
    color: answer.host.theme.fill(cardHover.hovered || cardMouse.containsMouse ? "strong" : "subtle")
    Column {
      anchors.fill: parent
      anchors.leftMargin: 10
      anchors.rightMargin: 10
      anchors.topMargin: 8
      anchors.bottomMargin: 8
      spacing: 3
      Row {
        spacing: 6
        width: parent.width
        Picture {
          answer: linkCards.answer
          visible: !!card.modelData.icon
          width: 14
          height: 14
          anchors.verticalCenter: parent.verticalCenter
          file: card.modelData.icon || ""
          fillMode: Image.PreserveAspectFit
          sourceSize.width: 28
          sourceSize.height: 28
        }
        Text {
          width: parent.width - 20
          text: card.modelData.site || String(card.modelData.url).replace(/^https?:\/\/(www\.)?/, "").split("/")[0]
          elide: Text.ElideRight
          color: answer.host.theme.withAlpha(answer.host.theme.text, 0.65)
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.subheadline
        }
      }
      Text {
        width: parent.width
        text: card.modelData.title
        elide: Text.ElideRight
        color: answer.host.theme.text
        font.family: answer.host.theme.textFontFamily
        font.pixelSize: answer.host.theme.size.callout
        font.weight: Font.Medium
      }
      Text {
        width: parent.width
        text: card.modelData.snippet || ""
        visible: text !== ""
        elide: Text.ElideRight
        color: answer.host.theme.secondary
        font.family: answer.host.theme.textFontFamily
        font.pixelSize: answer.host.theme.size.footnote
      }
    }
    HoverHandler {
      id: cardHover
      cursorShape: Qt.PointingHandCursor
    }
    MouseArea {
      id: cardMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: answer.openUrl(card.modelData.url || card.modelData.href)
    }
  }
}
