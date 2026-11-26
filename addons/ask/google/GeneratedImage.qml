import QtQuick
import Quickshell.Widgets
import "../../../components"

// An image Google made for the request, at full size: rounded, a download
// button on it, and a click to see it larger (see AnswerView's expanded
// image, which has its own download).
ClippingRectangle {
  id: made
  // The answer (see AnswerView) and the block it draws.
  required property var answer
  required property var block
  readonly property bool lit: madeHover.hovered || madeMouse.containsMouse
  visible: block.kind === "generated" && !!block.modelData.src
  width: parent.width
  height: visible ? Math.round(width * (block.modelData.height || 9) / (block.modelData.width || 16)) : 0
  radius: 14
  color: answer.host.theme.fill("subtle")
  Image {
    anchors.fill: parent
    source: made.visible ? "file://" + made.block.modelData.src : ""
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    smooth: true
    mipmap: true
  }
  HoverHandler { id: madeHover; cursorShape: Qt.PointingHandCursor }
  MouseArea {
    id: madeMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: made.answer.expandedImage = made.block.modelData.src
  }
  DownloadButton {
    answer: made.answer
    file: made.visible ? made.block.modelData.src : ""
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: 10
  }
}
