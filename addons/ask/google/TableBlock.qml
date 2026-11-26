import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../../components"

// A table, as on Google's page: a header row, then rows split by thin
// lines; columns share the width by how much each holds.
Column {
  // The answer (see AnswerView) and the block it draws (an answer's block
  // delegate: its modelData and kind).
  required property var answer
  required property var block
  id: table
  visible: block.kind === "table"
  width: parent.width
  readonly property var rows: block.modelData.rows || []
  readonly property var weights: {
    var n = 0, w = []
    rows.forEach(function(r) { n = Math.max(n, r.length) })
    for (var c = 0; c < n; c++) {
      var longest = 4
      rows.forEach(function(r) { longest = Math.max(longest, Math.min(40, String(r[c] || "").length)) })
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
      readonly property bool head: block.modelData.header && index === 0
      width: table.width
      Row {
        width: parent.width
        Repeater {
          model: tableRow.modelData
          delegate: Text {
            required property var modelData
            required property int index
            width: table.width * (table.weights[index] || 0)
            text: String(modelData)
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            rightPadding: 10
            topPadding: 7
            bottomPadding: 7
            color: tableRow.head ? answer.host.theme.secondary : answer.host.theme.text
            font.family: answer.host.theme.textFontFamily
            font.pixelSize: answer.host.theme.size.body
            font.weight: tableRow.head || index === 0 ? Font.DemiBold : Font.Normal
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
