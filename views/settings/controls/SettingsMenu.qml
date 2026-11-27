import QtQuick
import "../../../components"

// Settings' pop-up menu, opened by a SettingsPopUp (`button`) with its
// options; picking one hands it to the button's pick(). `owner` is the
// button it last opened for, kept while it fades out so its choice stays
// checked.
Popover {
  id: menu
  required property var view
  property Item button: null
  property Item owner: null
  property var options: []
  theme: view.host.theme
  open: !!button
  transformOrigin: Item.Center
  z: 50

  FontMetrics { id: menuFont; font.family: menu.view.host.theme.textFontFamily; font.letterSpacing: menu.view.host.theme.tracking(menu.view.host.theme.textFontFamily, menu.view.detailFontSize); font.pixelSize: menu.view.detailFontSize }
  function openFor(target) {
    var widest = 0
    for (var i = 0; i < target.options.length; i++) widest = Math.max(widest, menuFont.advanceWidth(target.options[i].label))
    options = target.options
    owner = target
    var trails = target.options.some(function(o) { return !!o.trail })
    var w = Math.ceil(Math.max(target.width, widest + 52 + (trails ? 28 : 0)))
    var h = target.options.length * 28 + 10
    var p = target.mapToItem(view, 0, 0)
    // As macOS's pop-up menus: the current choice opens over the button.
    var chosen = 0
    for (var j = 0; j < target.options.length; j++) if (target.isSelected(target.options[j].value)) { chosen = j; break }
    var top = p.y + (target.height - 28) / 2 - 5 - chosen * 28
    place(Math.max(4, p.x + target.width - w), Math.max(4, Math.min(view.height - h - 4, top)), w, h)
    button = target
  }

  Column {
    id: menuColumn
    x: 5
    y: 5
    width: parent.width - 10
    Repeater {
      model: menu.options
      delegate: Rectangle {
        id: menuItem
        required property var modelData
        readonly property bool chosen: !!menu.owner && menu.owner.isSelected(modelData.value)
        width: menuColumn.width
        height: 28
        radius: menu.view.host.theme.radii.small
        color: itemMouse.containsMouse ? menu.view.accent : "transparent"
        Text {
          x: 8
          anchors.verticalCenter: parent.verticalCenter
          visible: menuItem.chosen
          text: "󰄬"
          color: itemMouse.containsMouse ? menu.view.accentInk : menu.view.text
          font.family: menu.view.host.theme.fontFamily
          font.pixelSize: menu.view.host.theme.px(12)
        }
        Text {
          x: 26
          anchors.verticalCenter: parent.verticalCenter
          text: menuItem.modelData.label
          textFormat: Text.PlainText
          color: itemMouse.containsMouse ? menu.view.accentInk : menu.view.text
          font.family: menu.view.host.theme.textFontFamily
          font.letterSpacing: menu.view.host.theme.tracking(menu.view.host.theme.textFontFamily, menu.view.detailFontSize)
          font.pixelSize: menu.view.detailFontSize
        }
        MouseArea {
          id: itemMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: function(mouse) {
            var target = menu.button
            var additive = target && target.multiSelect && (mouse.modifiers & Qt.ControlModifier)
            if (!additive) menu.button = null
            if (target) target.pick(menuItem.modelData.value, additive)
          }
        }
        // The choice's second action (see SettingsPopUp's trail), at its
        // end: shown on the row's hover, as the island's icon buttons, red
        // under the pointer.
        Rectangle {
          visible: !!menuItem.modelData.trail && opacity > 0
          opacity: itemMouse.containsMouse || trailTip.hovered ? 1 : 0
          Behavior on opacity { MotionAnimation { theme: menu.view.host.theme; pace: "quick"; curve: "fade" } }
          anchors.right: parent.right
          anchors.rightMargin: 2
          anchors.verticalCenter: parent.verticalCenter
          width: 24
          height: 24
          radius: menu.view.host.theme.radii.small
          color: trailTip.hovered ? menu.view.host.theme.wellHover : "transparent"
          Behavior on color { MotionColorAnimation { theme: menu.view.host.theme } }
          Text {
            anchors.centerIn: parent
            text: menuItem.modelData.trail || ""
            color: trailTip.hovered ? menu.view.host.theme.system.red : itemMouse.containsMouse ? menu.view.accentInk : menu.view.text
            font.family: menu.view.host.theme.fontFamily
            font.pixelSize: menu.view.host.theme.px(13)
          }
          Tooltip { id: trailTip; theme: menu.view.host.theme; text: menuItem.modelData.trailTip || "" }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              var target = menu.button
              menu.button = null
              if (target) target.trailed(menuItem.modelData.value)
            }
          }
        }
      }
    }
  }
}
