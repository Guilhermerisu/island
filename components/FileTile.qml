import QtQuick

// A file attached to a question that isn't a picture (a PDF, a document):
// a tile with its type's mark and its name, where a picture's would be.
Rectangle {
  id: tile
  property var theme: null
  property string path: ""
  property string glyph: "󰈮"
  property color glyphColor: "gray"
  color: theme ? theme.fill("strong") : "transparent"
  Column {
    anchors.centerIn: parent
    width: parent.width - 8
    spacing: 2
    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      text: tile.glyph
      color: tile.glyphColor
      font.family: tile.theme ? tile.theme.fontFamily : ""
      font.pixelSize: tile.theme ? tile.theme.px(20) : 20
    }
    Text {
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      text: tile.path.split("/").pop()
      elide: Text.ElideMiddle
      color: tile.theme ? tile.theme.secondary : "gray"
      font.family: tile.theme ? tile.theme.textFontFamily : ""
      font.pixelSize: tile.theme ? tile.theme.px(9) : 9
    }
  }
}
