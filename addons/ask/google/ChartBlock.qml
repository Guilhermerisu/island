import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "../../../components"

// A finance chart in the answer (a stock's, a currency's: see overview.js
// readChart), as Google shows it, on a card: a currency's own lines on top
// ("1 X is equal to", its value large) and its converter, or a stock's
// title; when it's from, a legend (each line's marker: a square, a
// diamond…), the chart, and its periods in a band at the card's foot (the
// range shown beside them); a summary's rows under the card.
// Under the pointer each line's marker sits on it there, the lines on past
// it faded, the rows' figures as they were then. A period pressed is
// pressed on Google's page (see AnswerView's chartPeriod), the chart drawn
// anew from it.
Column {
  id: chart
  required property var answer
  required property var block
  readonly property var theme: answer.host.theme
  readonly property var info: block.kind === "chart" ? block.modelData : ({})
  visible: block.kind === "chart"
  width: parent.width
  spacing: 4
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
    return c && !/rgb\(0, 0, 0\)/.test(c) ? cssColor(c) : palette[i % palette.length]
  }
  // A colour as the page's style writes it ("rgb(97, 142, 255)"), as one
  // QML takes.
  function cssColor(c) {
    var m = String(c).match(/rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)(?:[,\s\/]+([\d.]+))?/)
    return m ? Qt.rgba(m[1] / 255, m[2] / 255, m[3] / 255, m[4] === undefined ? 1 : +m[4]) : c
  }
  // Each line's marker, as the legend's: a lone line's round.
  function shapeOf(i) {
    if ((info.lines || []).length < 2) return "circle"
    var l = (info.legend || [])[i]
    return l && l.shape ? l.shape : "square"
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
  component Head: Column {
    visible: chart.head.length > 0
    spacing: 2
    Repeater {
      model: chart.head
      delegate: Text {
        required property string modelData
        width: parent.width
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
  component Converter: Row {
    id: converter
    visible: !!chart.info.converter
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
    // Hovered: lighter, ringed, a text cursor (an amount to change); a
    // click anywhere on it, into its field.
    color: chart.theme.fill(field.activeFocus || sideHover.hovered ? "strong" : "raised")
    border.width: 1
    border.color: field.activeFocus ? chart.theme.fill("stronger") : sideHover.hovered ? chart.theme.fill("strong") : "transparent"
    Behavior on color { MotionColorAnimation { theme: chart.theme } }
    Behavior on border.color { MotionColorAnimation { theme: chart.theme } }
    HoverHandler { id: sideHover; cursorShape: Qt.IBeamCursor }
    TapHandler { onTapped: field.forceActiveFocus() }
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
      // Taken, its value picked whole, to type over (after the click has
      // placed the cursor).
      onActiveFocusChanged: if (activeFocus) Qt.callLater(selectAll)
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


  // A line's marker: a square, a diamond (a square on its corner) or a
  // round one, ringed in the card's colour.
  component Marker: Item {
    property string shape: "square"
    property color tint: "white"
    property real size: 10
    property real ring: 0
    width: size
    height: size
    Rectangle {
      anchors.centerIn: parent
      width: parent.shape === "diamond" ? parent.size * 0.86 : parent.size
      height: width
      radius: parent.shape === "circle" ? width / 2 : 2
      rotation: parent.shape === "diamond" ? 45 : 0
      antialiasing: true
      color: parent.tint
      border.width: parent.ring
      border.color: chart.theme.solid("raised")
    }
  }

  // The periods (the one on, marked), after the range shown.
  component Periods: RowLayout {
    spacing: 12
    Text {
      visible: !!chart.info.range
      Layout.maximumWidth: parent.width * 0.34
      text: chart.info.range || ""
      wrapMode: Text.Wrap
      color: chart.theme.secondary
      font.family: chart.theme.textFontFamily
      font.pixelSize: chart.theme.size.callout
    }
    Flow {
      Layout.fillWidth: true
      spacing: 2
      Repeater {
        model: chart.info.periods || []
        delegate: Rectangle {
          id: period
          required property var modelData
          width: periodLabel.implicitWidth + 20
          height: 30
          radius: 8
          color: modelData.on ? chart.theme.fill("strong") : periodMouse.containsMouse && chart.live ? chart.theme.fill("subtle") : "transparent"
          Behavior on color { MotionColorAnimation { theme: chart.theme } }
          opacity: chart.live || modelData.on ? 1 : 0.5
          scale: periodMouse.pressed && chart.live ? 0.94 : 1
          Behavior on scale { MotionAnimation { theme: chart.theme; pace: "press" } }
          Text {
            id: periodLabel
            anchors.centerIn: parent
            text: period.modelData.label
            color: period.modelData.on ? chart.theme.text : chart.theme.secondary
            font.family: chart.theme.textFontFamily
            font.pixelSize: chart.theme.size.callout
            font.weight: period.modelData.on ? Font.DemiBold : Font.Medium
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
  }

  Rectangle {
    id: card
    width: parent.width
    height: cardBody.implicitHeight
    radius: 16
    color: chart.theme.fill("raised")
    Column {
      id: cardBody
      width: parent.width
      topPadding: 16
      spacing: 12
      readonly property real inner: width - 36

      Head { x: 18; width: cardBody.inner }
      Converter { x: 18; width: cardBody.inner }
      // Its title (a stock's), and when it's from.
      Column {
        x: 18
        visible: chart.titled || !!chart.info.note
        width: cardBody.inner
        spacing: 2
        Text {
          visible: chart.titled
          width: parent.width
          text: chart.info.title || ""
          wrapMode: Text.Wrap
          color: chart.theme.text
          font.family: chart.theme.textFontFamily
          font.pixelSize: chart.theme.size.title3
          font.weight: Font.Medium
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

      // The legend: each line's marker and name.
      Flow {
        x: 18
        visible: (chart.info.legend || []).length > 1
        width: cardBody.inner
        spacing: 14
        Repeater {
          model: chart.info.legend || []
          delegate: Row {
            required property var modelData
            required property int index
            spacing: 6
            Marker { anchors.verticalCenter: parent.verticalCenter; shape: chart.shapeOf(index); tint: chart.colorOf(index) }
            Text {
              text: modelData.label
              color: chart.theme.text
              font.family: chart.theme.textFontFamily
              font.pixelSize: chart.theme.size.callout
            }
          }
        }
      }

      // The chart: its lines, the y axis's labels on the left, the x
      // axis's under it, a faint line up from each.
      Item {
        id: plot
        x: 18
        width: cardBody.inner
        height: 200
        opacity: chart.waiting ? 0.45 : 1
        Behavior on opacity { MotionAnimation { theme: chart.theme; pace: "standard"; curve: "fade" } }
        // The y axis's lane on the left (as Google's): as wide as its
        // widest number; the lines from there to the right edge (room kept
        // for the marker at their end).
        FontMetrics { id: axisFont; font.family: chart.theme.textFontFamily; font.pixelSize: chart.theme.size.callout }
        readonly property real labelsLeft: Math.max(36, (chart.info.y || []).reduce(function(w, l) { return Math.max(w, axisFont.advanceWidth(l.text)) }, 0) + 14)
        // The lines' own span across Google's chart (its drawing leaves
        // room beside them): stretched to the plot's width, the x labels
        // with them.
        readonly property var span: {
          var lo = Infinity, hi = -Infinity
          ;(chart.info.lines || []).forEach(function(l) { (l.points || []).forEach(function(p) { lo = Math.min(lo, p[0]); hi = Math.max(hi, p[0]) }) })
          return isFinite(lo) && hi > lo ? [lo, hi] : [0, 1]
        }
        function xAt(v) { return labelsLeft + (v - span[0]) / (span[1] - span[0]) * w }
        readonly property real labelsUnder: 22
        readonly property real w: width - labelsLeft - 8
        readonly property real h: height - labelsUnder
        // The y labels; a line across only at a change chart's 0% (as
        // Google's).
        Repeater {
          model: chart.info.y || []
          delegate: Item {
            required property var modelData
            Rectangle {
              visible: plot.percent && plot.number(modelData.text) === 0
              x: plot.labelsLeft
              y: Math.round(modelData.at * plot.h)
              width: plot.w
              height: 1
              color: chart.theme.fill("stronger")
            }
            Text {
              x: plot.labelsLeft - 12 - width
              y: Math.round(modelData.at * plot.h) - height / 2
              text: modelData.text
              color: chart.theme.secondary
              font.family: chart.theme.textFontFamily
              font.pixelSize: chart.theme.size.callout
            }
          }
        }
        Repeater {
          model: (chart.info.x || []).filter(function(l) { var x = plot.xAt(l.at); return x >= plot.labelsLeft - 1 && x <= plot.labelsLeft + plot.w + 1 })
          delegate: Item {
            required property var modelData
            Rectangle {
              x: Math.round(plot.xAt(modelData.at))
              width: 1
              height: plot.h
              color: chart.theme.fill("subtle")
            }
            Text {
              x: Math.max(0, Math.min(plot.width - width, plot.xAt(modelData.at) - width / 2))
              y: plot.h + 6
              text: modelData.text
              color: chart.theme.secondary
              font.family: chart.theme.textFontFamily
              font.pixelSize: chart.theme.size.callout
            }
          }
        }

        // Under the pointer: where along (0 to 1, as the points), else -1.
        HoverHandler { id: pointer }
        readonly property real along: pointer.hovered ? span[0] + (pointer.point.position.x - labelsLeft) / w * (span[1] - span[0]) : -1
        // A line's point nearest it (its last, the pointer off).
        function nearIn(points) {
          if (!points.length) return -1
          if (along < 0) return points.length - 1
          var best = 0, d = Infinity
          for (var i = 0; i < points.length; i++) { var dx = Math.abs(points[i][0] - along); if (dx < d) { d = dx; best = i } }
          return best
        }
        readonly property var line0: ((chart.info.lines || [])[0] || {}).points || []
        readonly property int near: along < 0 ? -1 : nearIn(line0)

        // The lines: lit up to their marker, faded past it (all lit, the
        // pointer off); a lone one with an area under it.
        Repeater {
          model: chart.info.lines || []
          delegate: Item {
            id: lineItem
            z: 2
            required property var modelData
            required property int index
            width: plot.width
            height: plot.h
            readonly property color tint: chart.colorOf(index)
            readonly property var pts: (modelData.points || []).map(function(p) { return Qt.point(plot.xAt(p[0]), p[1] * plot.h) })
            readonly property int k: plot.nearIn(modelData.points || [])
            Shape {
              anchors.fill: parent
              preferredRendererType: Shape.CurveRenderer
              // (The area: down from its ends to the chart's foot.)
              ShapePath {
                strokeWidth: -1
                fillGradient: LinearGradient {
                  x1: 0; y1: 0; x2: 0; y2: plot.h
                  GradientStop { position: 0; color: chart.theme.withAlpha(lineItem.tint, chart.info.area && (chart.info.lines || []).length === 1 ? 0.28 : 0) }
                  GradientStop { position: 1; color: chart.theme.withAlpha(lineItem.tint, 0) }
                }
                PathPolyline { path: lineItem.pts.length ? [Qt.point(lineItem.pts[0].x, plot.h)].concat(lineItem.pts, [Qt.point(lineItem.pts[lineItem.pts.length - 1].x, plot.h)]) : [] }
              }
              ShapePath {
                strokeColor: chart.theme.withAlpha(lineItem.tint, 0.3)
                strokeWidth: 2
                fillColor: "transparent"
                joinStyle: ShapePath.RoundJoin
                capStyle: ShapePath.RoundCap
                PathPolyline { path: lineItem.k >= 0 ? lineItem.pts.slice(lineItem.k) : [] }
              }
              ShapePath {
                strokeColor: lineItem.tint
                strokeWidth: 2
                fillColor: "transparent"
                joinStyle: ShapePath.RoundJoin
                capStyle: ShapePath.RoundCap
                PathPolyline { path: lineItem.k >= 0 ? lineItem.pts.slice(0, lineItem.k + 1) : [] }
              }
            }
            Marker {
              visible: lineItem.k >= 0
              readonly property point at: lineItem.k >= 0 ? lineItem.pts[lineItem.k] : Qt.point(0, 0)
              x: at.x - width / 2
              y: at.y - height / 2
              shape: chart.shapeOf(lineItem.index)
              tint: lineItem.tint
              size: 12
              ring: 1.5
            }
          }
        }
        ThinkingDots { anchors.centerIn: parent; visible: chart.waiting; running: visible }

        // A number as the chart writes it ("5,4", "182.000", "-6%").
        function number(t) {
          var s = String(t).replace(/−/g, "-").replace(/[^\d.,-]/g, "")
          var comma = s.lastIndexOf(","), dot = s.lastIndexOf(".")
          if (comma > dot) s = s.replace(/\./g, "").replace(",", ".")
          else if (dot > comma && comma >= 0) s = s.replace(/,/g, "")
          else if (dot >= 0 && /\.\d{3}$/.test(s)) s = s.replace(/\./g, "")
          return parseFloat(s)
        }
        readonly property var ys: (chart.info.y || []).map(function(l) { return { v: number(l.text), at: l.at } }).filter(function(l) { return isFinite(l.v) })
        readonly property bool percent: (chart.info.y || []).some(function(l) { return /%/.test(l.text) })
        readonly property bool commas: (chart.info.y || []).some(function(l) { return /\d,\d/.test(l.text) })
        // The value at a height on the chart, by the y axis's numbers.
        function valueAt(y) {
          if (ys.length < 2) return NaN
          var a = ys[0], b = ys[ys.length - 1]
          return a.v + (y - a.at) * (b.v - a.v) / (b.at - a.at)
        }
        // As the axis writes its numbers: its decimal mark, thousands grouped.
        readonly property bool dotsGroup: (chart.info.y || []).some(function(l) { return /\d\.\d{3}(\D|$)/.test(l.text) })
        function shown(v, comma) {
          var parts = v.toFixed(Math.abs(v) >= 1000 ? 0 : 2).split(".")
          var decimal = comma === undefined ? (commas || dotsGroup ? "," : ".") : comma ? "," : "."
          var group = decimal === "," ? "." : ","
          var whole = parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, group)
          return parts.length > 1 ? whole + decimal + parts[1] : whole
        }
        // The currency's symbol, where the chart has one (its converter's,
        // a summary's price).
        readonly property string symbol: chart.info.converter ? chart.info.converter.to.symbol
          : ((chart.info.rows || [])[0] || [])[1] ? String(chart.info.rows[0][1]).replace(/[\d.,\s].*$/, "") : ""
        // When, along the range ("31 de mai. de 2026 - 29 de nov. de 2026",
        // or a day's "10:10 - 18:05").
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
        // The dashed line down at the pointer's point, and over it when
        // (a lone line's value and change too).
        Item {
          z: 1
          visible: plot.near >= 0
          readonly property var pt: plot.near >= 0 ? plot.line0[plot.near] : [0, 0]
          readonly property real px: plot.xAt(pt[0])
          Repeater {
            model: Math.ceil(plot.h / 8)
            delegate: Rectangle { required property int index; x: parent.px - 0.5; y: index * 8; width: 1; height: 4; color: chart.theme.secondary }
          }
          Rectangle {
            id: tip
            readonly property bool lone: (chart.info.lines || []).length < 2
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
              text: [tip.lone && isFinite(tip.value) ? (plot.percent ? plot.shown(tip.value) + "%" : (plot.symbol ? plot.symbol + " " : "") + plot.shown(tip.value)) : "",
                     tip.lone ? tip.change : "", plot.whenAt(parent.parent.pt[0])].filter(function(x) { return x }).join(" · ")
              color: chart.theme.text
              font.family: chart.theme.textFontFamily
              font.pixelSize: chart.theme.size.callout
              font.weight: Font.Medium
            }
          }
        }
      }

      // The periods: a band at the card's foot.
      Rectangle {
        id: band
        visible: (chart.info.periods || []).length > 0
        width: cardBody.width
        height: bandPeriods.implicitHeight + 20
        bottomLeftRadius: card.radius
        bottomRightRadius: card.radius
        color: chart.theme.withAlpha(chart.theme.background, 0.35)
        Periods { id: bandPeriods; x: 14; width: parent.width - 28; anchors.verticalCenter: parent.verticalCenter }
      }
      Item { width: 1; height: band.visible ? 0 : 6 }
    }
  }

  // The summary's rows, under the card: each line's marker, name, price,
  // change and its share (under the pointer, as they were then: worked out
  // from the chart, by the day's start the row's own figures give).
  Column {
    visible: (chart.info.rows || []).length > 0
    width: parent.width
    topPadding: 4
    Repeater {
      model: chart.info.rows || []
      delegate: Item {
        id: row
        required property var modelData
        required property int index
        width: chart.width
        height: 46
        // Its figures, and the start they're from.
        readonly property string priceText: modelData[1] || ""
        readonly property string prefix: priceText.replace(/[-−]?[\d].*$/, "")
        readonly property bool comma: /\d,\d{1,2}(\D*)$/.test(priceText)
        readonly property real price: plot.number(priceText)
        readonly property real moved: plot.number(modelData[2] || "")
        readonly property real start: price - (isFinite(moved) ? moved : 0)
        // Its line's point under the pointer, as a price.
        readonly property var points: ((chart.info.lines || [])[index] || {}).points || []
        readonly property real then: {
          if (plot.along < 0 || !points.length || !isFinite(price) || !isFinite(start) || start === 0) return NaN
          var v = plot.valueAt(points[plot.nearIn(points)][1])
          return !isFinite(v) ? NaN : plot.percent ? start * (1 + v / 100) : v
        }
        readonly property bool past: isFinite(then)
        readonly property real change: past ? then - start : moved
        readonly property bool down: change < 0
        Rectangle { width: parent.width; height: 1; color: chart.theme.fill("subtle") }
        Marker {
          id: rowMark
          x: 4
          anchors.verticalCenter: parent.verticalCenter
          shape: chart.shapeOf(row.index)
          tint: chart.colorOf(row.index)
        }
        Text {
          anchors.left: rowMark.right
          anchors.leftMargin: 12
          anchors.right: numbers.left
          anchors.rightMargin: 16
          anchors.verticalCenter: parent.verticalCenter
          text: row.modelData[0] || ""
          elide: Text.ElideRight
          color: chart.theme.secondary
          font.family: chart.theme.textFontFamily
          font.pixelSize: chart.theme.size.body
        }
        Row {
          id: numbers
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: 16
          Text {
            anchors.verticalCenter: parent.verticalCenter
            text: row.past ? row.prefix + plot.shown(row.then, row.comma) : row.priceText
            color: chart.theme.text
            font.family: chart.theme.textFontFamily
            font.pixelSize: chart.theme.size.body
          }
          Text {
            visible: !!row.modelData[2]
            anchors.verticalCenter: parent.verticalCenter
            text: row.past ? (row.down ? "-" : "+") + row.prefix + plot.shown(Math.abs(row.change), row.comma) : row.modelData[2] || ""
            color: chart.theme.secondary
            font.family: chart.theme.textFontFamily
            font.pixelSize: chart.theme.size.body
          }
          // Its share, in a chip with its way (up, down).
          Rectangle {
            visible: !!row.modelData[3]
            anchors.verticalCenter: parent.verticalCenter
            width: shareText.implicitWidth + 12
            height: 24
            radius: 6
            color: chart.theme.fill("raised")
            Text {
              id: shareText
              anchors.centerIn: parent
              readonly property string share: row.past && row.start ? plot.shown(Math.abs(row.change / row.start * 100), row.comma) + "%"
                : String(row.modelData[3] || "").replace(/^[-−+↑↓\s]+/, "")
              text: (row.down ? "↓" : "↑") + share
              color: chart.theme.secondary
              font.family: chart.theme.textFontFamily
              font.pixelSize: chart.theme.size.callout
            }
          }
        }
      }
    }
  }
}