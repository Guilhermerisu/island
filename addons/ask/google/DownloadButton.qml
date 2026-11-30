import QtQuick

// Saves to the Downloads folder, a check for a moment once saved: a picture
// (its path; see AnswerView's saveImage), or a file Google made (its block:
// copied from where it was fetched to, under its own name, or, too large to
// fetch ahead, saved from Google's link).
IconButton {
  id: download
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
  function save() {
    if (typeof file === "string") { if (file) answer.saveImage(file); return !!file }
    if (file && file.path) answer.saveFile(file.path, file.name)
    else if (file && file.href) answer.saveFromUrl(file.href, file.name)
    else return false
    return true
  }
  onClicked: {
    if (!save()) return
    saved = true
    savedReset.restart()
  }
}
