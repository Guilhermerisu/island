import QtQuick
import "../../../components"

// A file Google made for the request (a CSV, a PDF, a document), as a card:
// its type, name and size; Preview (in the island, see FileViewer: a look
// at it before it's saved anywhere) or Open (in the user's own app, one the
// island can't show), and Download.
Rectangle {
  id: card
  // The answer (see AnswerView) and the block it draws.
  required property var answer
  required property var block
  readonly property var theme: answer.host.theme
  readonly property var file: block.modelData
  // Fetched (overview.py keeps it in a folder of its own, with its preview)
  // once the answer's in; until then the card holds its place.
  readonly property bool kept: !!file.path
  readonly property var preview: file.preview || null
  // Over FILE_MAX (see overview.py): not fetched, no preview; saved from
  // Google's link.
  readonly property bool tooLarge: !!file.tooLarge
  // Still being made or fetched: the answer shows "Generating file…" in its
  // place (see AnswerView).
  readonly property bool making: !kept && !tooLarge && answer.busy && block.live
  visible: block.kind === "file" && !making
  width: parent.width
  height: visible ? 68 : 0
  radius: 14
  color: theme.fill("raised")

  readonly property string type: String(file.type || "").toLowerCase()
  readonly property var look: answer.fileLook(type)

  Rectangle {
    id: badge
    x: 14
    anchors.verticalCenter: parent.verticalCenter
    width: 40
    height: 40
    radius: 10
    color: card.theme.withAlpha(card.look.color, 0.16)
    Text {
      anchors.centerIn: parent
      text: card.look.glyph
      color: card.look.color
      font.family: card.theme.fontFamily
      font.pixelSize: card.theme.px(22)
    }
  }
  Column {
    anchors.left: badge.right
    anchors.leftMargin: 12
    anchors.right: actions.left
    anchors.rightMargin: 10
    anchors.verticalCenter: parent.verticalCenter
    spacing: 2
    Text {
      width: parent.width
      text: card.file.name || card.file.title || "File"
      elide: Text.ElideMiddle
      color: card.theme.text
      font.family: card.theme.textFontFamily
      font.pixelSize: card.theme.size.body
      font.weight: Font.Medium
    }
    Text {
      width: parent.width
      text: card.tooLarge ? card.answer.fileDetails(card.file) + " · Too large to preview"
        : card.kept ? card.answer.fileDetails(card.file) : card.type.toUpperCase()
      elide: Text.ElideRight
      color: card.theme.secondary
      font.family: card.theme.textFontFamily
      font.pixelSize: card.theme.size.footnote
    }
  }
  Row {
    id: actions
    anchors.right: parent.right
    anchors.rightMargin: 14
    anchors.verticalCenter: parent.verticalCenter
    spacing: 6
    PillButton {
      theme: card.theme
      anchors.verticalCenter: parent.verticalCenter
      // (Shown in the island if it can be, else in the user's own app: see
      // AnswerView's openFile.)
      visible: card.kept
      label: card.preview || card.type === "pdf" ? "Preview" : "Open"
      onClicked: card.answer.openFile(card.file)
    }
    FileDownloadButton {
      answer: card.answer
      anchors.verticalCenter: parent.verticalCenter
      visible: card.kept || (card.tooLarge && !!card.file.href)
      file: card.file
    }
  }
}
