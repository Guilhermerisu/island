import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../../components"

// A code block, as on Google's page: a card in the island's grey with the
// language and a copy button on top, then the code in the colours Google
// painted it (read off the page, see search/overview.js). Code Google keeps
// folded (the code it ran to make a file) shows as a "Show code" button,
// opening the card under it.
Item {
  // The answer (see AnswerView) and the block it draws (an answer's block
  // delegate: its modelData and kind).
  required property var answer
  required property var block
  id: codeBlock
  visible: block.kind === "code"
  width: parent.width
  readonly property bool folded: !!block.modelData.folded
  property bool open: false
  // Folded code opens and closes as the sources do (see SourcesFooter):
  // slowly and evenly, the answer below moving with it, the card fading
  // with it.
  readonly property real openHeight: 10 + codeCard.height
  property real reveal: open ? openHeight : 0
  Behavior on reveal { NumberAnimation { duration: answer.host.theme.scaled(380); easing.type: Easing.InOutCubic } }
  clip: folded && reveal < openHeight
  height: visible ? (folded ? foldButton.height + reveal : codeCard.height) : 0
  PillButton {
    id: foldButton
    visible: codeBlock.folded
    theme: answer.host.theme
    label: codeBlock.open ? "Hide code" : "Show code"
    trailing: "</>"
    onClicked: codeBlock.open = !codeBlock.open
  }
  Rectangle {
    id: codeCard
    y: codeBlock.folded ? foldButton.height + 10 : 0
    visible: !codeBlock.folded || codeBlock.reveal > 0
    opacity: codeBlock.folded ? codeBlock.reveal / codeBlock.openHeight : 1
    width: parent.width
    height: codeColumn.implicitHeight + 24
    radius: 10
    color: answer.host.theme.fill("raised")
    property bool copied: false
    Timer { id: copiedReset; interval: 1400; onTriggered: codeCard.copied = false }
    Column {
      id: codeColumn
      x: 14
      y: 12
      width: parent.width - 28
      spacing: 10
      Item {
        width: parent.width
        height: 24
        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: answer.languageName(block.modelData.lang)
          color: answer.host.theme.text
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.callout
          font.weight: Font.Medium
        }
        // Copy, as an icon (a check for a moment once copied).
        Rectangle {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: 28
          height: 28
          radius: 8
          color: codeCopyMouse.containsMouse ? answer.host.theme.fill("strong") : "transparent"
          scale: codeCopyMouse.pressed ? 0.92 : 1
          Behavior on scale { MotionAnimation { theme: answer.host.theme; pace: codeCopyMouse.pressed ? "press" : "standard" } }
          Text {
            anchors.centerIn: parent
            // Material Design Icons: content-copy, check.
            text: codeCard.copied ? "󰄬" : "󰆏"
            color: codeCard.copied ? answer.host.theme.text : answer.host.theme.secondary
            font.family: answer.host.theme.fontFamily
            font.pixelSize: answer.host.theme.px(16)
          }
          MouseArea {
            id: codeCopyMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              answer.copyText(block.modelData.text)
              codeCard.copied = true
              copiedReset.restart()
            }
          }
        }
      }
      Text {
        width: parent.width
        text: block.modelData.rich ? answer.readableColours(block.modelData.rich) : block.modelData.text || ""
        textFormat: block.modelData.rich ? Text.RichText : Text.PlainText
        wrapMode: Text.WrapAnywhere
        color: answer.host.theme.text
        font.family: "monospace"
        font.pixelSize: answer.host.theme.size.body
        lineHeight: 1.25
      }
    }
  }
}
