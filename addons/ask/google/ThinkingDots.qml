import QtQuick

// Three dots pulsing in turn, in Google's colours, each going round all
// four (blue, red, yellow, green) a step behind the one before, so the
// three together keep turning through them: Google at work (an answer on
// its way, more of the conversations' list).
Row {
  id: dots
  property bool running: false
  spacing: 6
  // Google's interface tones, as the island's ring has them (see
  // IslandHalo).
  readonly property var tones: ["#1a73e8", "#d93025", "#f9ab00", "#1e8e3e"]
  // How far round the colours have come: one step a beat.
  property real turn: 0
  NumberAnimation on turn {
    running: dots.running
    from: 0; to: 4; duration: 4 * 700
    loops: Animation.Infinite
  }
  function colourAt(t) {
    var i = Math.floor(t) % 4, f = t - Math.floor(t)
    // Held on each colour most of the beat, eased into the next.
    f = f < 0.6 ? 0 : (f - 0.6) / 0.4
    f = f * f * (3 - 2 * f)
    return Qt.tint(tones[i], Qt.alpha(tones[(i + 1) % 4], f))
  }
  Repeater {
    model: 3
    delegate: Rectangle {
      required property int index
      width: 6
      height: 6
      radius: 3
      color: dots.colourAt((dots.turn + 4 - index) % 4)
      opacity: 0.45
      SequentialAnimation on opacity {
        running: dots.running
        loops: Animation.Infinite
        PauseAnimation { duration: index * 160 }
        NumberAnimation { to: 1; duration: 320; easing.type: Easing.OutQuad }
        NumberAnimation { to: 0.45; duration: 320; easing.type: Easing.InQuad }
        PauseAnimation { duration: (2 - index) * 160 + 200 }
      }
    }
  }
}
