import QtQuick
import Quickshell.Widgets
import "../../../components"

// The Google account searches go as, beside the answer's search box: signed
// out, a Sign in button; signed in, the account's photo, which opens a menu
// of the accounts signed in, the one in use first (a click switches to one,
// and the search runs again as it; its door takes it off the island), Add account and Sign
// out of all accounts (Google signs out only all at once). See AskAddon's
// accounts.
Item {
  id: account
  required property var answer
  readonly property var ask: answer.ask
  readonly property var theme: answer.host.theme
  property bool menuOpen: false
  // The menu's shape, for telling a click on it from one elsewhere.
  readonly property Item menuArea: menuReveal
  // How far the menu reaches below the button, for the answer to grow to (see
  // AnswerView's implicitHeight): opening, its full size at once, so the
  // island grows with it; closing, its shape as it shrinks, so the island
  // doesn't cut it off.
  readonly property real menuReach: shown ? 6 + menu.height + 8
    : menuReveal.height > 0 ? menuReveal.y + menuReveal.height - height + 8 : 0
  implicitWidth: ask.signedIn ? 36 : signInButton.width
  implicitHeight: 36

  // Signed out: Sign in, as the island's text buttons.
  Rectangle {
    id: signInButton
    visible: !account.ask.signedIn
    anchors.verticalCenter: parent.verticalCenter
    width: signInLabel.implicitWidth + 28
    height: 32
    radius: 16
    color: account.theme.fill(signInTip.hovered ? "stronger" : "raised")
    Behavior on color { MotionColorAnimation { theme: account.theme } }
    scale: signInMouse.pressed ? 0.95 : 1
    Behavior on scale { id: signInScale; MotionAnimation { theme: account.theme; pace: towards(signInScale.targetValue, signInMouse.pressed ? "press" : "standard") } }
    Text {
      id: signInLabel
      anchors.centerIn: parent
      text: account.ask.accountBusy ? "Signing in…" : "Sign in"
      color: account.theme.text
      font.family: account.theme.textFontFamily
      font.pixelSize: account.theme.size.callout
      font.weight: Font.Medium
    }
    Tooltip { id: signInTip; theme: account.theme; alignEnd: true; text: "Sign in to Google, to make images" }
    MouseArea {
      id: signInMouse
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: account.ask.signIn()
    }
  }

  // Signed in: the account's photo (its initial without one).
  component Avatar: ClippingRectangle {
    id: avatar
    property var who: null
    radius: width / 2
    color: account.theme.accent
    Text {
      visible: !(avatar.who && avatar.who.photo)
      anchors.centerIn: parent
      text: avatar.who ? String(avatar.who.name || avatar.who.email || "?").charAt(0).toUpperCase() : ""
      color: account.theme.contrastOn(account.theme.accent)
      font.family: account.theme.textFontFamily
      font.pixelSize: avatar.height * 0.45
      font.weight: Font.DemiBold
    }
    Image {
      anchors.fill: parent
      visible: !!(avatar.who && avatar.who.photo)
      source: avatar.who && avatar.who.photo ? "file://" + avatar.who.photo : ""
      fillMode: Image.PreserveAspectCrop
      sourceSize.width: 96
      sourceSize.height: 96
      smooth: true
    }
  }
  Rectangle {
    id: photoButton
    visible: account.ask.signedIn
    anchors.centerIn: parent
    width: 36
    height: 36
    radius: 18
    color: photoTip.hovered || account.menuOpen ? account.theme.wellHover : "transparent"
    Behavior on color { MotionColorAnimation { theme: account.theme } }
    Avatar { anchors.centerIn: parent; width: 28; height: 28; who: account.ask.account }
    Tooltip { id: photoTip; theme: account.theme; alignEnd: true; text: account.ask.account ? account.ask.account.email : "" }
    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: account.menuOpen = !account.menuOpen
    }
  }

  // The menu: the accounts, then Add account and Sign out. It opens as the
  // island morphs: from the photo's size it grows sideways, its height
  // trailing just behind, on the island's springs and pace (its motion
  // speed included), swinging a touch past as it grows; it closes the other
  // way round, height first. The answer grows with it (see menuReach).
  readonly property bool shown: menuOpen && ask.signedIn
  MotionSpring {
    id: menuWidth
    theme: account.theme
    pace: account.shown ? "morph" : "collapse"
    bounce: account.shown ? account.theme.morphBounce : 0
    target: 36
  }
  MotionSpring {
    id: menuHeight
    theme: account.theme
    pace: account.shown ? "morph" : "collapse"
    bounce: account.shown ? account.theme.morphBounce : 0
    target: 0
  }
  Timer {
    id: menuLag
    interval: account.theme.morphLag
    onTriggered: if (account.shown) menuHeight.target = menu.height; else menuWidth.target = 36
  }
  onShownChanged: {
    if (shown) menuWidth.target = menu.width
    else menuHeight.target = 0
    menuLag.restart()
  }
  // Open, it follows the menu's size (an account taken off).
  Connections {
    target: menu
    function onHeightChanged() { if (account.shown && !menuLag.running) menuHeight.target = menu.height }
  }
  ClippingRectangle {
    id: menuReveal
    z: 100
    // On whole pixels: the menu is drawn through layers (its clip, the
    // popover's shadow), and a fraction of a pixel blurs it.
    visible: height > 0
    x: Math.round(account.width - width)
    y: account.height + 6
    width: Math.max(1, Math.round(menuWidth.value))
    height: Math.max(0, Math.round(menuHeight.value))
    radius: 10
    color: "transparent"
    Popover {
      id: menu
      theme: account.theme
      // Open for as long as the shape shows, so it shrinks away with it
      // rather than fading out first.
      open: menuReveal.height > 0
      // Shown by menuReveal's growing shape rather than grown in place.
      scale: 1
      x: Math.round(menuReveal.width - width)
      width: 280
      height: menuColumn.implicitHeight + 12
      Column {
        id: menuColumn
        x: 6
        y: 6
        width: parent.width - 12
        // The accounts: two whole, then a scrolling list with half of the
        // third showing (so it reads as one that scrolls).
        Flickable {
          id: accountList
          readonly property int rowHeight: 48
          width: menuColumn.width
          height: Math.min(account.ask.accounts.length, 2.5) * rowHeight
          // An account taken off: the menu shrinks as the island does.
          Behavior on height { MotionAnimation { theme: account.theme; pace: "morph" } }
          contentHeight: account.ask.accounts.length * rowHeight
          clip: true
          interactive: contentHeight > height
          boundsBehavior: Flickable.StopAtBounds
          // Scrolled smoothly, kept from the answer behind it: each wheel or
          // touchpad move shifts where it's headed, and it glides there from
          // wherever it is (a move mid-glide carries on, not restarts). Drawn
          // on whole pixels (the menu is drawn through layers, which shimmer
          // at fractions).
          pixelAligned: true
          readonly property real maxY: Math.max(0, contentHeight - height)
          property real headed: 0
          NumberAnimation { id: listGlide; target: accountList; property: "contentY"; duration: 160; easing.type: Easing.OutCubic }
          WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: function(event) {
              event.accepted = true
              accountList.cancelFlick()
              var from = listGlide.running ? accountList.headed : accountList.contentY
              var by = event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y / 120 * 40
              accountList.headed = Math.max(0, Math.min(accountList.maxY, from - by))
              listGlide.stop()
              listGlide.from = accountList.contentY
              listGlide.to = accountList.headed
              listGlide.start()
            }
          }
          // A thin, quiet bar, shown while there's more.
          OverlayScrollbar {
            flickable: accountList
            parent: accountList
            theme: account.theme
            alwaysShown: true
            quiet: true
            restThickness: 3
            engagedThickness: 3
            restAlpha: 0.22
          }
          Column {
            id: accountRows
            width: accountList.width - (accountList.interactive ? 10 : 0)
            Repeater {
              // The one in use first.
              model: account.ask.account
                ? [account.ask.account].concat(account.ask.accounts.filter(function(a) { return a.index !== account.ask.account.index }))
                : account.ask.accounts
              delegate: Rectangle {
                id: row
                required property var modelData
                readonly property bool current: account.ask.account && account.ask.account.index === modelData.index
                // Remembered, its session ended: dimmed, a click signs in again.
                readonly property bool out: modelData.signedIn === false
                width: accountRows.width
                height: 48
                radius: 8
                color: rowHover.hovered ? account.theme.fill("strong") : "transparent"
                Behavior on color { MotionColorAnimation { theme: account.theme } }
                HoverHandler { id: rowHover }
                Avatar { id: rowAvatar; x: 8; anchors.verticalCenter: parent.verticalCenter; width: 30; height: 30; who: row.modelData; opacity: row.out ? 0.45 : 1 }
                // The one in use: a ring around its photo.
                Rectangle {
                  visible: row.current
                  anchors.centerIn: rowAvatar
                  width: rowAvatar.width + 6
                  height: width
                  radius: width / 2
                  color: "transparent"
                  border.width: 1.5
                  border.color: account.theme.text
                }
                Column {
                  x: 48
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width - 48 - 40
                  Text {
                    width: parent.width
                    text: row.modelData.name || row.modelData.email
                    elide: Text.ElideRight
                    color: account.theme.text
                    font.family: account.theme.textFontFamily
                    font.pixelSize: account.theme.size.body
                    font.weight: Font.Medium
                  }
                  Text {
                    width: parent.width
                    visible: !!row.modelData.name || row.out
                    text: row.out ? "Signed out · sign in again" : row.modelData.email
                    elide: Text.ElideRight
                    color: account.theme.secondary
                    font.family: account.theme.textFontFamily
                    font.pixelSize: account.theme.size.footnote
                  }
                }
                MouseArea {
                  id: rowMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    account.menuOpen = false
                    if (row.out) account.ask.signInAs(row.modelData.email)
                    else if (!row.current) account.ask.switchAccount(row.modelData.index)
                  }
                }
                // Off the island (the menu stays open, for another): shown
                // on the row's hover, as the island's icon buttons.
                IconButton {
                  answer: account.answer
                  anchors.right: parent.right
                  anchors.rightMargin: 8
                  anchors.verticalCenter: parent.verticalCenter
                  width: 28
                  height: 28
                  radius: 6
                  glyph: "󰍃"
                  label: "Remove from the island"
                  danger: true
                  opacity: rowHover.hovered ? 1 : 0
                  visible: opacity > 0
                  Behavior on opacity { MotionAnimation { theme: account.theme; pace: "quick"; curve: "fade" } }
                  onClicked: account.ask.removeAccount(row.modelData.email)
                }
              }
            }
          }
        }
        Rectangle { width: menuColumn.width; height: 1; color: account.theme.hairline }
        Repeater {
          model: [
            { glyph: "󰐕", label: "Add account", act: "add" },
            { glyph: "󰗽", label: "Sign out of all accounts", act: "out" }
          ]
          delegate: Rectangle {
            id: action
            required property var modelData
            width: menuColumn.width
            height: 36
            radius: 8
            color: actionMouse.containsMouse ? account.theme.fill("strong") : "transparent"
            Text {
              id: actionGlyph
              x: 14
              anchors.verticalCenter: parent.verticalCenter
              text: action.modelData.glyph
              color: account.theme.secondary
              font.family: account.theme.fontFamily
              font.pixelSize: account.theme.px(16)
            }
            Text {
              x: 48
              anchors.verticalCenter: parent.verticalCenter
              text: action.modelData.label
              color: account.theme.text
              font.family: account.theme.textFontFamily
              font.pixelSize: account.theme.size.body
            }
            MouseArea {
              id: actionMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                account.menuOpen = false
                if (action.modelData.act === "add") account.ask.signIn()
                else account.ask.signOut()
              }
            }
          }
        }
      }
    }
  }
}
