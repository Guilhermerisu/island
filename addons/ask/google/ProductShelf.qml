import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../../components"

// A shopping carousel, as on Google's page: a card per product (picture,
// name, price, store, Google's line about it), three and a bit across, moved
// by arrows on its edges; a card opens Google's panel for the product.
Item {
  // The answer (see AnswerView) and the block it draws (an answer's block
  // delegate: its modelData and kind).
  required property var answer
  required property var block
  id: shelf
  visible: block.kind === "products"
  width: parent.width
  readonly property var items: block.kind === "products" ? (block.modelData.items || []) : []
  readonly property real tileWidth: (width - 3 * 10) / 3.3
  readonly property bool notes: items.some(function(i) { return !!i.note })
  height: visible ? Math.round(tileWidth * 0.75) + (notes ? 124 : 90) : 0
  ListView {
    id: shelfList
    anchors.fill: parent
    orientation: ListView.Horizontal
    spacing: 10
    clip: true
    interactive: false
    model: shelf.items
    readonly property real maxX: Math.max(0, contentWidth - width)
    readonly property real step: shelf.tileWidth + spacing
    function glide(to) {
      shelfGlider.stop()
      shelfGlider.to = Math.max(0, Math.min(maxX, to))
      shelfGlider.start()
    }
    NumberAnimation { id: shelfGlider; target: shelfList; property: "contentX"; duration: 260; easing.type: Easing.OutCubic }
    delegate: Rectangle {
      id: product
      required property var modelData
      readonly property bool lit: productHover.hovered || productMouse.containsMouse
      width: shelf.tileWidth
      height: shelfList.height
      // The tile's own card, in the theme's greys (a see-through
      // tint of its text colour, so it reads on any background),
      // a step stronger under the pointer.
      radius: 12
      color: answer.host.theme.fill(lit ? "stronger" : "subtle")
      Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
      scale: productMouse.pressed ? 0.98 : 1
      Behavior on scale { MotionAnimation { theme: answer.host.theme; pace: productMouse.pressed ? "press" : "standard" } }
      // The product's picture, its corners rounded.
      ClippingRectangle {
        id: productPicture
        x: 8
        y: 8
        width: parent.width - 16
        height: Math.round(shelf.tileWidth * 0.75) - 16
        radius: 8
        color: answer.host.theme.fill("subtle")
        Image {
          anchors.fill: parent
          source: product.modelData.img ? "file://" + product.modelData.img : ""
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          smooth: true
          sourceSize.width: Math.round(productPicture.width * 2)
          sourceSize.height: Math.round(productPicture.height * 2)
        }
      }
      Column {
        anchors.top: productPicture.bottom
        anchors.topMargin: 8
        x: 10
        width: parent.width - 20
        spacing: 2
        Text {
          width: parent.width
          text: product.modelData.title
          wrapMode: Text.Wrap
          maximumLineCount: 2
          elide: Text.ElideRight
          color: answer.host.theme.text
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.callout
        }
        Text {
          visible: text !== ""
          width: parent.width
          text: product.modelData.price || ""
          elide: Text.ElideRight
          color: answer.host.theme.text
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.callout
          font.weight: Font.DemiBold
        }
        Text {
          visible: text !== ""
          width: parent.width
          text: product.modelData.store || ""
          elide: Text.ElideRight
          color: answer.host.theme.secondary
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.footnote
        }
        // Google's line about it.
        Text {
          visible: text !== ""
          width: parent.width
          topPadding: 2
          text: product.modelData.note || ""
          wrapMode: Text.Wrap
          maximumLineCount: 2
          elide: Text.ElideRight
          color: answer.host.theme.secondary
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.footnote
        }
      }
      HoverHandler {
        id: productHover
        cursorShape: Qt.PointingHandCursor
      }
      MouseArea {
        id: productMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        // Google's panel for it: its stores, prices and links.
        onClicked: answer.openUrl(product.modelData.href)
      }
    }
  }
  // Arrows on the pictures' edges, as the photo carousel's.
  Repeater {
    model: [-1, 1]
    delegate: Rectangle {
      id: shelfArrow
      required property int modelData
      readonly property bool more: modelData < 0 ? shelfList.contentX > 1 : shelfList.contentX < shelfList.maxX - 1
      z: 2
      width: 28
      height: 28
      radius: 14
      x: modelData < 0 ? -width / 2 : shelf.width - width / 2
      y: Math.round(shelf.height / 2 - height / 2)
      color: shelfArrowMouse.containsMouse ? answer.host.theme.solid("stronger") : answer.host.theme.solid("raised")
      Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
      scale: shelfArrowMouse.pressed ? 0.92 : 1
      Behavior on scale { MotionAnimation { theme: answer.host.theme; pace: shelfArrowMouse.pressed ? "press" : "standard" } }
      opacity: more ? 1 : 0
      visible: opacity > 0.01
      Behavior on opacity { MotionAnimation { theme: answer.host.theme; pace: "quick"; curve: "fade" } }
      Chevron {
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: shelfArrow.modelData < 0 ? -1 : 1
        theme: answer.host.theme
        angle: shelfArrow.modelData < 0 ? 180 : 0
        color: answer.host.theme.text
        pixelSize: answer.host.theme.px(15)
      }
      MouseArea {
        id: shelfArrowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          var from = shelfGlider.running ? shelfGlider.to : shelfList.contentX
          shelfList.glide(Math.round(from / shelfList.step) * shelfList.step + shelfArrow.modelData * shelfList.step)
        }
      }
    }
  }
}
