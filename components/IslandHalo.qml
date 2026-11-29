import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import "Squircle.js" as Squircle

// A ring of Google's colours around the island, for an addon working in the
// background (see Addon's `halo`). Working: turning. Done: a quick burst
// round, then slowing right down, to a turn so slow it's hardly seen (but
// never still) while it waits to be looked at. Laid under the island and a
// little bigger, so only its rim shows round the island's edge, never over
// what's in it (the clock, a live activity, a notification), and built
// from the island's own frame, so it follows every morph.
Item {
  id: halo
  required property var theme
  // The island (its frame, scale and origin).
  required property Item shape
  // "working", "done", or "" (gone).
  property string phase: ""
  // How far the rim reaches past the island's edge (kept small: the island
  // shouldn't look bigger for it).
  readonly property real rim: 1.5

  x: shape.x
  y: shape.y
  width: shape.width
  height: shape.height
  scale: shape.scale
  transformOrigin: shape.transformOrigin
  opacity: phase === "" ? 0 : 1
  visible: opacity > 0.01
  Behavior on opacity { id: fade; MotionAnimation { theme: halo.theme; pace: towards(fade.targetValue, halo.phase !== "" ? "standard" : "exit"); curve: "fade" } }

  // The turning ring: its angle and speed (degrees a second).
  property real angle: 0
  property real speed: loading
  readonly property real loading: 240
  readonly property real burst: 2400
  readonly property real waiting: 12
  FrameAnimation {
    running: halo.visible
    onTriggered: halo.angle = (halo.angle + halo.speed * frameTime) % 360
  }
  property string lastPhase: ""
  onPhaseChanged: {
    finishing.stop()
    if (phase === "working") speed = loading
    // Done as you watched it work: the burst, then the slow turn; put away
    // afterwards (or after a restart), the slow turn alone.
    else if (phase === "done") { if (lastPhase === "working") finishing.start(); else speed = waiting }
    lastPhase = phase
  }
  SequentialAnimation {
    id: finishing
    NumberAnimation { target: halo; property: "speed"; to: halo.burst; duration: halo.theme.scaled(250); easing.type: Easing.InCubic }
    NumberAnimation { target: halo; property: "speed"; to: halo.waiting; duration: halo.theme.scaled(900); easing.type: Easing.OutCubic }
  }
  // The island's outline grown by the rim on every side.
  readonly property var frame: shape.frame
  readonly property string outline: Squircle.path(frame.width + 2 * rim, frame.height + 2 * rim, ({
    topLeft: frame.top > 0 ? frame.top + rim : 0, topRight: frame.top > 0 ? frame.top + rim : 0,
    bottomLeft: frame.radius + rim, bottomRight: frame.radius + rim }), 0.6)

  // Google's colours as its own spinner has them: mostly blue, red, yellow
  // and green each a short stretch, with little blending between (blended,
  // they made oranges, limes and teals), in the deeper tones of Google's
  // own interface (its logo's are too loud as a ring).
  readonly property var tones: ({ blue: "#1a73e8", red: "#d93025", yellow: "#f9ab00", green: "#1e8e3e" })

  // The island's outline, grown, filled with `gradient` (under the island:
  // only the rim shows).
  component Rim: Item {
    id: rimItem
    // (An inline component doesn't see the ids around it.)
    required property Item owner
    property alias gradient: path.fillGradient
    x: -owner.rim
    y: -owner.rim
    width: owner.width + 2 * owner.rim
    height: owner.height + 2 * owner.rim
    visible: false
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        id: path
        strokeWidth: -1
        PathSvg { path: rimItem.owner.outline }
      }
    }
  }
  // A rim drawn sharp, with a soft glow of it.
  component Glowing: Item {
    required property Item source
    property real glow: 0.8
    anchors.fill: source
    MultiEffect { anchors.fill: parent; source: parent.source; blurEnabled: true; blur: 0.4; blurMax: 10; opacity: parent.glow }
    MultiEffect { anchors.fill: parent; source: parent.source; opacity: 0.9 }
  }

  Rim {
    id: ring
    owner: halo
    gradient: ConicalGradient {
      centerX: ring.width / 2
      centerY: ring.height / 2
      angle: halo.angle
      GradientStop { position: 0.00; color: halo.tones.blue }
      GradientStop { position: 0.15; color: halo.tones.blue }
      GradientStop { position: 0.20; color: halo.tones.red }
      GradientStop { position: 0.36; color: halo.tones.red }
      GradientStop { position: 0.41; color: halo.tones.yellow }
      GradientStop { position: 0.57; color: halo.tones.yellow }
      GradientStop { position: 0.62; color: halo.tones.green }
      GradientStop { position: 0.78; color: halo.tones.green }
      GradientStop { position: 0.83; color: halo.tones.blue }
      GradientStop { position: 1.00; color: halo.tones.blue }
    }
  }
  Glowing { source: ring }
}
