import QtQuick

// Saves a picture to the Downloads folder (see AnswerView's saveImage): an
// icon button with DownloadIcon, a check for a moment once saved.
IconButton {
  id: download
  property string file: ""
  property bool saved: false
  glyph: "󰄬"
  label: saved ? "Saved to Downloads" : "Download"
  art: saved ? null : arrowIntoTray
  Component {
    id: arrowIntoTray
    DownloadIcon { size: download.theme.px(18); color: download.ink }
  }
  Timer { id: savedReset; interval: 1600; onTriggered: download.saved = false }
  onClicked: {
    if (!file) return
    answer.saveImage(file)
    saved = true
    savedReset.restart()
  }
}
