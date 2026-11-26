import QtQuick
import "../../../components"

// A table in the answer's text (see TableBlock) on a card, as code sits:
// no wider than the answer, a wider table scrolling sideways, dragged,
// with Shift and the wheel, or by its bar (the wheel alone still scrolls
// the answer).
Item {
  // The answer (see AnswerView) and the block it draws (an answer's block
  // delegate: its modelData and kind).
  required property var answer
  required property var block
  id: card
  visible: block.kind === "table"
  width: parent.width
  readonly property var theme: answer.host.theme
  readonly property real pad: 14
  // The table's own width: its columns at about a letter's width each (40
  // letters at most, past which they wrap), or the card's when that's more.
  readonly property real naturalWidth: {
    var rows = block.modelData.rows || [], n = 0, sum = 0
    rows.forEach(function(r) { n = Math.max(n, r.length) })
    for (var c = 0; c < n; c++) {
      var longest = 4
      rows.forEach(function(r) { longest = Math.max(longest, Math.min(40, String(r[c] || "").length)) })
      sum += longest * theme.size.body * 0.6 + 10
    }
    return sum
  }
  readonly property bool wide: flick.contentWidth > flick.width + 1
  height: visible ? table.height + 12 + (wide ? lane.height : 0) : 0

  Rectangle {
    anchors.fill: parent
    radius: 10
    color: card.theme.fill("raised")
  }

  Flickable {
    id: flick
    x: card.pad
    y: 6
    width: card.width - 2 * card.pad
    height: table.height
    contentWidth: table.width
    contentHeight: table.height
    clip: true
    // (Moved by its drag, Shift and the wheel, and its bar only: a
    // sideways-only list would take the wheel from the answer.)
    interactive: false
    TableBlock {
      id: table
      answer: card.answer
      block: card.block
      width: Math.max(flick.width, card.naturalWidth)
    }
  }

  // Dragged sideways (taking over from the answer's text selection).
  DragHandler {
    id: drag
    target: null
    enabled: card.wide
    yAxis.enabled: false
    grabPermissions: PointerHandler.CanTakeOverFromAnything
    property real start: 0
    onActiveChanged: if (active) { glide.stop(); start = flick.contentX }
    onTranslationChanged: if (active) flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, start - translation.x))
  }
  // Shift and the wheel: sideways (the wheel alone goes on to the answer).
  // (A MouseArea takes the wheel either way round: Shift can turn it
  // sideways before it gets here.)
  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    enabled: card.wide
    // (Over the rows: it shows the drag's hand.)
    cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
    onWheel: function(e) {
      if (!(e.modifiers & Qt.ShiftModifier)) { e.accepted = false; return }
      card.glideBy(-(e.angleDelta.y || e.angleDelta.x))
    }
  }
  // Gliding there, as the answer does from the keyboard: turns in a row
  // adding up.
  NumberAnimation { id: glide; target: flick; property: "contentX"; duration: card.theme.scaled(150); easing.type: Easing.OutCubic }
  function glideBy(dx) {
    var from = glide.running ? glide.to : flick.contentX
    glide.stop()
    glide.to = Math.max(0, Math.min(flick.contentWidth - flick.width, from + dx))
    glide.start()
  }

  // Its sideways bar, in a lane of its own under the rows.
  Item {
    id: lane
    visible: card.wide
    x: card.pad
    y: flick.y + flick.height + 2
    width: flick.width
    height: 12
    readonly property real ratio: flick.width / Math.max(1, flick.contentWidth)
    Rectangle {
      readonly property bool engaged: laneMouse.containsMouse || laneMouse.pressed
      x: (parent.width - width) * (flick.contentX / Math.max(1, flick.contentWidth - flick.width))
      anchors.verticalCenter: parent.verticalCenter
      width: Math.max(28, parent.width * lane.ratio)
      height: engaged ? 7 : 4
      radius: height / 2
      color: card.theme.withAlpha(card.theme.text, engaged ? 0.55 : 0.35)
      Behavior on height { MotionAnimation { theme: card.theme; pace: "quick" } }
    }
    MouseArea {
      id: laneMouse
      anchors.fill: parent
      anchors.margins: -4
      hoverEnabled: true
      preventStealing: true
      property real from: 0
      property real start: 0
      onPressed: function(e) { from = e.x; start = flick.contentX }
      onPositionChanged: function(e) {
        if (pressed) flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, start + (e.x - from) / lane.ratio))
      }
    }
  }
}
