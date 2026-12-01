import QtQuick
import QtQuick.Shapes

// Download, drawn (as Google's): an arrow down into a tray, round-capped,
// on a 24-unit grid scaled to `size`.
Shape {
  id: icon
  property real size: 18
  property color color: "white"
  width: size
  height: size
  preferredRendererType: Shape.CurveRenderer
  ShapePath {
    strokeColor: icon.color
    strokeWidth: Math.max(1.6, icon.size / 11)
    fillColor: "transparent"
    capStyle: ShapePath.RoundCap
    joinStyle: ShapePath.RoundJoin
    scale: Qt.size(icon.size / 24, icon.size / 24)
    // The arrow's shaft and head.
    startX: 12; startY: 4
    PathLine { x: 12; y: 15 }
    PathMove { x: 7; y: 10.5 }
    PathLine { x: 12; y: 15.5 }
    PathLine { x: 17; y: 10.5 }
    // The tray.
    PathMove { x: 5; y: 15 }
    PathLine { x: 5; y: 19.5 }
    PathLine { x: 19; y: 19.5 }
    PathLine { x: 19; y: 15 }
  }
}
