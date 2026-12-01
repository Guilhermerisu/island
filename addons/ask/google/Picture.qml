import QtQuick
import "../../../components"

// A picture in the answer, its place kept at its size from the start: until
// the file comes (overview.py marks it "pending" while Google still writes)
// and has loaded, a placeholder in the theme's fill, breathing; then the
// picture fades in over it. Sized by whoever places it, never by the file,
// so nothing moves when it arrives.
Item {
  id: picture
  required property var answer
  // The picture's file, "pending" (still to come), or "" (none).
  property string file: ""
  // Its own placeholder while it comes (off: its user draws one of its
  // own shape, as the match card's crests).
  property bool placeholder: true
  property int fillMode: Image.PreserveAspectCrop
  property int horizontalAlignment: Image.AlignHCenter
  property alias sourceSize: image.sourceSize
  property alias mipmap: image.mipmap
  // The file's own size, once loaded (for those that size by it).
  readonly property alias implicitImageWidth: image.implicitWidth
  readonly property alias implicitImageHeight: image.implicitHeight
  readonly property bool ready: image.status === Image.Ready
  readonly property var theme: answer.host.theme

  Rectangle {
    id: placeholder
    anchors.fill: parent
    visible: picture.placeholder && picture.file !== "" && image.opacity < 1
    color: picture.theme.fill("raised")
    SequentialAnimation on opacity {
      running: placeholder.visible && picture.answer.active
      loops: Animation.Infinite
      NumberAnimation { from: 1; to: 0.55; duration: 900; easing.type: Easing.InOutSine }
      NumberAnimation { from: 0.55; to: 1; duration: 900; easing.type: Easing.InOutSine }
    }
  }
  Image {
    id: image
    anchors.fill: parent
    // A saved file only (anything else is still to come).
    source: picture.file.charAt(0) === "/" ? "file://" + picture.file : ""
    fillMode: picture.fillMode
    horizontalAlignment: picture.horizontalAlignment
    asynchronous: true
    smooth: true
    opacity: picture.ready ? 1 : 0
    Behavior on opacity { MotionAnimation { theme: picture.theme; pace: "standard"; curve: "fade" } }
  }
}
