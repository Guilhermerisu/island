import QtQuick
import Quickshell.Widgets
import "../../../components"

// A menu under its button (this fills the button), opening as the island
// morphs: from the button's size it grows sideways, its height trailing
// just behind, on the island's springs and pace (its motion speed
// included), swinging a touch past as it grows; it closes the other way
// round, height first. Open, it follows its content's height. The answer
// grows with it (see `reach`).
Item {
  id: morph
  required property var theme
  property bool shown: false
  // The menu's width (its height is its content's).
  property real menuWidth: 280
  // Under the button's right end (else its left).
  property bool alignRight: false
  // Its shape, for telling a click on it from one elsewhere.
  readonly property Item area: reveal
  // How far it reaches below the button, for the answer to grow to (see
  // AnswerView's implicitHeight): opening, its full size at once, so the
  // island grows with it; closing, its shape as it shrinks, so the island
  // doesn't cut it off.
  readonly property real reach: shown ? 6 + menu.height + 8
    : reveal.height > 0 ? reveal.y + reveal.height - height + 8 : 0
  // What it holds, laid out in its width (its height, the menu's).
  default property alias content: body.data
  anchors.fill: parent
  z: 100

  MotionSpring {
    id: widthSpring
    theme: morph.theme
    pace: morph.shown ? "morph" : "collapse"
    bounce: morph.shown ? morph.theme.morphBounce : 0
    target: morph.width
  }
  MotionSpring {
    id: heightSpring
    theme: morph.theme
    pace: morph.shown ? "morph" : "collapse"
    bounce: morph.shown ? morph.theme.morphBounce : 0
    target: 0
  }
  Timer {
    id: lag
    interval: morph.theme.morphLag
    onTriggered: if (morph.shown) heightSpring.target = menu.height; else widthSpring.target = morph.width
  }
  // Closed at once, no motion (its view gone: nothing to see it close,
  // and it mustn't be seen closing as the view comes back).
  function snapShut() {
    lag.stop()
    widthSpring.velocity = heightSpring.velocity = 0
    widthSpring.target = widthSpring.value = morph.width
    heightSpring.target = heightSpring.value = 0
  }
  onShownChanged: {
    if (shown) widthSpring.target = menu.width
    else heightSpring.target = 0
    lag.restart()
  }
  Connections {
    target: menu
    function onHeightChanged() { if (morph.shown && !lag.running) heightSpring.target = menu.height }
  }
  ClippingRectangle {
    id: reveal
    // On whole pixels: the menu is drawn through layers (its clip, the
    // popover's shadow), and a fraction of a pixel blurs it.
    visible: height > 0
    x: morph.alignRight ? Math.round(morph.width - width) : 0
    y: morph.height + 6
    width: Math.max(1, Math.round(widthSpring.value))
    height: Math.max(0, Math.round(heightSpring.value))
    radius: 10
    color: "transparent"
    Popover {
      id: menu
      theme: morph.theme
      // Open for as long as the shape shows, so it shrinks away with it
      // rather than fading out first.
      open: reveal.height > 0
      // Shown by the growing shape rather than grown in place.
      scale: 1
      x: morph.alignRight ? Math.round(reveal.width - width) : 0
      width: morph.menuWidth
      height: body.height + 12
      Item {
        id: body
        x: 6
        y: 6
        width: parent.width - 12
        height: childrenRect.height
      }
    }
  }
}
