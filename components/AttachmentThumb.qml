import QtQuick
import Quickshell.Widgets

// A file attached to a question: a picture as a square thumbnail; any
// other file (a PDF, a document) as a card, its mark in a box and its name.
// A click opens it (in the user's own app for it); its × (top right, always
// there) takes it out. Ask's reply box's (the search's, smaller, keep their
// own: see SearchField).
Item {
  id: thumb
  required property var theme
  required property string path
  // A file's mark and its colour (its type's: see AnswerView's fileLook).
  property string markGlyph: "󰈮"
  property color markColor: theme.secondary
  signal removed()
  // Clicked: to be opened (see AnswerView's openFile).
  signal opened()
  readonly property bool card: !/\.(png|jpe?g|webp|gif|heic|heif)$/i.test(path)
  readonly property string name: path.split("/").pop()

  Rectangle {
    id: face
    anchors.fill: parent
    radius: thumb.theme.px(10)
    color: thumb.theme.fill(faceHover.hovered && thumb.card ? "strong" : "raised")
    Behavior on color { MotionColorAnimation { theme: thumb.theme } }
    border.width: 1
    border.color: faceHover.hovered ? thumb.theme.fill("stronger") : "transparent"
    scale: faceTap.pressed ? 0.96 : 1
    Behavior on scale { MotionAnimation { theme: thumb.theme; pace: "press" } }
    ClippingRectangle {
      visible: !thumb.card
      anchors.fill: parent
      radius: parent.radius
      color: "transparent"
      Image {
        anchors.fill: parent
        source: parent.visible ? "file://" + thumb.path : ""
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: Math.round(thumb.width * 2)
        sourceSize.height: Math.round(thumb.height * 2)
        asynchronous: true
      }
    }
    // A file: its mark in a box, then its name and, under it, its type.
    Rectangle {
      id: mark
      visible: thumb.card
      x: thumb.theme.px(8)
      anchors.verticalCenter: parent.verticalCenter
      width: thumb.height - 2 * thumb.theme.px(8)
      height: width
      radius: thumb.theme.px(8)
      color: thumb.theme.fill("strong")
      Text {
        anchors.centerIn: parent
        text: thumb.markGlyph
        color: thumb.markColor
        font.family: thumb.theme.fontFamily
        font.pixelSize: thumb.theme.px(17)
      }
    }
    Column {
      visible: thumb.card
      anchors.left: mark.right
      anchors.leftMargin: thumb.theme.px(8)
      anchors.right: parent.right
      anchors.rightMargin: thumb.theme.px(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: 1
      Text {
        // (Clear of the × over its corner.)
        width: parent.width - thumb.theme.px(14)
        text: thumb.name.replace(/\.[^.]+$/, "")
        elide: Text.ElideRight
        color: thumb.theme.text
        font.family: thumb.theme.textFontFamily
        font.pixelSize: thumb.theme.size.subheadline
        font.weight: Font.Medium
      }
      Text {
        width: parent.width
        text: (thumb.name.match(/\.([^.]+)$/) || ["", ""])[1].toUpperCase()
        elide: Text.ElideRight
        color: thumb.theme.secondary
        font.family: thumb.theme.textFontFamily
        font.pixelSize: thumb.theme.px(9)
      }
    }
    HoverHandler { id: faceHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: faceTap; onTapped: thumb.opened() }
  }
  Rectangle {
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.rightMargin: thumb.theme.px(2)
    anchors.topMargin: thumb.theme.px(2)
    width: thumb.theme.px(20)
    height: width
    radius: width / 2
    color: Qt.rgba(0, 0, 0, removeHover.hovered ? 0.85 : 0.6)
    Behavior on color { MotionColorAnimation { theme: thumb.theme } }
    scale: removeTap.pressed ? 0.88 : 1
    Behavior on scale { MotionAnimation { theme: thumb.theme; pace: "press" } }
    Text {
      anchors.centerIn: parent
      text: "󰅖"
      color: "white"
      font.family: thumb.theme.fontFamily
      font.pixelSize: thumb.theme.px(13)
    }
    HoverHandler { id: removeHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: removeTap; onTapped: thumb.removed() }
  }
}
