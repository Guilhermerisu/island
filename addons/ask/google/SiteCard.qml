import QtQuick
import "../../../components"

// A site's card (a name asked, see overview.js siteCards), as Google shows
// it: the site's icon, name and address, its title as a link, its snippet;
// then its sitelinks, two across, each its title and its line. Each opens
// in the browser.
Rectangle {
  id: card
  required property var answer
  required property var block
  readonly property var theme: answer.host.theme
  readonly property var site: block.modelData
  readonly property var sublinks: site.sublinks || []
  height: body.implicitHeight + 28
  radius: 16
  color: theme.fill("raised")

  Column {
    id: body
    x: 16
    y: 14
    width: parent.width - 32
    spacing: 8
    // The site: its icon, name and address; its title and snippet. The
    // whole of it opens the site.
    Item {
      width: parent.width
      height: head.implicitHeight
      Column {
        id: head
        width: parent.width
        spacing: 4
        Row {
          spacing: 10
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 28
            height: 28
            radius: 14
            color: card.theme.fill("strong")
            Picture {
              anchors.centerIn: parent
              answer: card.answer
              width: 18
              height: 18
              file: card.site.icon || ""
              fillMode: Image.PreserveAspectFit
              sourceSize.width: 36
            }
          }
          Column {
            anchors.verticalCenter: parent.verticalCenter
            Text {
              text: card.site.site || ""
              color: card.theme.text
              font.family: card.theme.textFontFamily
              font.pixelSize: card.theme.size.callout
            }
            Text {
              text: card.site.url || ""
              color: card.theme.secondary
              font.family: card.theme.textFontFamily
              font.pixelSize: card.theme.size.footnote
            }
          }
        }
        Text {
          width: parent.width
          topPadding: 4
          text: card.site.title || ""
          // (Google's link blue, for the island's light or dark.)
          color: card.theme.isLight ? "#1a0dab" : "#8ab4f8"
          font.family: card.theme.textFontFamily
          font.pixelSize: card.theme.size.title3
          font.underline: siteHover.hovered
          wrapMode: Text.Wrap
        }
        Text {
          width: parent.width
          visible: text !== ""
          text: card.site.snippet || ""
          color: card.theme.secondary
          font.family: card.theme.textFontFamily
          font.pixelSize: card.theme.size.callout
          wrapMode: Text.Wrap
          maximumLineCount: 3
          elide: Text.ElideRight
        }
      }
      HoverHandler { id: siteHover; cursorShape: Qt.PointingHandCursor }
      TapHandler { onTapped: card.answer.openUrl(card.site.href) }
    }
    // Its sitelinks, two across.
    Grid {
      visible: card.sublinks.length > 0
      width: parent.width
      columns: 2
      columnSpacing: 8
      rowSpacing: 8
      Repeater {
        model: card.sublinks
        delegate: Rectangle {
          id: sub
          required property var modelData
          width: (body.width - 8) / 2
          height: 64
          radius: 10
          color: card.theme.fill(subHover.hovered ? "strong" : "subtle")
          Behavior on color { MotionColorAnimation { theme: card.theme } }
          Column {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 2
            Text {
              width: parent.width
              text: sub.modelData.title
              color: card.theme.text
              font.family: card.theme.textFontFamily
              font.pixelSize: card.theme.size.callout
              font.weight: Font.Medium
              elide: Text.ElideRight
            }
            Text {
              width: parent.width
              text: sub.modelData.snippet || ""
              color: card.theme.secondary
              font.family: card.theme.textFontFamily
              font.pixelSize: card.theme.size.footnote
              wrapMode: Text.Wrap
              maximumLineCount: 2
              elide: Text.ElideRight
            }
          }
          HoverHandler { id: subHover; cursorShape: Qt.PointingHandCursor }
          TapHandler { onTapped: card.answer.openUrl(sub.modelData.href) }
        }
      }
    }
  }
}
