import QtQuick
import Quickshell.Widgets
import "../../../components"

// An image Google made for the request, at full size: rounded, a download
// button on it, and a click to see it large over the screen (see
// ImageViewer, which has its own download).
ClippingRectangle {
  id: made
  // The answer (see AnswerView) and the block it draws.
  required property var answer
  required property var block
  readonly property bool lit: madeHover.hovered || madeMouse.containsMouse
  visible: block.kind === "generated" && !!block.modelData.src
  // Any shape: at most the column's width and maxHeight tall, by its own
  // proportions (a landscape one takes the width, a portrait one keeps to
  // the height, on the left as on Google's page).
  readonly property real maxHeight: 480
  readonly property real aspect: (block.modelData.width || 16) / (block.modelData.height || 9)
  width: visible ? Math.round(Math.min(parent.width, maxHeight * aspect)) : 0
  height: visible ? Math.round(width / aspect) : 0
  radius: 14
  color: answer.host.theme.fill("subtle")
  Picture {
    answer: made.answer
    anchors.fill: parent
    file: made.visible ? made.block.modelData.src || "" : ""
    // Decoded at the card's size by the image decoder's own (good) scaling,
    // sharper than scaling the full picture down on screen; the large view
    // shows it whole.
    sourceSize.width: Math.round(made.width)
  }
  HoverHandler { id: madeHover; cursorShape: Qt.PointingHandCursor }
  MouseArea {
    id: madeMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: if (made.block.modelData.src !== "pending") made.answer.expandedImage = made.block.modelData.src
  }
  // Copy and Download, in its corner.
  Row {
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: 10
    spacing: 6
    CopyImageButton {
      answer: made.answer
      file: made.visible && made.block.modelData.src !== "pending" ? made.block.modelData.src : ""
      onPicture: true
    }
    DownloadButton {
      answer: made.answer
      file: made.visible && made.block.modelData.src !== "pending" ? made.block.modelData.src : ""
      onPicture: true
    }
  }
}
