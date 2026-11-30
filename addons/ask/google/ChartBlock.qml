import QtQuick
import QtQuick.Shapes
import "../../../components"

// A finance chart in the answer (a stock's, a currency's: see overview.js
// readChart), as Google shows it: its own lines on top (a currency's "1 X
// is equal to", its value large), a converter between two amounts, its
// title and when it's from, a legend, the chart (its lines, an area under
// a lone one, the axes' labels and the grid), its period buttons, and a
// summary's rows. A period pressed is pressed on Google's page (see
// AnswerView's chartPeriod), the chart drawn anew from it.
Column {
  id: chart
  required property var answer
  required property var block
  readonly property var theme: answer.host.theme
  readonly property var info: block.kind === "chart" ? block.modelData : ({})
  visible: block.kind === "chart"
  width: parent.width
  spacing: 12
  topPadding: 4
  bottomPadding: 4

  // A colour for each line: Google's, else the island's own, in turn.
  readonly property var palette: ["#1a73e8", "#e8710a", "#1e8e3e", "#d93025", "#9334e6"]
  // A lone line: green when the period ends up (its last point above its
  // first: the y grows downward), red when down, as Google's.
  readonly property string trend: {
    var lines = info.lines || []
    if (lines.length !== 1) return ""
    var p = lines[0].points || []
    return p.length > 1 ? (p[p.length - 1][1] <= p[0][1] ? "#1e8e3e" : "#d93025") : ""
  }
  function colorOf(i) {
    if (trend) return trend
    var c = (info.lines || [])[i] && info.lines[i].color
    if (!c || /rgb\(0, 0, 0\)/.test(c)) c = (info.legend || [])[i] && info.legend[i].color
    return c && !/rgb\(0, 0, 0\)/.test(c) ? c : palette[i % palette.length]
  }
  // This chart's place: its answer, and its own among the answer's charts.
  readonly property int turn: block.kind === "chart" ? block.modelData.turn || 0 : 0
  readonly property int index: block.kind === "chart" ? block.modelData.chartIndex || 0 : 0
  // A period pressed and not drawn yet.
  readonly property bool waiting: answer.chartWaiting === turn + ":" + index
  // Pressable while Google's page is there (the conversation's open).
  readonly property bool live: answer.chartsLive

  // Its lines on top, in Google's order: a currency's "1 US dollar is
  // equal to" (its title, when Google makes it one), small, and its value
  // (a line that's a figure), large.
  readonly property var head: (chart.info.lead || []).length ? [chart.info.title].concat(chart.info.lead).filter(function(x) { return x }) : []
  readonly property bool titled: !!chart.info.title && head.length === 0
  function isValue(t) { var digits = (String(t).match(/\d/g) || []).length; return digits >= 2 && digits >= String(t).replace(/[\s.,]/g, "").length * 0.45 }
  Column {
    visible: chart.head.length > 0
    width: parent.width
    spacing: 2
    Repeater {
      model: chart.head
      delegate: Text {
        required property string modelData
        width: chart.width
        text: modelData
        wrapMode: Text.Wrap
        readonly property bool value: chart.isValue(modelData)
        color: value ? chart.theme.text : chart.theme.secondary
        font.family: chart.theme.textFontFamily
        font.pixelSize: value ? chart.theme.size.largeTitle : chart.theme.size.body
        font.weight: value ? Font.Medium : Font.Normal
      }
    }
  }

  // A currency's converter: an amount in either, the other worked out at
  // the rate the chart's from (Google's own figures: one to the other).
  Row {
    id: converter
    visible: !!chart.info.converter
    width: parent.width
    spacing: 10
    readonly property real rate: {
      var c = chart.info.converter
      if (!c) return 1
      var a = parseFloat(c.from.value), b = parseFloat(c.to.value)
      return a > 0 && b > 0 ? b / a : 1
    }
    function shown(n) {
      if (!isFinite(n)) return ""
      return (Math.round(n * 100) / 100).toString()
    }
    Side { id: fromSide; width: (converter.width - converter.spacing) / 2; side: chart.info.converter ? chart.info.converter.from : null
      onEdited: function(n) { toSide.set(converter.shown(n * converter.rate)) } }
    Side { id: toSide; width: (converter.width - converter.spacing) / 2; side: chart.info.converter ? chart.info.converter.to : null
      onEdited: function(n) { fromSide.set(converter.shown(n / converter.rate)) } }
  }
  component Side: Rectangle {
    id: sideBox
    property var side: null
    signal edited(real n)
    function set(t) { field.text = t }
    height: 52
    radius: 12
    color: chart.theme.fill(field.activeFocus ? "strong" : "raised")
    border.width: 1
    border.color: field.activeFocus ? chart.theme.fill("stronger") : "transparent"
    Behavior on color { MotionColorAnimation { theme: chart.theme } }
    Text {
      id: symbol
      x: 14
      anchors.verticalCenter: parent.verticalCenter
      text: sideBox.side ? sideBox.side.symbol : ""
      color: chart.theme.secondary
      font.family: chart.theme.textFontFamily
      font.pixelSize: chart.theme.size.title3
    }
    TextInput {
      id: field
      anchors.left: symbol.right
      anchors.leftMargin: 8
      anchors.right: nameText.left
      anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      clip: true
      text: sideBox.side ? String(sideBox.side.value) : ""
      color: chart.theme.text
      font.family: chart.theme.textFontFamily
      font.pixelSize: chart.theme.size.title3
      selectByMouse: true
      validator: RegularExpressionValidator { regularExpression: /[0-9]*[.,]?[0-9]*/ }
      onTextEdited: { var n = parseFloat(text.replace(",", ".")); sideBox.edited(isFinite(n) ? n : 0) }
    }
    Text {
      id: nameText
      anchors.right: parent.right
      anchors.rightMargin: 14
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, sideBox.width * 0.45)
      text: sideBox.side ? sideBox.side.name : ""
      elide: Text.ElideRight
      color: chart.theme.secondary
      font.family: chart.theme.textFontFamily
      font.pixelSize: chart.theme.size.callout
    }
  }

  // Its title, and when it's from.
  Column {
    visible: chart.titled || !!chart.info.note
    width: parent.width
    spacing: 2
    Text {
      visible: chart.titled
      width: parent.width
      text: chart.info.title || ""
      wrapMode: Text.Wrap
      color: chart.theme.text
      font.family: chart.theme.textFontFamily
      font.pixelSize: chart.theme.size.body
      font.weight: Font.DemiBold
    }
    Text {
      visible: !!chart.info.note
      width: parent.width
      text: chart.info.note || ""
      wrapMode: Text.Wrap
      color: chart.theme.secondary
      font.family: chart.theme.textFontFamily
      font.pixelSize: chart.theme.size.callout
    }
  }

  // The legend: each line's name with its colour.
  Flow {
    visible: (chart.info.legend || []).length > 1
    width: parent.width
    spacing: 14
    Repeater {
      model: chart.info.legend || []
      delegate: Row {
        required property var modelData
        required property int index
        spacing: 6
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 10; height: 10; radius: 3; color: chart.colorOf(index) }
        Text {
          text: modelData.label
          color: chart.theme.text
          font.family: chart.theme.textFontFamily
          font.pixelSize: chart.theme.size.callout
          font.weight: Font.Medium
        }
      }
    }
  }

  // The chart: its lines over the grid, the y axis's labels on the left,
  // the x axis's under it.
  Item {
    id: plot
    width: parent.width
    height: 190
    opacity: chart.waiting ? 0.45 : 1
    Behavior on opacity { MotionAnimation { theme: chart.theme; pace: "standard"; curve: "fade" } }
    // The y axis's lane on the left (as Google's): as wide as its widest
    // number; the lines from there to the right edge (room kept for the
    // marker at their end).
    FontMetrics { id: axisFont; font.family: chart.theme.textFontFamily; font.pixelSize: chart.theme.size.callout }
    readonly property real labelsLeft: Math.max(36, (chart.info.y || []).reduce(function(w, l) { return Math.max(w, axisFont.advanceWidth(l.text)) }, 0) + 14)
    // The lines' own span across Google's chart (its drawing leaves room
    // beside them): stretched to the plot's width, the x labels with them.
    readonly property var span: {
      var lo = Infinity, hi = -Infinity
      ;(chart.info.lines || []).forEach(function(l) { (l.points || []).forEach(function(p) { lo = Math.min(lo, p[0]); hi = Math.max(hi, p[0]) }) })
      return isFinite(lo) && hi > lo ? [lo, hi] : [0, 1]
    }
    function xAt(v) { return labelsLeft + (v - span[0]) / (span[1] - span[0]) * w }
    readonly property real labelsUnder: 20
    readonly property real w: width - labelsLeft - 8
    readonly property real h: height - labelsUnder
    // The grid: a faint line at each y label.
    Repeater {
      model: chart.info.y || []
      delegate: Item {
        required property var modelData
        Rectangle { x: plot.labelsLeft; y: Math.round(modelData.at * plot.h); width: plot.w; height: 1; color: chart.theme.fill("subtle") }
        Text {
          x: plot.labelsLeft - 10 - width
          y: Math.round(modelData.at * plot.h) - height / 2
          text: modelData.text
          color: chart.theme.secondary
          font.family: chart.theme.textFontFamily
          font.pixelSize: chart.theme.size.callout
        }
      }
    }
    // The lines, each with an area under it when there's one alone.
    Repeater {
      model: chart.info.lines || []
      delegate: Shape {
        id: lineShape
        // (Over the pointer's dashed line: its marker on top.)
        z: 2
        required property var modelData
        required property int index
        width: plot.width
        height: plot.h
        preferredRendererType: Shape.CurveRenderer
        readonly property string tint: chart.colorOf(index)
        readonly property var pts: (modelData.points || []).map(function(p) { return Qt.point(plot.xAt(p[0]), p[1] * plot.h) })
        // (The area: down from its ends to the chart's foot, one shape.)
        readonly property var area: pts.length ? [Qt.point(pts[0].x, plot.h)].concat(pts, [Qt.point(pts[pts.length - 1].x, plot.h)]) : []
        ShapePath {
          strokeWidth: -1
          fillGradient: LinearGradient {
            x1: 0; y1: 0; x2: 0; y2: plot.h
            GradientStop { position: 0; color: chart.theme.withAlpha(Qt.color(lineShape.tint), chart.info.area && (chart.info.lines || []).length === 1 ? 0.28 : 0) }
            GradientStop { position: 1; color: chart.theme.withAlpha(Qt.color(lineShape.tint), 0) }
          }
          PathPolyline { path: lineShape.area }
        }
        // Its marker: on its last point (where it is now); the first line's
        // follows the pointer over the chart, back at the end once it's off.
        Rectangle {
          readonly property bool follows: lineShape.index === 0 && plot.near >= 0
          readonly property point at: follows ? Qt.point(plot.xAt(plot.line0[plot.near][0]), plot.line0[plot.near][1] * plot.h)
            : lineShape.pts.length ? lineShape.pts[lineShape.pts.length - 1] : Qt.point(0, 0)
          visible: lineShape.pts.length > 0
          x: at.x - width / 2
          y: at.y - height / 2
          width: follows ? 12 : 10
          height: width
          radius: width / 2
          color: lineShape.tint
          border.width: follows ? 2 : 0
          border.color: chart.theme.background
        }
        ShapePath {
          strokeColor: lineShape.tint
          strokeWidth: 2
          fillColor: "transparent"
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.RoundCap
          PathPolyline { path: lineShape.pts }
        }
      }
    }
    // A faint line up from each x label, and its label (those past the
    // lines' span left out).
    Repeater {
      model: (chart.info.x || []).filter(function(l) { var x = plot.xAt(l.at); return x >= plot.labelsLeft - 1 && x <= plot.labelsLeft + plot.w + 1 })
      delegate: Rectangle {
        required property var modelData
        x: Math.round(plot.xAt(modelData.at))
        width: 1
        height: plot.h
        color: chart.theme.fill("subtle")
      }
    }
    Repeater {
      model: (chart.info.x || []).filter(function(l) { var x = plot.xAt(l.at); return x >= plot.labelsLeft - 1 && x <= plot.labelsLeft + plot.w + 1 })
      delegate: Text {
        required property var modelData
        x: Math.max(plot.labelsLeft, Math.min(plot.width - width, plot.xAt(modelData.at) - width / 2))
        y: plot.h + 4
        text: modelData.text
        color: chart.theme.secondary
        font.family: chart.theme.textFontFamily
        font.pixelSize: chart.theme.size.callout
      }
    }
    ThinkingDots { anchors.centerIn: parent; visible: chart.waiting; running: visible }

    // Under the pointer: a dashed line down the chart at that point, a dot
    // on the (first) line, and over it its value, its change since the
    // period's start, and when. Read off the chart itself (Google gives the
    // island its drawing, not its figures): the value by the y axis's
    // numbers, the time by the range across.
    HoverHandler { id: pointer }
    readonly property var line0: ((chart.info.lines || [])[0] || {}).points || []
    readonly property int near: {
      if (!pointer.hovered || !line0.length) return -1
      var px = pointer.point.position.x, best = -1, d = Infinity
      for (var i = 0; i < line0.length; i++) { var dx = Math.abs(xAt(line0[i][0]) - px); if (dx < d) { d = dx; best = i } }
      return best
    }
    // A number as the chart writes it ("5,4", "182.000", "6%").
    function number(t) {
      var s = String(t).replace(/[^\d.,-]/g, "")
      var comma = s.lastIndexOf(","), dot = s.lastIndexOf(".")
      if (comma > dot) s = s.replace(/\./g, "").replace(",", ".")
      else if (dot > comma && comma >= 0) s = s.replace(/,/g, "")
      else if (dot >= 0 && /\.\d{3}$/.test(s)) s = s.replace(/\./g, "")
      return parseFloat(s)
    }
    readonly property var ys: (chart.info.y || []).map(function(l) { return { v: number(l.text), at: l.at } }).filter(function(l) { return isFinite(l.v) })
    readonly property bool percent: (chart.info.y || []).some(function(l) { return /%/.test(l.text) })
    readonly property bool commas: (chart.info.y || []).some(function(l) { return /\d,\d/.test(l.text) })
    function valueAt(y) {
      if (ys.length < 2) return NaN
      var a = ys[0], b = ys[ys.length - 1]
      return a.v + (y - a.at) * (b.v - a.v) / (b.at - a.at)
    }
    // As the axis writes its numbers: its decimal mark, thousands grouped.
    readonly property bool dotsGroup: (chart.info.y || []).some(function(l) { return /\d\.\d{3}(\D|$)/.test(l.text) })
    function shown(v) {
      var parts = v.toFixed(Math.abs(v) >= 1000 ? 0 : 2).split(".")
      var decimal = commas || dotsGroup ? "," : ".", group = decimal === "," ? "." : ","
      var whole = parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, group)
      return parts.length > 1 ? whole + decimal + parts[1] : whole
    }
    // The currency's symbol, where the chart has one (its converter's, a
    // summary's price).
    readonly property string symbol: chart.info.converter ? chart.info.converter.to.symbol
      : ((chart.info.rows || [])[0] || [])[1] ? String(chart.info.rows[0][1]).replace(/[\d.,\s].*$/, "") : ""
    // When, along the range ("31 de mai. de 2026 - 29 de nov. de 2026", or
    // a day's "10:10 - 18:05").
    readonly property var range: {
      var r = String(chart.info.range || "").split(/\s[-–]\s/)
      if (r.length !== 2) return null
      var t = /(\d{1,2}):(\d{2})\s*$/
      var a = r[0].match(t), b = r[1].match(t)
      if (a && b && !/\d{4}/.test(r[1])) return { clock: true, from: +a[1] * 60 + +a[2], to: +b[1] * 60 + +b[2] }
      var months = ["jan", "fev|feb", "mar", "abr|apr", "mai|may", "jun", "jul", "ago|aug", "set|sep", "out|oct", "nov", "dez|dec"]
      var day = function(s) {
        var m = s.match(/(\d{1,2})\D+?([a-zç]{3})\S*\D+?(\d{4})/i)
        if (!m) return null
        var k = months.findIndex(function(x) { return new RegExp("^(" + x + ")", "i").test(m[2]) })
        return k < 0 ? null : new Date(+m[3], k, +m[1]).getTime()
      }
      var da = day(r[0]), db = day(r[1])
      return da && db ? { clock: false, from: da, to: db } : null
    }
    function whenAt(x) {
      if (!range) return ""
      var f = (x - span[0]) / (span[1] - span[0])
      var v = range.from + (range.to - range.from) * f
      if (range.clock) { var m = Math.round(v); return Math.floor(m / 60) + ":" + String(m % 60).padStart(2, "0") }
      return new Date(v).toLocaleDateString(Qt.locale(), "d MMM yyyy")
    }
    Item {
      z: 1
      visible: plot.near >= 0
      readonly property var pt: plot.near >= 0 ? plot.line0[plot.near] : [0, 0]
      readonly property real px: plot.xAt(pt[0])
      readonly property real py: pt[1] * plot.h
      // The dashed line.
      Repeater {
        model: Math.ceil(plot.h / 8)
        // (Its middle on the point, as the marker's.)
        delegate: Rectangle { required property int index; x: parent.px - 0.5; y: index * 8; width: 1; height: 4; color: chart.theme.secondary }
      }
      Rectangle {
        id: tip
        readonly property real value: plot.valueAt(parent.pt[1])
        readonly property real start: plot.valueAt(plot.line0.length ? plot.line0[0][1] : 0)
        readonly property string change: plot.percent || !isFinite(value) || !isFinite(start) || start === 0 ? ""
          : (value >= start ? "+" : "−") + plot.shown(Math.abs((value - start) / start * 100)) + "%"
        visible: tipText.text !== ""
        x: Math.max(0, Math.min(plot.width - width, parent.px - width / 2))
        y: -height - 6
        width: tipText.implicitWidth + 16
        height: 26
        radius: 6
        color: chart.theme.solid("raised")
        border.width: 1
        border.color: chart.theme.fill("strong")
        Text {
          id: tipText
          anchors.centerIn: parent
          text: [isFinite(tip.value) ? (plot.percent ? plot.shown(tip.value) + "%" : (plot.symbol ? plot.symbol + " " : "") + plot.shown(tip.value)) : "",
                 tip.change, plot.whenAt(parent.parent.pt[0])].filter(function(x) { return x }).join(" · ")
          color: chart.theme.text
          font.family: chart.theme.textFontFamily
          font.pixelSize: chart.theme.size.callout
          font.weight: Font.Medium
        }
      }
    }
  }

  // The period buttons (the one on, filled), and the range shown.
  Flow {
    visible: (chart.info.periods || []).length > 0
    width: parent.width
    spacing: 6
    Repeater {
      model: chart.info.periods || []
      delegate: Rectangle {
        id: period
        required property var modelData
        width: periodLabel.implicitWidth + 26
        height: 34
        radius: 17
        color: modelData.on ? chart.theme.text : periodMouse.containsMouse && chart.live ? chart.theme.fill("strong") : chart.theme.fill("raised")
        Behavior on color { MotionColorAnimation { theme: chart.theme } }
        opacity: chart.live ? 1 : 0.5
        scale: periodMouse.pressed && chart.live ? 0.94 : 1
        Behavior on scale { MotionAnimation { theme: chart.theme; pace: "press" } }
        Text {
          id: periodLabel
          anchors.centerIn: parent
          text: period.modelData.label
          color: period.modelData.on ? chart.theme.background : chart.theme.text
          font.family: chart.theme.textFontFamily
          font.pixelSize: chart.theme.size.callout
          font.weight: Font.Medium
        }
        MouseArea {
          id: periodMouse
          anchors.fill: parent
          hoverEnabled: true
          enabled: chart.live && !chart.waiting && !period.modelData.on
          cursorShape: Qt.PointingHandCursor
          onClicked: chart.answer.chartPeriod(chart.turn, chart.index, period.modelData.key)
        }
      }
    }
  }
  Text {
    visible: !!chart.info.range
    width: parent.width
    text: chart.info.range || ""
    color: chart.theme.secondary
    font.family: chart.theme.textFontFamily
    font.pixelSize: chart.theme.size.callout
  }

  // The summary's rows: each line's name (its colour), price, change.
  Column {
    visible: (chart.info.rows || []).length > 0
    width: parent.width
    spacing: 0
    Repeater {
      model: chart.info.rows || []
      delegate: Item {
        required property var modelData
        required property int index
        width: chart.width
        height: 40
        Rectangle { width: parent.width; height: 1; color: chart.theme.fill("subtle") }
        Rectangle {
          id: dot
          x: 2
          anchors.verticalCenter: parent.verticalCenter
          width: 10; height: 10; radius: 3
          color: chart.colorOf(index)
        }
        Text {
          anchors.left: dot.right
          anchors.leftMargin: 10
          anchors.right: numbers.left
          anchors.rightMargin: 12
          anchors.verticalCenter: parent.verticalCenter
          text: modelData[0] || ""
          elide: Text.ElideRight
          color: chart.theme.text
          font.family: chart.theme.textFontFamily
          font.pixelSize: chart.theme.size.callout
        }
        Row {
          id: numbers
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: 14
          Repeater {
            model: (modelData || []).slice(1)
            delegate: Text {
              required property string modelData
              required property int index
              // (A change: green up, red down.)
              readonly property bool change: index > 0
              text: modelData
              color: !change ? chart.theme.text : /^[-−]/.test(modelData) ? "#d93025" : /^[+]/.test(modelData) && !/^\+?R?\$?\s?0[,.]00|^0[,.]00/.test(modelData.replace("+", "")) ? "#1e8e3e" : chart.theme.secondary
              font.family: chart.theme.textFontFamily
              font.pixelSize: chart.theme.size.callout
              font.weight: change ? Font.Normal : Font.Medium
            }
          }
        }
      }
    }
  }
}
