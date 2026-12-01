import QtQuick

// A menu's list scrolled smoothly by the wheel or touchpad, kept from the
// answer behind it: each move shifts where it's headed, and it glides there
// from wherever it is (a move mid-glide carries on, not restarts).
WheelHandler {
  id: wheel
  required property Flickable flickable
  readonly property bool gliding: glide.running
  // Its furthest, down (its top: the list's origin).
  readonly property real maxY: Math.max(0, flickable.contentHeight - flickable.height)
  property real headed: 0
  acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
  property NumberAnimation glide: NumberAnimation { target: wheel.flickable; property: "contentY"; duration: 160; easing.type: Easing.OutCubic }
  onWheel: function(event) {
    event.accepted = true
    flickable.cancelFlick()
    var from = glide.running ? headed : flickable.contentY
    var by = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y / 120 * 40
    headed = Math.max(flickable.originY, Math.min(flickable.originY + maxY, from - by))
    glide.stop()
    glide.from = flickable.contentY
    glide.to = headed
    glide.start()
  }
}
