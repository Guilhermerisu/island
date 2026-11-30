import QtQuick
import Quickshell.Widgets
import "../../../components"

// The conversations, top left of Google's answer, as the account's photo is
// top right (see AccountButton): a round button that opens a menu of New
// conversation (the hub: see AnswerView's hub), Open in Google, and the
// conversations Google keeps for the account (its latest ten, the open one
// marked; see overview.js threads), one of which opens whole in the island,
// to go on with (see AnswerView's openThread). It opens and closes as the
// account menu does, on the island's springs.
Item {
  id: conversations
  required property var answer
  readonly property var theme: answer.host.theme
  property bool menuOpen: false
  // The menu's shape, for telling a click on it from one elsewhere.
  readonly property Item menuArea: menuReveal
  // How far the menu reaches below the button, for the answer to grow to
  // (see AnswerView's implicitHeight), as the account menu's does.
  readonly property real menuReach: shown ? 6 + menu.height + 8
    : menuReveal.height > 0 ? menuReveal.y + menuReveal.height - height + 8 : 0
  readonly property bool shown: menuOpen
  implicitWidth: 36
  implicitHeight: 36

  Rectangle {
    anchors.centerIn: parent
    width: 36
    height: 36
    radius: 18
    color: buttonTip.hovered || conversations.menuOpen ? conversations.theme.wellHover : "transparent"
    Behavior on color { MotionColorAnimation { theme: conversations.theme } }
    scale: buttonMouse.pressed ? 0.92 : 1
    Behavior on scale { id: buttonScale; MotionAnimation { theme: conversations.theme; pace: towards(buttonScale.targetValue, buttonMouse.pressed ? "press" : "standard") } }
    Text {
      anchors.centerIn: parent
      text: "󰍜"
      color: buttonTip.hovered || conversations.menuOpen ? conversations.theme.text : conversations.theme.secondary
      font.family: conversations.theme.fontFamily
      font.pixelSize: conversations.theme.px(19)
    }
    Tooltip { id: buttonTip; theme: conversations.theme; text: "Menu" }
    MouseArea {
      id: buttonMouse
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: conversations.menuOpen = !conversations.menuOpen
    }
  }

  MotionSpring {
    id: menuWidth
    theme: conversations.theme
    pace: conversations.shown ? "morph" : "collapse"
    bounce: conversations.shown ? conversations.theme.morphBounce : 0
    target: 36
  }
  MotionSpring {
    id: menuHeight
    theme: conversations.theme
    pace: conversations.shown ? "morph" : "collapse"
    bounce: conversations.shown ? conversations.theme.morphBounce : 0
    target: 0
  }
  Timer {
    id: menuLag
    interval: conversations.theme.morphLag
    onTriggered: if (conversations.shown) menuHeight.target = menu.height; else menuWidth.target = 36
  }
  onMenuOpenChanged: if (menuOpen && menuColumn.list.length) menuColumn.topUp()
  onShownChanged: {
    if (shown) menuWidth.target = menu.width
    else menuHeight.target = 0
    menuLag.restart()
  }
  // Open, it follows the menu's size (the list coming in).
  Connections {
    target: menu
    function onHeightChanged() { if (conversations.shown && !menuLag.running) menuHeight.target = menu.height }
  }
  ClippingRectangle {
    id: menuReveal
    z: 100
    // On whole pixels: the menu is drawn through layers (its clip, the
    // popover's shadow), and a fraction of a pixel blurs it.
    visible: height > 0
    x: 0
    y: conversations.height + 6
    width: Math.max(1, Math.round(menuWidth.value))
    height: Math.max(0, Math.round(menuHeight.value))
    radius: 10
    color: "transparent"
    Popover {
      id: menu
      theme: conversations.theme
      open: menuReveal.height > 0
      scale: 1
      width: 300
      height: menuColumn.implicitHeight + 12
      Column {
        id: menuColumn
        x: 6
        y: 6
        width: parent.width - 12
        Repeater {
          model: [
            { glyph: "󰐕", label: "New conversation", act: "new" },
            { glyph: "󰏌", label: "Open in Google", act: "open" }
          ]
          delegate: Rectangle {
            id: action
            required property var modelData
            width: menuColumn.width
            height: 36
            radius: 8
            color: actionMouse.containsMouse ? conversations.theme.fill("strong") : "transparent"
            Behavior on color { MotionColorAnimation { theme: conversations.theme } }
            Text {
              x: 14
              anchors.verticalCenter: parent.verticalCenter
              text: action.modelData.glyph
              color: conversations.theme.secondary
              font.family: conversations.theme.fontFamily
              font.pixelSize: conversations.theme.px(16)
            }
            Text {
              x: 48
              anchors.verticalCenter: parent.verticalCenter
              text: action.modelData.label
              color: conversations.theme.text
              font.family: conversations.theme.textFontFamily
              font.pixelSize: conversations.theme.size.body
            }
            MouseArea {
              id: actionMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                conversations.menuOpen = false
                if (action.modelData.act === "new") conversations.answer.enterHub()
                else conversations.answer.openUrl(conversations.answer.searchUrl)
              }
            }
          }
        }
        // The account's conversations (signed in): five whole, then a
        // scrolling list with half of the sixth showing.
        Item {
          visible: threadList.count > 0 || conversations.answer.threadsComing
          width: menuColumn.width
          height: visible ? 13 : 0
          Rectangle { y: 6; width: parent.width; height: 1; color: conversations.theme.hairline }
        }
        Text {
          visible: threadList.count > 0 || conversations.answer.threadsComing
          x: 14
          height: visible ? 26 : 0
          verticalAlignment: Text.AlignVCenter
          text: "Recent"
          color: conversations.theme.secondary
          font.family: conversations.theme.textFontFamily
          font.pixelSize: conversations.theme.size.footnote
          font.weight: Font.Medium
        }
        // None yet, on their way: Google's dots where they'll be.
        Item {
          visible: threadList.count === 0 && conversations.answer.threadsComing
          width: menuColumn.width
          height: visible ? 36 : 0
          ThinkingDots { x: 48; anchors.verticalCenter: parent.verticalCenter; running: parent.visible }
        }
        // The rows: the answer's list (Google's order) let out five at a
        // time (ten at first), the rest held back unseen; Google asked for
        // more before they run out (see AnswerView's moreThreads), so the
        // list's end rarely waits. One deleted: the next held back takes
        // its place at the end.
        readonly property int batch: 5
        property int released: 10
        // Asked for more at the list's end: let out once they're in.
        property bool wanting: false
        readonly property var list: conversations.answer.threads
        // Waiting on Google for rows to show (Google's dots at the end).
        readonly property bool waiting: conversations.answer.threadsLoading
          && (wanting || list.length < released) && conversations.answer.moreThreadsThere
        function more() {
          if (list.length > released) released = Math.min(list.length, released + batch)
          else if (conversations.answer.moreThreadsThere) wanting = true
          topUp()
        }
        // Held back fewer than a batch: more asked for, unseen (the menu
        // open only: nothing's asked of Google for a menu not looked at).
        function topUp() {
          if (conversations.menuOpen && list.length - released < batch) conversations.answer.moreThreads()
        }
        // Kept in step with the list row by row, by id (moved, put in or
        // taken out, each with its motion; a list put in whole would send
        // the view back to its top and swap rows in place).
        function syncRows() {
          if (wanting && (list.length >= released + batch || !conversations.answer.threadsLoading)) {
            wanting = false
            released = Math.min(list.length, released + batch)
          }
          var shown = list.slice(0, released)
          var ids = {}
          shown.forEach(function(t) { ids[t.id] = true })
          for (var r = rows.count - 1; r >= 0; r--) if (!ids[rows.get(r).id]) rows.remove(r)
          for (var i = 0; i < shown.length; i++) {
            var row = { id: shown[i].id, title: shown[i].title, current: !!shown[i].current }
            var at = -1
            for (var j = i; j < rows.count; j++) if (rows.get(j).id === row.id) { at = j; break }
            if (at < 0) rows.insert(i, row)
            else {
              if (at !== i) rows.move(at, i, 1)
              var was = rows.get(i)
              if (was.title !== row.title || was.current !== row.current) { rows.setProperty(i, "title", row.title); rows.setProperty(i, "current", row.current) }
            }
          }
        }
        onListChanged: { syncRows(); if (list.length && released > 0) topUp() }
        onReleasedChanged: syncRows()
        Connections {
          target: conversations.answer
          function onThreadsLoadingChanged() { if (!conversations.answer.threadsLoading) menuColumn.syncRows() }
        }
        ListModel { id: rows }
        Component.onCompleted: syncRows()
        ListView {
          id: threadList
          readonly property int rowHeight: 36
          width: menuColumn.width
          height: Math.min(count, 5.5) * rowHeight
          Behavior on height { MotionAnimation { theme: conversations.theme; pace: "morph" } }
          model: rows
          clip: true
          // At its end: the next ones (see menuColumn's more), Google's dots
          // under the last while they're on their way.
          onAtYEndChanged: if (atYEnd && count > 0) menuColumn.more()
          footer: Item {
            width: threadList.width
            height: menuColumn.waiting && threadList.count > 0 ? threadList.rowHeight : 0
            Behavior on height { MotionAnimation { theme: conversations.theme; pace: "standard" } }
            clip: true
            ThinkingDots { x: 48; anchors.verticalCenter: parent.verticalCenter; running: parent.height > 0 }
          }
          // A row deleted fades where it is; the rows below close up; one
          // coming in (or back) fades in.
          remove: Transition {
            MotionAnimation { theme: conversations.theme; property: "opacity"; to: 0; pace: "fade"; curve: "fade" }
          }
          add: Transition {
            MotionAnimation { theme: conversations.theme; property: "opacity"; from: 0; to: 1; pace: "fade"; curve: "fade" }
          }
          displaced: Transition {
            MotionAnimation { theme: conversations.theme; property: "y"; pace: "morph" }
          }
          // (Past five rows, by its count: its height is still on its way
          // while rows come and go, and would look short of them.)
          readonly property bool scrolls: count > 5
          interactive: scrolls
          // Rows gone (deleted, or the dots' row closing): back within the
          // list, never past its end on empty room.
          onContentHeightChanged: if (!listGlide.running && contentY > originY + maxY) contentY = originY + maxY
          boundsBehavior: Flickable.StopAtBounds
          pixelAligned: true
          // Scrolled smoothly, kept from the answer behind it (as the
          // account menu's list).
          readonly property real maxY: Math.max(0, contentHeight - height)
          property real headed: 0
          NumberAnimation { id: listGlide; target: threadList; property: "contentY"; duration: 160; easing.type: Easing.OutCubic }
          WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: function(event) {
              event.accepted = true
              threadList.cancelFlick()
              var from = listGlide.running ? threadList.headed : threadList.contentY
              var by = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y / 120 * 40
              threadList.headed = Math.max(threadList.originY, Math.min(threadList.originY + threadList.maxY, from - by))
              listGlide.stop()
              listGlide.from = threadList.contentY
              listGlide.to = threadList.headed
              listGlide.start()
            }
          }
          OverlayScrollbar {
            flickable: threadList
            parent: threadList
            visible: threadList.scrolls
            theme: conversations.theme
            alwaysShown: true
            quiet: true
            restThickness: 3
            engagedThickness: 3
            restAlpha: 0.22
          }
          delegate: Rectangle {
            id: row
            // (A ListModel row: its roles, id, title, current.)
            required property var model
            // The scrollbar's lane kept, there or not: the rows never change
            // width as the list grows into scrolling.
            width: threadList.width - 10
            height: threadList.rowHeight
            radius: 8
            color: rowMouse.containsMouse ? conversations.theme.fill("strong") : row.model.current ? conversations.theme.fill("subtle") : "transparent"
            Behavior on color { MotionColorAnimation { theme: conversations.theme } }
            // The one open: a dot before it.
            Rectangle {
              visible: row.model.current
              x: 20
              anchors.verticalCenter: parent.verticalCenter
              width: 6
              height: 6
              radius: 3
              color: conversations.theme.text
            }
            HoverHandler { id: rowHover }
            // Being deleted (see AnswerView's forgetThread): pulsing, faint,
            // till Google's done it, and so on its way out (its id kept: the
            // model's roles gone by then).
            property string keptId: ""
            Component.onCompleted: keptId = row.model.id
            readonly property bool going: conversations.answer.forgetQueue.indexOf(row.keptId) >= 0 || !!conversations.answer.forgotten[row.keptId]
            Text {
              x: 48
              opacity: row.going ? 0.45 : 1
              SequentialAnimation on opacity {
                running: row.going && conversations.answer.active
                loops: Animation.Infinite
                NumberAnimation { from: 0.45; to: 0.2; duration: 700; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.2; to: 0.45; duration: 700; easing.type: Easing.InOutSine }
              }
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width - 48 - 40
              text: row.model.title
              elide: Text.ElideRight
              color: conversations.theme.text
              font.family: conversations.theme.textFontFamily
              font.pixelSize: conversations.theme.size.body
              font.weight: row.model.current ? Font.Medium : Font.Normal
            }
            MouseArea {
              id: rowMouse
              anchors.fill: parent
              hoverEnabled: true
              enabled: !row.going
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                conversations.menuOpen = false
                if (!row.model.current) conversations.answer.openThread(row.model.id)
              }
            }
            // Deleted, on Google (the menu stays open): shown on the row's
            // hover, as the account menu's remove; none on one going.
            IconButton {
              answer: conversations.answer
              anchors.right: parent.right
              anchors.rightMargin: 4
              anchors.verticalCenter: parent.verticalCenter
              width: 28
              height: 28
              radius: 6
              glyph: "󰆴"
              label: "Delete from Google"
              danger: true
              opacity: rowHover.hovered && !row.going ? 1 : 0
              visible: opacity > 0
              Behavior on opacity { MotionAnimation { theme: conversations.theme; pace: "quick"; curve: "fade" } }
              onClicked: conversations.answer.forgetThread(row.model.id)
            }
          }
        }
      }
    }
  }
}
