import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../../components"

// A table, as on Google's page: a header row, then rows split by thin
// lines; columns share the width by how much each holds. A cell's own
// picture (a forecast's weather) sits before its words; in the header (a
// team's crest) it stands for them.
Column {
  // The answer (see AnswerView) and the block it draws (an answer's block
  // delegate: its modelData and kind).
  required property var answer
  required property var block
  id: table
  visible: block.kind === "table"
  width: parent.width
  readonly property var rows: block.modelData.rows || []
  readonly property var icons: block.modelData.icons || []
  readonly property var weights: {
    var n = 0, w = []
    rows.forEach(function(r) { n = Math.max(n, r.length) })
    for (var c = 0; c < n; c++) {
      var longest = 4
      rows.forEach(function(r) { longest = Math.max(longest, Math.min(40, String(r[c] || "").length)) })
      // (At least the header's longest word: it never breaks in two.)
      if (block.modelData.header && rows.length)
        String(rows[0][c] || "").split(/\s+/).forEach(function(word) { longest = Math.max(longest, word.length + 2) })
      w.push(longest)
    }
    var sum = w.reduce(function(a, b) { return a + b }, 0) || 1
    return w.map(function(x) { return x / sum })
  }
  Repeater {
    model: table.rows
    delegate: Column {
      id: tableRow
      required property var modelData
      required property int index
      readonly property bool head: !!block.modelData.header && index === 0
      width: table.width
      Row {
        width: parent.width
        Repeater {
          model: tableRow.modelData
          delegate: Item {
            id: cell
            required property var modelData
            required property int index
            readonly property string icon: ((table.icons[tableRow.index] || [])[index]) || ""
            // (In the header: the picture alone.)
            readonly property bool alone: !!icon && tableRow.head
            width: table.width * (table.weights[index] || 0)
            height: alone ? 32 : cellText.height
            Picture {
              visible: !!cell.icon
              answer: table.answer
              file: cell.icon
              y: cell.alone ? 4 : 5
              width: cell.alone ? 24 : 22
              height: cell.alone ? 24 : 22
              fillMode: Image.PreserveAspectFit
              sourceSize.width: 44
              sourceSize.height: 44
            }
          Text {
            id: cellText
            visible: !cell.alone
            x: cell.icon ? 28 : 0
            width: parent.width - x
            text: String(cell.modelData)
            textFormat: Text.PlainText
            wrapMode: tableRow.head ? Text.WordWrap : Text.Wrap
            rightPadding: 10
            topPadding: 7
            bottomPadding: 7
            color: tableRow.head ? answer.host.theme.secondary : answer.host.theme.text
            font.family: answer.host.theme.textFontFamily
            font.pixelSize: answer.host.theme.size.body
            font.weight: tableRow.head || cell.index === 0 ? Font.DemiBold : Font.Normal
          }
          }
        }
      }
      Rectangle {
        width: parent.width
        height: 1
        color: answer.host.theme.fill(tableRow.head ? "stronger" : "subtle")
      }
    }
  }
}
