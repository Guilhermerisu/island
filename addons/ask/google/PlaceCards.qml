import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../../components"

// Places (from Google Maps: shops, stations, restaurants): a card each, with
// its pictures (a strip of photos for a single place), name, rating, kind,
// address and Google's line about it, and its buttons: directions, website,
// and phone (copied: a computer can't call). A click opens it on Google Maps.
Column {
  // The answer (see AnswerView) and the block it draws (an answer's block
  // delegate: its modelData and kind).
  required property var answer
  required property var block
  visible: block.kind === "places"
  width: parent.width
  spacing: 8
  Repeater {
    model: block.kind === "places" ? (block.modelData.items || []) : []
    delegate: Rectangle {
      id: place
      required property var modelData
      property bool copied: false
      Timer { id: placeCopied; interval: 1400; onTriggered: place.copied = false }
      readonly property bool lit: placeHover.hovered || placeMouse.containsMouse
      width: parent.width
      // A place with a strip of photos (a single place): the strip on
      // top, as on Google's page; one picture sits beside its info.
      readonly property var photos: modelData.photos || []
      readonly property bool strip: photos.length > 1
      height: (strip ? placeStrip.height + 12 : 0) + placeRow.implicitHeight + 24
      radius: 12
      color: answer.host.theme.fill(lit ? "stronger" : "subtle")
      Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
      scale: placeMouse.pressed ? 0.99 : 1
      Behavior on scale { MotionAnimation { theme: answer.host.theme; pace: placeMouse.pressed ? "press" : "standard" } }
      // Under the buttons (declared before them), so a button's
      // click is the button's.
      HoverHandler { id: placeHover; cursorShape: Qt.PointingHandCursor }
      MouseArea {
        id: placeMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: answer.openUrl(place.modelData.directions)
      }
      Item {
        id: placeStrip
        visible: place.strip
        x: 12
        y: 12
        width: parent.width - 24
        readonly property real tileWidth: (width - 3 * 4) / 3.3
        height: visible ? Math.round(tileWidth * 0.75) : 0
        ClippingRectangle {
          width: Math.min(parent.width, place.photos.length * (placeStrip.tileWidth + 4) - 4)
          height: parent.height
          radius: 10
          color: "transparent"
          ListView {
            id: placePhotos
            anchors.fill: parent
            orientation: ListView.Horizontal
            spacing: 4
            interactive: false
            model: place.photos
            readonly property real maxX: Math.max(0, contentWidth - width)
            readonly property real step: placeStrip.tileWidth + spacing
            NumberAnimation { id: placeGlider; target: placePhotos; property: "contentX"; duration: 260; easing.type: Easing.OutCubic }
            function glide(to) {
              placeGlider.stop()
              placeGlider.to = Math.max(0, Math.min(maxX, to))
              placeGlider.start()
            }
            delegate: Item {
              required property var modelData
              width: placeStrip.tileWidth
              height: placePhotos.height
              Image {
                anchors.fill: parent
                source: modelData.src ? "file://" + modelData.src : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                sourceSize.width: Math.round(parent.width * 2)
                sourceSize.height: Math.round(parent.height * 2)
              }
              // A video's length, as on the page.
              Rectangle {
                visible: !!modelData.duration
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: 6
                width: videoLabel.implicitWidth + 14
                height: 20
                radius: 10
                color: Qt.rgba(0, 0, 0, 0.6)
                Text {
                  id: videoLabel
                  anchors.centerIn: parent
                  text: "\u25b6 " + (modelData.duration || "")
                  color: "#ffffff"
                  font.family: answer.host.theme.textFontFamily
                  font.pixelSize: answer.host.theme.size.footnote
                  font.weight: Font.Medium
                }
              }
            }
          }
        }
        Repeater {
          model: [-1, 1]
          delegate: Rectangle {
            id: placeArrow
            required property int modelData
            readonly property bool more: modelData < 0 ? placePhotos.contentX > 1 : placePhotos.contentX < placePhotos.maxX - 1
            z: 2
            width: 28
            height: 28
            radius: 14
            x: modelData < 0 ? 6 : Math.min(placeStrip.width, place.photos.length * (placeStrip.tileWidth + 4) - 4) - width - 6
            anchors.verticalCenter: parent.verticalCenter
            color: placeArrowMouse.containsMouse ? answer.host.theme.solid("stronger") : answer.host.theme.solid("raised")
            Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
            opacity: more ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { MotionAnimation { theme: answer.host.theme; pace: "quick"; curve: "fade" } }
            Chevron {
              anchors.centerIn: parent
              anchors.horizontalCenterOffset: placeArrow.modelData < 0 ? -1 : 1
              theme: answer.host.theme
              angle: placeArrow.modelData < 0 ? 180 : 0
              color: answer.host.theme.text
              pixelSize: answer.host.theme.px(15)
            }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            MouseArea {
              id: placeArrowMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                var from = placeGlider.running ? placeGlider.to : placePhotos.contentX
                placePhotos.glide(Math.round(from / placePhotos.step) * placePhotos.step + placeArrow.modelData * placePhotos.step)
              }
            }
          }
        }
      }
      Row {
        id: placeRow
        x: 12
        y: place.strip ? placeStrip.y + placeStrip.height + 12 : 12
        width: parent.width - 24
        spacing: 12
        ClippingRectangle {
          visible: !!place.modelData.img && !place.strip
          width: visible ? 72 : 0
          height: 72
          radius: 8
          color: answer.host.theme.fill("subtle")
          Image {
            anchors.fill: parent
            source: place.modelData.img ? "file://" + place.modelData.img : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            sourceSize.width: 144
            sourceSize.height: 144
          }
        }
        Column {
          width: placeRow.width - (place.modelData.img && !place.strip ? 84 : 0)
          spacing: 3
          Text {
            width: parent.width
            text: place.modelData.name
            elide: Text.ElideRight
            color: answer.host.theme.text
            font.family: answer.host.theme.textFontFamily
            font.pixelSize: answer.host.theme.size.body
            font.weight: Font.DemiBold
          }
          Text {
            width: parent.width
            visible: text !== ""
            text: [place.modelData.rating ? "\u2605 " + place.modelData.rating + (place.modelData.reviews ? " (" + place.modelData.reviews + ")" : "") : "",
              place.modelData.category].filter(function(x) { return x }).join("  \u00b7  ")
            elide: Text.ElideRight
            color: answer.host.theme.secondary
            font.family: answer.host.theme.textFontFamily
            font.pixelSize: answer.host.theme.size.callout
          }
          Text {
            width: parent.width
            visible: text !== ""
            text: place.modelData.info || ""
            elide: Text.ElideRight
            color: answer.host.theme.secondary
            font.family: answer.host.theme.textFontFamily
            font.pixelSize: answer.host.theme.size.callout
          }
          Text {
            width: parent.width
            visible: text !== ""
            topPadding: 2
            text: place.modelData.note || ""
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: answer.host.theme.text
            font.family: answer.host.theme.textFontFamily
            font.pixelSize: answer.host.theme.size.callout
          }
          Flow {
            width: parent.width
            topPadding: 6
            spacing: 6
            Repeater {
              model: [
                { label: "Directions", url: place.modelData.directions || "" },
                { label: "Website", url: place.modelData.site || "" },
                { label: place.modelData.phoneLabel || place.modelData.phone || "", phone: place.modelData.phone || "" }
              ].filter(function(b) { return b.label && (b.url || b.phone) })
              delegate: Rectangle {
                id: placeButton
                required property var modelData
                readonly property bool lit: placeButtonHover.hovered || placeButtonMouse.containsMouse
                width: placeButtonLabel.implicitWidth + 24
                height: 26
                radius: 13
                color: answer.host.theme.fill(lit ? "stronger" : "strong")
                Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
                scale: placeButtonMouse.pressed ? 0.95 : 1
                Behavior on scale { MotionAnimation { theme: answer.host.theme; pace: placeButtonMouse.pressed ? "press" : "standard" } }
                Text {
                  id: placeButtonLabel
                  anchors.centerIn: parent
                  text: placeButton.modelData.phone && place.copied ? "Copied" : placeButton.modelData.label
                  color: answer.host.theme.text
                  font.family: answer.host.theme.textFontFamily
                  font.pixelSize: answer.host.theme.size.subheadline
                  font.weight: Font.Medium
                }
                HoverHandler { id: placeButtonHover; cursorShape: Qt.PointingHandCursor }
                MouseArea {
                  id: placeButtonMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    if (placeButton.modelData.phone) {
                      answer.copyText(placeButton.modelData.phone)
                      place.copied = true
                      placeCopied.restart()
                    } else {
                      answer.openUrl(placeButton.modelData.url)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
