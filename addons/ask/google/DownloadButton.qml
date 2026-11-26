import QtQuick
import "../../../components"

// Saves a picture to the Downloads folder (see AnswerView's saveImage); a
// check for a moment once it's saved.
Rectangle {
  id: button
  required property var answer
  property string file: ""
  property bool saved: false
  readonly property bool lit: buttonHover.hovered || buttonMouse.containsMouse
  width: 34
  height: 34
  radius: 17
  color: answer.host.theme.solid(lit ? "stronger" : "raised")
  Behavior on color { MotionColorAnimation { theme: button.answer.host.theme } }
  scale: buttonMouse.pressed ? 0.92 : 1
  Behavior on scale { MotionAnimation { theme: button.answer.host.theme; pace: buttonMouse.pressed ? "press" : "standard" } }
  Timer { id: savedReset; interval: 1600; onTriggered: button.saved = false }
  Text {
    anchors.centerIn: parent
    // Material Design Icons: download, check.
    text: button.saved ? "󰄬" : "󰇚"
    color: button.answer.host.theme.text
    font.family: button.answer.host.theme.fontFamily
    font.pixelSize: button.answer.host.theme.px(17)
  }
  HoverHandler { id: buttonHover; cursorShape: Qt.PointingHandCursor }
  MouseArea {
    id: buttonMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: {
      if (!button.file) return
      button.answer.saveImage(button.file)
      button.saved = true
      savedReset.restart()
    }
  }
}
