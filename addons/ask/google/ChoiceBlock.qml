import QtQuick
import "../../../components"

// Google asking which (a colour, a style) before it goes on (see
// overview.js readChoices): each question with its options (one, or several
// for checkboxes), and its button (Google's own words), on once each has a
// pick. Sent, Google's page is answered (see AnswerView's choose): the
// picks go in the conversation as the user's message, and Google's next
// answer comes after them. Answered (an earlier turn), they stay as they
// were, not to be answered again.
Column {
  id: choices
  required property var answer
  required property var block
  readonly property var theme: answer.host.theme
  visible: block.kind === "choices"
  width: parent.width
  // Apart from the card above it, and each question from the one before.
  topPadding: choices.theme.px(16)
  spacing: choices.theme.px(20)

  readonly property var questions: block.kind === "choices" ? block.modelData.questions || [] : []
  // Each question's picks (the options' values).
  property var picks: []
  readonly property bool ready: questions.length > 0 && block.live && !answer.busy && answer.written
    && questions.every(function(q, i) { return (picks[i] || []).length > 0 })
  // The picks, as the user's message: each question's, a line.
  readonly property string said: questions.map(function(q, i) { return (picks[i] || []).join(", ") })
    .filter(function(x) { return x }).join("\n")
  function toggle(i, value, several) {
    var next = picks.slice()
    var mine = (next[i] || []).slice()
    var at = mine.indexOf(value)
    if (several) { if (at >= 0) mine.splice(at, 1); else mine.push(value) }
    else mine = [value]
    next[i] = mine
    picks = next
  }

  Repeater {
    model: choices.questions
    delegate: Column {
      id: question
      required property var modelData
      required property int index
      width: choices.width
      spacing: 6
      Text {
        width: parent.width
        text: question.modelData.text
        wrapMode: Text.Wrap
        color: choices.theme.text
        font.family: choices.theme.textFontFamily
        font.pixelSize: choices.theme.size.title3
        font.weight: Font.DemiBold
        bottomPadding: 4
      }
      Repeater {
        model: question.modelData.options
        delegate: Rectangle {
          id: option
          required property string modelData
          readonly property bool picked: (choices.picks[question.index] || []).indexOf(modelData) >= 0
          width: question.width
          height: optionLabel.implicitHeight + 20
          radius: 10
          color: optionHover.hovered ? choices.theme.fill("raised") : "transparent"
          Behavior on color { MotionColorAnimation { theme: choices.theme } }
          // Its mark: a ring (one of them) or a box (several), filled when
          // picked.
          Rectangle {
            id: mark
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            width: choices.theme.px(18)
            height: width
            radius: question.modelData.several ? choices.theme.px(4) : width / 2
            color: "transparent"
            border.width: 1.5
            border.color: option.picked ? choices.theme.text : choices.theme.secondary
            Rectangle {
              anchors.centerIn: parent
              width: parent.width - choices.theme.px(8)
              height: width
              radius: question.modelData.several ? choices.theme.px(2) : width / 2
              color: choices.theme.text
              scale: option.picked ? 1 : 0
              Behavior on scale { MotionAnimation { theme: choices.theme; pace: "quick" } }
            }
          }
          Text {
            id: optionLabel
            anchors.left: mark.right
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: option.modelData
            wrapMode: Text.Wrap
            color: choices.theme.text
            font.family: choices.theme.textFontFamily
            font.pixelSize: choices.theme.size.body
          }
          MouseArea {
            id: optionHover
            readonly property bool hovered: containsMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: choices.block.live
            cursorShape: Qt.PointingHandCursor
            onClicked: choices.toggle(question.index, option.modelData, question.modelData.several)
          }
        }
      }
    }
  }

  // Google's button (its own words), on once each question has a pick.
  Item {
    visible: choices.block.live
    width: parent.width
    height: sendButton.height
    PillButton {
      id: sendButton
      theme: choices.theme
      anchors.right: parent.right
      strong: true
      label: choices.block.kind === "choices" && choices.block.modelData.send ? choices.block.modelData.send : "Send"
      trailing: "→"
      enabled: choices.ready
      onClicked: choices.answer.choose(choices.picks, choices.said)
    }
  }
}
