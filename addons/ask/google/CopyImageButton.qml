import QtQuick

// Copies a picture to the clipboard, as the picture itself (see
// AnswerView's copyImage): an icon button, a check for a moment once copied.
IconButton {
  id: copy
  property string file: ""
  property bool copied: false
  glyph: copied ? "󰄬" : "󰆏"
  label: copied ? "Copied" : "Copy image"
  Timer { id: copiedReset; interval: 1600; onTriggered: copy.copied = false }
  onClicked: {
    if (!file) return
    answer.copyImage(file)
    copied = true
    copiedReset.restart()
  }
}
