import QtQuick
import "../../../components"

// An icon button as the island draws them (see CcSection, PlayerView): no
// fill at rest, the theme's well under the pointer, a tooltip with its name,
// a little press. Over a picture it keeps a see-through backing, to show.
Rectangle {
  id: button
  required property var answer
  property string glyph: ""
  property string label: ""
  property bool onPicture: false
  // Red under the pointer, for one that takes something away.
  property bool danger: false
  signal clicked()
  readonly property var theme: answer.host.theme
  // (The tooltip's hover, not the MouseArea's: see Tooltip.)
  readonly property bool lit: tip.hovered
  width: 32
  height: 32
  radius: 16
  color: lit ? theme.wellHover : onPicture ? theme.withAlpha(theme.background, 0.72) : "transparent"
  Behavior on color { MotionColorAnimation { theme: button.theme } }
  scale: mouse.pressed ? 0.92 : 1
  Behavior on scale { id: scaleMotion; MotionAnimation { theme: button.theme; pace: towards(scaleMotion.targetValue, mouse.pressed ? "press" : "standard") } }
  // A drawn icon in place of the glyph, when given (its root sized and
  // coloured by `size` and `ink`).
  property Component art: null
  readonly property color ink: lit && danger ? theme.system.red : lit || onPicture ? theme.text : theme.secondary
  Loader {
    anchors.centerIn: parent
    active: !!button.art
    sourceComponent: button.art
  }
  Text {
    visible: !button.art
    anchors.centerIn: parent
    text: button.glyph
    color: button.ink
    font.family: button.theme.fontFamily
    font.pixelSize: button.theme.px(17)
  }
  Tooltip { id: tip; theme: button.theme; text: button.label }
  MouseArea {
    id: mouse
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: button.clicked()
  }
}
