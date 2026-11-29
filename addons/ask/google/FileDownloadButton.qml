import QtQuick

// Saves a file Google made to the Downloads folder under its own name (see
// AnswerView's saveFile): DownloadButton's look, for a file.
IconButton {
  id: download
  // The file block (its path and name).
  property var file: null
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
    // Fetched: copied from where it is; too large to fetch ahead: saved
    // from Google's link.
    if (file.path) answer.saveFile(file.path, file.name)
    else if (file.href) answer.saveFromUrl(file.href, file.name)
    else return
    saved = true
    savedReset.restart()
  }
}
