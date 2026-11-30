import QtQuick
import "../../../components"

// A function's graph in the answer: Google draws it in a sandboxed frame
// the island can't read, so the island draws it itself from the formula
// the answer states (see overview.js's graph blocks: "x² − 3x"): a grid,
// the axes with their numbers, the curve. Under the pointer, a dashed line
// down to the curve, a dot on it, and x and y there (a wave's x in π, as
// Google's). Dragged, it moves; Ctrl and the wheel (or − and +) zoom about
// the pointer (the middle); ⟲ puts it back.
Rectangle {
  id: graph
  required property var answer
  required property var block
  readonly property var theme: answer.host.theme
  readonly property string formula: block.kind === "graph" ? block.modelData.formula || "" : ""
  // The formula as a function of x (null: one it can't read).
  readonly property var fn: {
    var source = graph.toScript(formula)
    if (!source) return null
    try {
      var f = new Function("x", "return " + source)
      f(1.234)
      return f
    } catch (e) { return null }
  }
  // Its formula not in the answer's words yet (still coming): its place
  // held, pulsing, as a picture still to come is (see Picture).
  readonly property bool waiting: !fn && answer.busy && (block.modelData.turn || 0) === answer.turnIndex
  visible: block.kind === "graph" && (!!fn || waiting)
  width: parent.width
  height: visible ? 360 : 0
  Rectangle {
    id: placeholder
    anchors.fill: parent
    radius: parent.radius
    visible: opacity > 0.01
    opacity: graph.fn ? 0 : 1
    Behavior on opacity { MotionAnimation { theme: graph.theme; pace: "standard"; curve: "fade" } }
    color: graph.theme.fill("raised")
    SequentialAnimation on color {
      running: placeholder.visible && graph.answer.active
      loops: Animation.Infinite
      ColorAnimation { to: graph.theme.fill("strong"); duration: 900; easing.type: Easing.InOutSine }
      ColorAnimation { to: graph.theme.fill("raised"); duration: 900; easing.type: Easing.InOutSine }
    }
  }
  radius: 16
  color: theme.fill("raised")

  // The formula as script: its signs and powers as JavaScript's, the
  // multiplications it leaves out written in, its functions Math's (sen
  // and tg too, ln the natural log, log the common one).
  function toScript(t) {
    if (!t) return ""
    var sup = { "⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9", "⁻": "-" }
    var s = String(t).toLowerCase()
      .replace(/[−–]/g, "-").replace(/[·×]/g, "*").replace(/(\d),(\d)/g, "$1.$2").replace(/\s+/g, "")
      .replace(/[⁰¹²³⁴⁵⁶⁷⁸⁹⁻]+/g, function(m) { return "^(" + m.split("").map(function(c) { return sup[c] }).join("") + ")" })
      .replace(/√(\d+(?:\.\d+)?|x)/g, "sqrt($1)").replace(/√/g, "sqrt").replace(/π/g, "pi")
      .replace(/\|([^|]+)\|/g, "abs($1)")
      .replace(/\bsen\b/g, "sin").replace(/\btg\b/g, "tan")
    if (/[^0-9x.+\-*/^()a-z]/.test(s)) return ""
    // Names: only Math's, as the island knows them.
    var names = { sin: "Math.sin", cos: "Math.cos", tan: "Math.tan", sqrt: "Math.sqrt", abs: "Math.abs",
                  ln: "Math.log", log: "Math.log10", exp: "Math.exp", pi: "Math.PI", e: "Math.E" }
    var out = "", prev = ""
    var token = /\d+(?:\.\d+)?|x|sin|cos|tan|sqrt|abs|ln|log|exp|pi|e|[+\-*/^()]/g
    var seen = s.replace(token, "")
    if (seen) return ""
    var parts = s.match(token) || []
    for (var i = 0; i < parts.length; i++) {
      var p = parts[i]
      var value = /^[\d.]/.test(p) || p === "x" || p === "pi" || p === "e"
      var opens = value || p === "(" || names[p] !== undefined
      // (Side by side, a value then a value, a bracket or a function: times.)
      if (opens && (/^[\d.]/.test(prev) || prev === "x" || prev === ")" || prev === "pi" || prev === "e")) out += "*"
      // (A minus that's a sign, not a subtraction: times −1, which a power
      // can follow; JavaScript won't take "-x ** 2".)
      if (p === "-" && (prev === "" || /^[(+\-*/^]$/.test(prev))) out += "(-1)*"
      else out += p === "^" ? "**" : p === "x" ? "x" : names[p] !== undefined ? names[p] : p
      prev = p
    }
    return out
  }

  // The view: x from x0 to x1; y from y0 to y1, fitted to the curve.
  property real x0: -10
  property real x1: 10
  property real y0: -10
  property real y1: 10
  // Fitted to what's interesting in it: where it crosses zero, turns or
  // bends (looked for between −20 and 20), with room around; the y range
  // what it takes there, the axis in view when it's near.
  function fit() {
    if (!fn) return
    var lo = -20, hi = 20, n = 2000, xs = [], ys = []
    for (var i = 0; i <= n; i++) { xs.push(lo + (hi - lo) * i / n); ys.push(fn(xs[i])) }
    var marks = []
    for (i = 1; i < n; i++) {
      var a = ys[i - 1], b = ys[i], c = ys[i + 1]
      if (!isFinite(a) || !isFinite(b) || !isFinite(c)) continue
      if ((a <= 0 && b > 0) || (a >= 0 && b < 0)) marks.push(xs[i])
      if ((b - a) * (c - b) < 0) marks.push(xs[i])
    }
    var left, right
    // (None: around the origin. Many, across the whole span: a wave, two
    // turns of it either side.)
    if (!marks.length) { left = -3; right = 3 }
    else if (marks.length > 12) { left = -2 * Math.PI; right = 2 * Math.PI }
    else {
      left = Math.min.apply(null, marks); right = Math.max.apply(null, marks)
      var mid = (left + right) / 2, half = Math.max(2.5, (right - left) / 2 * 1.5)
      left = mid - half; right = mid + half
    }
    x0 = left; x1 = right
    // The y range: what it takes there, its far ends left out (near an
    // asymptote, a long way off), the axis in view when it's near.
    var vals = []
    for (i = 0; i <= 400; i++) { var y = fn(left + (right - left) * i / 400); if (isFinite(y)) vals.push(y) }
    if (!vals.length) { y0 = -5; y1 = 5; return }
    vals.sort(function(p, q) { return p - q })
    var q1 = vals[Math.floor(vals.length * 0.25)], q3 = vals[Math.floor(vals.length * 0.75)], spread = q3 - q1
    var bottom = Math.max(vals[0], q1 - 2 * spread), top = Math.min(vals[vals.length - 1], q3 + 2 * spread)
    var span = top - bottom
    if (bottom > 0 && bottom < span * 0.5) bottom = 0
    if (top < 0 && -top < span * 0.5) top = 0
    if (top - bottom < 1e-6) { bottom -= 1; top += 1 }
    var pad = (top - bottom) * 0.15
    y0 = bottom - pad; y1 = top + pad
  }
  onFnChanged: { fit(); plot.requestPaint() }
  Component.onCompleted: fit()

  // Zoom by `k` about a point of the plot (px, py, in its pixels).
  function zoomAt(k, px, py) {
    var cx = x0 + (x1 - x0) * px / plot.width, cy = y1 - (y1 - y0) * py / plot.height
    x0 = cx - (cx - x0) * k; x1 = cx + (x1 - cx) * k
    y0 = cy - (cy - y0) * k; y1 = cy + (y1 - cy) * k
    plot.requestPaint()
  }

  // The formula over it, and its buttons.
  Text {
    x: 16
    opacity: graph.fn ? 1 : 0
    Behavior on opacity { MotionAnimation { theme: graph.theme; pace: "standard"; curve: "fade" } }
    y: 14
    text: "y = " + graph.formula
    color: graph.theme.text
    font.family: graph.theme.textFontFamily
    font.pixelSize: graph.theme.size.body
    font.weight: Font.DemiBold
  }
  Row {
    anchors.right: parent.right
    opacity: graph.fn ? 1 : 0
    Behavior on opacity { MotionAnimation { theme: graph.theme; pace: "standard"; curve: "fade" } }
    anchors.rightMargin: 10
    y: 8
    spacing: 2
    IconButton { answer: graph.answer; glyph: "󰍴"; label: "Zoom out"; onClicked: graph.zoomAt(1.4, plot.width / 2, plot.height / 2) }
    IconButton { answer: graph.answer; glyph: "󰐕"; label: "Zoom in"; onClicked: graph.zoomAt(1 / 1.4, plot.width / 2, plot.height / 2) }
    IconButton { answer: graph.answer; glyph: "󰑓"; label: "Reset"; onClicked: { graph.fit(); plot.requestPaint() } }
  }

  Canvas {
    id: plot
    opacity: graph.fn ? 1 : 0
    Behavior on opacity { MotionAnimation { theme: graph.theme; pace: "standard"; curve: "fade" } }
    x: 12
    y: 46
    width: parent.width - 24
    height: parent.height - 58
    // A tidy step for the grid: 1, 2 or 5 times a power of ten, about
    // `count` of them across `span`.
    function step(span, count) {
      var raw = span / count, p = Math.pow(10, Math.floor(Math.log10(raw))), n = raw / p
      return (n < 1.5 ? 1 : n < 3.5 ? 2 : n < 7.5 ? 5 : 10) * p
    }
    function label(v, s) {
      var d = Math.max(0, -Math.floor(Math.log10(s)))
      return Number(v.toFixed(d)).toLocaleString(Qt.locale(), "f", d).replace("-", "−")
    }
    onPaint: {
      var c = getContext("2d")
      c.reset()
      if (!graph.fn) return
      var w = width, h = height
      var X = function(x) { return (x - graph.x0) / (graph.x1 - graph.x0) * w }
      var Y = function(y) { return (graph.y1 - y) / (graph.y1 - graph.y0) * h }
      var sx = step(graph.x1 - graph.x0, 8), sy = step(graph.y1 - graph.y0, 6)
      c.lineWidth = 1
      c.font = Math.round(graph.theme.size.footnote) + "px " + graph.theme.textFontFamily
      // The grid and the numbers along the axes (kept in view at the edge
      // when an axis is out of it).
      var ax = Math.min(w - 4, Math.max(4, X(0))), ay = Math.min(h - 4, Math.max(4, Y(0)))
      c.strokeStyle = graph.theme.fill("subtle")
      c.fillStyle = graph.theme.secondary
      for (var gx = Math.ceil(graph.x0 / sx) * sx; gx <= graph.x1; gx += sx) {
        var px = X(gx)
        c.beginPath(); c.moveTo(px, 0); c.lineTo(px, h); c.stroke()
        if (Math.abs(gx) > sx / 2) c.fillText(label(gx, sx), px + 3, Math.min(h - 4, ay + 14))
      }
      for (var gy = Math.ceil(graph.y0 / sy) * sy; gy <= graph.y1; gy += sy) {
        var py = Y(gy)
        c.beginPath(); c.moveTo(0, py); c.lineTo(w, py); c.stroke()
        if (Math.abs(gy) > sy / 2) c.fillText(label(gy, sy), Math.min(w - 30, ax + 4), py - 3)
      }
      // The axes.
      c.strokeStyle = graph.theme.fill("stronger")
      c.lineWidth = 1.5
      c.beginPath(); c.moveTo(0, ay); c.lineTo(w, ay); c.moveTo(ax, 0); c.lineTo(ax, h); c.stroke()
      // The curve: a point a pixel, broken where it isn't defined or leaps
      // off the view (an asymptote).
      c.strokeStyle = "#1a73e8"
      c.lineWidth = 2.5
      c.lineJoin = "round"
      c.beginPath()
      var down = false, last = null
      for (var i = 0; i <= w; i++) {
        var x = graph.x0 + (graph.x1 - graph.x0) * i / w
        var y = graph.fn(x)
        var py2 = Y(y)
        if (!isFinite(y) || (last !== null && Math.abs(py2 - last) > h * 2)) { down = false; last = null; continue }
        if (!down) { c.moveTo(i, py2); down = true } else c.lineTo(i, py2)
        last = py2
      }
      c.stroke()
    }
    // Dragged: the view moves with the pointer.
    DragHandler {
      id: pan
      target: null
      property real fromX0: 0
      property real fromY0: 0
      property real spanX: 1
      property real spanY: 1
      onActiveChanged: if (active) { fromX0 = graph.x0; fromY0 = graph.y0; spanX = graph.x1 - graph.x0; spanY = graph.y1 - graph.y0 }
      onTranslationChanged: {
        if (!active) return
        graph.x0 = fromX0 - translation.x / plot.width * spanX; graph.x1 = graph.x0 + spanX
        graph.y0 = fromY0 + translation.y / plot.height * spanY; graph.y1 = graph.y0 + spanY
        plot.requestPaint()
      }
    }
    // Ctrl and the wheel: zoom about the pointer (the wheel alone goes on
    // to the answer).
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.NoButton
      cursorShape: pan.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
      onWheel: function(e) {
        if (!(e.modifiers & Qt.ControlModifier)) { e.accepted = false; return }
        graph.zoomAt(e.angleDelta.y > 0 ? 1 / 1.2 : 1.2, e.x, e.y)
      }
    }
    // Under the pointer (not while it's dragged): x there, and the curve's
    // y.
    HoverHandler { id: pointer }
    readonly property real hx: pointer.point.position.x
    readonly property real hxValue: graph.x0 + (graph.x1 - graph.x0) * hx / width
    readonly property real hyValue: graph.fn && pointer.hovered ? graph.fn(hxValue) : NaN
    readonly property real hy: (graph.y1 - hyValue) / (graph.y1 - graph.y0) * height
    readonly property bool reading: pointer.hovered && !pan.active && isFinite(hyValue)
    // A wave's (sines, cosines, tangents) x in π.
    readonly property bool waves: /\b(sin|sen|cos|tan|tg)\b/i.test(graph.formula)
    function figure(v) {
      if (!isFinite(v)) return ""
      var a = Math.abs(v)
      var t = a !== 0 && (a < 1e-4 || a >= 1e6) ? v.toExponential(3) : String(Number(v.toPrecision(6)))
      return t.replace("-", "−")
    }
    Item {
      anchors.fill: parent
      visible: plot.reading
      Repeater {
        model: Math.ceil(plot.height / 8)
        delegate: Rectangle { required property int index; x: plot.hx - 0.5; y: index * 8; width: 1; height: 4; color: graph.theme.secondary }
      }
      Rectangle {
        visible: plot.hy >= 0 && plot.hy <= plot.height
        x: plot.hx - width / 2
        y: plot.hy - height / 2
        width: 12
        height: 12
        radius: 6
        color: "#1a73e8"
        border.width: 2
        border.color: graph.theme.solid("raised")
      }
      Rectangle {
        id: readout
        // Beside the point, on the side with room.
        x: plot.hx + 14 + width > plot.width ? plot.hx - 14 - width : plot.hx + 14
        y: Math.max(0, Math.min(plot.height - height, (plot.hy >= 0 && plot.hy <= plot.height ? plot.hy : plot.height / 2) - height / 2))
        width: readoutGrid.implicitWidth + 20
        height: readoutGrid.implicitHeight + 14
        radius: 6
        color: graph.theme.solid("raised")
        border.width: 1
        border.color: graph.theme.fill("strong")
        Grid {
          id: readoutGrid
          anchors.centerIn: parent
          columns: 2
          columnSpacing: 10
          rowSpacing: 3
          Repeater {
            model: [["x", plot.waves ? plot.figure(Number((plot.hxValue / Math.PI).toFixed(2))) + "π" : plot.figure(plot.hxValue)],
                    ["y", plot.figure(plot.hyValue)]]
            delegate: Repeater {
              required property var modelData
              model: modelData
              delegate: Text {
                required property string modelData
                required property int index
                text: modelData
                color: index === 0 ? graph.theme.secondary : graph.theme.text
                font.family: graph.theme.textFontFamily
                font.pixelSize: graph.theme.size.callout
                font.weight: index === 0 ? Font.Normal : Font.Medium
              }
            }
          }
        }
      }
    }
    Connections {
      target: graph.theme
      function onTextChanged() { plot.requestPaint() }
    }
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
  }
}
