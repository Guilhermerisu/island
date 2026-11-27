import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import "../../../components"

// The answer's close: a hairline, then its sources at a glance (their icons
// stacked, and how many), which list them when clicked (see `opened`), and
// where the answer comes from.
Item {
  // The answer (see AnswerView).
  required property var answer
  // The list was opened: the answer scrolls to it.
  signal opened()
  id: sourcesFooter
  // Only under an answer, not a notice (see AnswerView's notice).
  // Under a finished answer (not a notice, nor one Google still writes);
  // under a quiz from the moment it's known (it's played as it comes).
  visible: !answer.notice && ((!answer.streaming && answer.written) || (!!answer.quizItem && answer.quizItem.visible))
  // Sources: the answer's source cards, else the sites it cites.
  readonly property var sites: {
    var seen = {}, out = []
    answer.sources.forEach(function(s) {
      var k = s.site || s.title
      if (k && !seen[k]) { seen[k] = 1; out.push({ name: k, title: s.title || "", icon: s.icon || "", url: s.link || s.href || "" }) }
    })
    if (!out.length) answer.blocks.forEach(function(b) {
      (b.cites || []).forEach(function(c) {
        var k = String(c.name || "").split(" \u00b7 ")[0]
        if (k && !seen[k]) { seen[k] = 1; out.push({ name: k, title: "", icon: c.icon || "", url: c.href || "" }) }
      })
    })
    return out
  }
  readonly property var icons: sites.filter(function(s) { return s.icon }).slice(0, 4)
  readonly property bool lit: footerHover.hovered || footerMouse.containsMouse
  // Clicked open: the sources listed under it.
  readonly property bool expanded: answer.sourcesOpen
  width: parent.width
  // The list opens and closes alike, slowly and evenly (easing in and out,
  // at the island's motion speed; see revealTime), the answer above moving
  // with it, its rows fading with it.
  readonly property real listHeight: 8 + sourceList.implicitHeight
  readonly property real openHeight: 1 + 14 + 30 + listHeight
  readonly property int revealTime: answer.host.theme.scaled(380)
  property real reveal: expanded ? listHeight : 0
  Behavior on reveal { NumberAnimation { duration: sourcesFooter.revealTime; easing.type: Easing.InOutCubic } }
  height: visible ? 1 + 14 + 30 + reveal : 0
  clip: reveal > 0
  Rectangle {
    width: parent.width
    height: 1
    color: answer.host.theme.hairline
  }
  // Where the answer comes from, on the right.
  Row {
    anchors.right: parent.right
    y: 15
    height: 30
    spacing: 6
    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: "\u2726"
      color: answer.host.theme.secondary
      font.pixelSize: answer.host.theme.size.callout
    }
    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: "Google AI Overview"
      color: answer.host.theme.secondary
      font.family: answer.host.theme.textFontFamily
      font.pixelSize: answer.host.theme.size.callout
      font.weight: Font.Medium
    }
  }
  Rectangle {
    visible: sourcesFooter.sites.length > 0
    y: 15
    width: footerRow.implicitWidth + 20
    height: 30
    radius: 15
    color: answer.host.theme.fill(sourcesFooter.lit ? "strong" : "subtle")
    Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
    Row {
      id: footerRow
      anchors.verticalCenter: parent.verticalCenter
      x: 10
      spacing: 8
      // The icons, overlapping, each on a ring of the card's colour.
      Item {
        width: sourcesFooter.icons.length ? 18 + (sourcesFooter.icons.length - 1) * 14 : 18
        height: 18
        anchors.verticalCenter: parent.verticalCenter
        Text {
          visible: !sourcesFooter.icons.length
          anchors.centerIn: parent
          text: "󰖟"
          color: answer.host.theme.secondary
          font.family: answer.host.theme.fontFamily
          font.pixelSize: answer.host.theme.px(15)
        }
        Repeater {
          model: sourcesFooter.icons
          // Each icon cut round, a little over the next.
          delegate: Item {
            required property var modelData
            required property int index
            x: index * 14
            z: sourcesFooter.icons.length - index
            width: 18
            height: 18
            ClippingRectangle {
              anchors.fill: parent
              radius: width / 2
              color: answer.host.theme.solid("raised")
              Picture {
                answer: sourcesFooter.answer
                anchors.fill: parent
                file: modelData.icon || ""
                sourceSize.width: 64
                sourceSize.height: 64
                mipmap: true
              }
            }
          }
        }
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: sourcesFooter.sites.length + (sourcesFooter.sites.length === 1 ? " source" : " sources")
        color: answer.host.theme.text
        font.family: answer.host.theme.textFontFamily
        font.pixelSize: answer.host.theme.size.callout
        font.weight: Font.Medium
      }
    }
    HoverHandler { id: footerHover; cursorShape: Qt.PointingHandCursor }
    MouseArea {
      id: footerMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        answer.sourcesOpen = !answer.sourcesOpen
        if (answer.sourcesOpen) sourcesFooter.opened()
      }
    }
  }
  // The sources, one row each (icon, site, page title); a row opens
  // its page in the browser.
  Column {
    id: sourceList
    visible: sourcesFooter.reveal > 0
    opacity: sourcesFooter.listHeight > 0 ? sourcesFooter.reveal / sourcesFooter.listHeight : 0
    y: 15 + 30 + 8
    width: parent.width
    spacing: 2
    Repeater {
      model: sourcesFooter.sites
      delegate: Rectangle {
        id: sourceRow
        required property var modelData
        readonly property bool lit: sourceRowHover.hovered || sourceRowMouse.containsMouse
        width: sourceList.width
        height: modelData.title ? 46 : 32
        radius: 8
        color: lit ? answer.host.theme.fill("subtle") : "transparent"
        Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
        ClippingRectangle {
          id: sourceIconBox
          x: 8
          anchors.verticalCenter: parent.verticalCenter
          width: 20
          height: 20
          radius: 10
          color: answer.host.theme.solid("raised")
          Picture {
            answer: sourcesFooter.answer
            visible: !!sourceRow.modelData.icon
            anchors.fill: parent
            file: sourceRow.modelData.icon || ""
            sourceSize.width: 28
            sourceSize.height: 28
          }
          Text {
            visible: !sourceRow.modelData.icon
            anchors.centerIn: parent
            text: "󰖟"
            color: answer.host.theme.secondary
            font.family: answer.host.theme.fontFamily
            font.pixelSize: answer.host.theme.px(13)
          }
        }
        Column {
          anchors.left: sourceIconBox.right
          anchors.leftMargin: 10
          anchors.right: parent.right
          anchors.rightMargin: 8
          anchors.verticalCenter: parent.verticalCenter
          spacing: 1
          Text {
            width: parent.width
            text: sourceRow.modelData.name
            elide: Text.ElideRight
            color: answer.host.theme.secondary
            font.family: answer.host.theme.textFontFamily
            font.pixelSize: answer.host.theme.size.subheadline
          }
          Text {
            visible: text !== ""
            width: parent.width
            text: sourceRow.modelData.title || ""
            elide: Text.ElideRight
            color: answer.host.theme.text
            font.family: answer.host.theme.textFontFamily
            font.pixelSize: answer.host.theme.size.callout
          }
        }
        HoverHandler { id: sourceRowHover; cursorShape: Qt.PointingHandCursor }
        MouseArea {
          id: sourceRowMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: answer.openUrl(sourceRow.modelData.url)
        }
      }
    }
  }
}
