import QtQuick
import Quickshell.Io
import Quickshell.Widgets

// Search row shared by the switchers and list views, styled like the one in
// Settings' sidebar: a rounded grey field with a magnifier glyph and a text
// input with a placeholder. Keys the input doesn't use itself (arrows,
// Enter, Esc, …) are handed to `keyPressed` for the owner to act on.
Rectangle {
  id: field
  required property var host
  property string placeholder: "Search"
  readonly property alias text: input.text
  signal keyPressed(var event)
  // Takes pictures too: Ctrl+V with one in the clipboard adds it to the
  // island's searchImages (10 at most), shown in the field's end, each with
  // an × to take it out.
  property bool takesImages: false
  readonly property var images: takesImages ? host.searchImages || [] : []
  Process {
    id: picturePaste
    // (Those over an hour old go first: the folder is in memory, and
    // nothing else clears it before a reboot.)
    command: ["sh", "-c", 'd="${XDG_RUNTIME_DIR:-/tmp}/island-images"; mkdir -p "$d"; find "$d" -type f -mmin +60 -delete; '
      + 't=$(wl-paste --list-types 2>/dev/null | grep -m1 "^image/"); [ -n "$t" ] || exit 1; '
      + 'f="$d/$(date +%s%N).${t#image/}"; wl-paste -n -t "$t" > "$f" && [ -s "$f" ] && echo "$f"']
    stdout: StdioCollector {
      onStreamFinished: {
        var path = String(text || "").trim()
        if (path && field.host.searchImages.length < 10) field.host.searchImages = field.host.searchImages.concat([path])
      }
    }
  }

  function clear() { input.text = "" }
  function focusInput() { input.forceActiveFocus() }

  // Taller with pictures in: their row on top, the words under it. The row
  // sized at the island's scale, ten thumbnails filling it edge to edge
  // (the same margin both sides).
  readonly property real picturePad: host.theme.px(10)
  readonly property real pictureGap: host.theme.px(6)
  readonly property real pictureSize: Math.floor((width - 2 * picturePad - 9 * pictureGap) / 10)
  readonly property real pictureTop: 36 + host.theme.px(6)
  height: 36 + (pictures.shown ? pictureTop - 36 + pictureSize + picturePad : 0)
  Behavior on height { NumberAnimation { duration: field.host.theme.motionDuration("standard"); easing.type: Easing.OutCubic } }
  radius: 10
  color: host.theme.card

  Text {
    id: icon
    anchors.left: parent.left
    anchors.leftMargin: 12
    anchors.verticalCenter: input.verticalCenter
    text: "󰍉"
    color: field.host.theme.placeholder
    font.family: field.host.theme.fontFamily
    font.pixelSize: field.host.theme.px(15)
  }
  TextInput {
    id: input
    anchors.left: icon.right
    anchors.leftMargin: 8
    anchors.right: parent.right
    anchors.rightMargin: 12
    // The words' line: the field's top 36px (the pictures under it).
    anchors.top: parent.top
    height: 36
    verticalAlignment: TextInput.AlignVCenter
    color: field.host.theme.text
    selectionColor: field.host.theme.accentFill("ring")
    selectedTextColor: field.host.theme.text
    font.family: field.host.theme.textFontFamily
    font.letterSpacing: field.host.theme.tracking(field.host.theme.textFontFamily, field.host.theme.px(14))
    font.pixelSize: field.host.theme.px(14)
    clip: true
    Keys.onPressed: function(event) {
      // (A picture pasted: taken alongside; the text paste goes on as ever.)
      if (field.takesImages && (event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V && !picturePaste.running)
        picturePaste.running = true
      field.keyPressed(event)
    }
    // Starts clear of the caret (1 px wide at the text's start) so the
    // caret doesn't sit on the first letter.
    Text {
      anchors.fill: parent
      anchors.leftMargin: 3
      verticalAlignment: Text.AlignVCenter
      visible: input.text === ""
      text: field.placeholder
      color: field.host.theme.placeholder
      font: input.font
      elide: Text.ElideRight
    }
  }

  // The pictures pasted in, attached: a row of thumbnails over the words,
  // each fading and growing in as it's added, out as it's taken away (the
  // others sliding over); the row itself fades with the first and last.
  ListModel { id: attached }
  function syncAttached() {
    for (var i = attached.count - 1; i >= 0; i--)
      if (images.indexOf(attached.get(i).path) < 0) attached.remove(i)
    for (var j = 0; j < images.length; j++) {
      var found = false
      for (var k = 0; k < attached.count; k++) if (attached.get(k).path === images[j]) found = true
      if (!found) attached.append({ path: images[j] })
    }
  }
  onImagesChanged: syncAttached()
  Component.onCompleted: syncAttached()
  ListView {
    id: pictures
    readonly property bool shown: field.images.length > 0
    visible: opacity > 0.01
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: field.host.theme.motionDuration("standard"); easing.type: Easing.OutCubic } }
    x: field.picturePad
    y: field.pictureTop
    width: parent.width - 2 * field.picturePad
    height: field.pictureSize
    orientation: ListView.Horizontal
    interactive: false
    spacing: field.pictureGap
    model: attached
    add: Transition {
      ParallelAnimation {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: field.host.theme.motionDuration("standard"); easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: 0.7; to: 1; duration: field.host.theme.motionDuration("standard"); easing.type: Easing.OutCubic }
      }
    }
    remove: Transition {
      ParallelAnimation {
        NumberAnimation { property: "opacity"; to: 0; duration: field.host.theme.motionDuration("quick"); easing.type: Easing.InCubic }
        NumberAnimation { property: "scale"; to: 0.7; duration: field.host.theme.motionDuration("quick"); easing.type: Easing.InCubic }
      }
    }
    displaced: Transition { NumberAnimation { property: "x"; duration: field.host.theme.motionDuration("standard"); easing.type: Easing.OutCubic } }
    delegate: ClippingRectangle {
      id: picture
      required property string path
      required property int index
      width: field.pictureSize
      height: field.pictureSize
      radius: field.host.theme.px(8)
      color: field.host.theme.fill("raised")
      Image {
        anchors.fill: parent
        source: "file://" + picture.path
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: Math.round(field.pictureSize * 2)
        sourceSize.height: Math.round(field.pictureSize * 2)
        asynchronous: true
      }
      // Under the pointer: dimmed whole, a bin over it; a click takes it out.
      Rectangle {
        anchors.fill: parent
        color: field.host.theme.withAlpha(field.host.theme.background, 0.6)
        opacity: pictureHover.hovered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: field.host.theme.motionDuration("quick") } }
        Text {
          anchors.centerIn: parent
          text: "󰆴"
          color: field.host.theme.text
          font.family: field.host.theme.fontFamily
          font.pixelSize: Math.round(field.pictureSize * 0.42)
        }
      }
      HoverHandler { id: pictureHover; cursorShape: Qt.PointingHandCursor }
      TapHandler {
        onTapped: {
          var next = field.host.searchImages.slice()
          next.splice(next.indexOf(picture.path), 1)
          field.host.searchImages = next
        }
      }
    }
  }
}
