import QtQuick
import "../../../components"

// The answer's pill button (the quiz's Next, Try again, New quiz; the
// choices' send): the leading one ("strong") in the theme's text colour, the
// rest in its fill, never the accent. Its MouseArea takes the click before
// the answer's text selection can.
Rectangle {
  id: pill
  required property var theme
  property string label: ""
  property bool strong: false
  // A mark after the label (as "→").
  property string trailing: ""
  signal clicked()
  implicitWidth: pillLabel.implicitWidth + 32
  implicitHeight: 34
  radius: 17
  color: strong ? theme.withAlpha(theme.text, pillMouse.containsMouse && enabled ? 0.85 : 1)
    : theme.fill(pillMouse.containsMouse && enabled ? "stronger" : "raised")
  opacity: enabled ? 1 : 0.45
  Behavior on color { MotionColorAnimation { theme: pill.theme } }
  Behavior on opacity { MotionAnimation { theme: pill.theme; pace: "quick" } }
  scale: pillMouse.pressed ? 0.95 : 1
  Behavior on scale { MotionAnimation { theme: pill.theme; pace: pillMouse.pressed ? "press" : "standard" } }
  Text {
    id: pillLabel
    anchors.centerIn: parent
    text: pill.label + (pill.trailing ? "  " + pill.trailing : "")
    color: pill.strong ? pill.theme.background : pill.theme.text
    font.family: pill.theme.textFontFamily
    font.pixelSize: pill.theme.size.callout
    font.weight: Font.Medium
  }
  MouseArea {
    id: pillMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: pill.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: if (pill.enabled) pill.clicked()
  }
}
