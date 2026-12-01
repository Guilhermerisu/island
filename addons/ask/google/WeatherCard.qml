import QtQuick
import QtQuick.Shapes
import Quickshell.Widgets
import "../../../components"

// Google's weather card (see overview.js weatherRoots), as on its page: the
// conditions now, or a picked day's (the place, the temperature large with
// its icon, a day's low after it, what it's like and how it feels), the
// coming hours in a row to page through (each one's chance of rain, its
// icon and temperature), Google's scene at the card's foot; under it the
// week's days, the one shown marked, and Google's credit. A day pressed is
// pressed on Google's page (see AnswerView's press), its hours read anew.
Column {
  id: weather
  required property var answer
  required property var block
  readonly property var theme: answer.host.theme
  readonly property var info: block.modelData
  readonly property int turn: info.turn || 0
  readonly property int index: info.nth || 0
  // A day pressed and its hours not read yet.
  readonly property bool waiting: answer.redrawing === "weather:" + turn + ":" + index
  readonly property bool live: answer.pageLive
  // Google's blue, for the chance of rain and the day shown.
  readonly property color blue: theme.isLight ? "#1a73e8" : "#8ab4f8"
  spacing: 12

  // A row paged by arrows at its ends, as the photo carousel is: an item
  // further each click, shown only when there's more that way.
  component Strip: Item {
    id: strip
    property alias model: items.model
    property alias delegate: items.delegate
    property real itemWidth: 62
    property real gap: 0
    // Its arrows beside it, not over its items (the hours' row).
    property bool arrowsOutside: false
    // (Its items all laid out, so its width is exact: a list view's is
    // guessed from the items it has made, and paged past its end.)
    Flickable {
      id: row
      anchors.fill: parent
      contentWidth: itemRow.width
      contentHeight: height
      clip: true
      interactive: false
      Row {
        id: itemRow
        height: row.height
        spacing: strip.gap
        Repeater { id: items }
      }
      readonly property real maxX: Math.max(0, contentWidth - width)
      readonly property real step: strip.itemWidth + strip.gap
      function glide(to) {
        glider.stop()
        glider.to = Math.max(0, Math.min(maxX, to))
        glider.start()
      }
      MotionAnimation { id: glider; target: row; property: "contentX"; theme: weather.theme; pace: "morph"; curve: "morph" }
    }
    // (Back to its start when it's read anew: another day's hours.)
    Connections {
      target: items
      function onModelChanged() { glider.stop(); row.contentX = 0 }
    }
    Repeater {
      model: [-1, 1]
      delegate: Rectangle {
        id: arrow
        required property int modelData
        readonly property bool more: modelData < 0 ? row.contentX > 1 : row.contentX < row.maxX - 1
        z: 2
        width: 28
        height: 28
        radius: 14
        x: strip.arrowsOutside ? (modelData < 0 ? -width - 8 : strip.width + 8) : (modelData < 0 ? -6 : strip.width - width + 6)
        anchors.verticalCenter: parent.verticalCenter
        color: arrowMouse.containsMouse ? weather.theme.solid("stronger") : weather.theme.solid("raised")
        border.width: 1
        border.color: weather.theme.fill("strong")
        Behavior on color { MotionColorAnimation { theme: weather.theme } }
        scale: arrowMouse.pressed ? 0.92 : 1
        Behavior on scale { MotionAnimation { theme: weather.theme; pace: arrowMouse.pressed ? "press" : "standard" } }
        opacity: more ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { MotionAnimation { theme: weather.theme; pace: "quick"; curve: "fade" } }
        Chevron {
          anchors.centerIn: parent
          anchors.horizontalCenterOffset: arrow.modelData < 0 ? -1 : 1
          theme: weather.theme
          angle: arrow.modelData < 0 ? 180 : 0
          color: weather.theme.text
          pixelSize: weather.theme.px(15)
        }
        MouseArea {
          id: arrowMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            var from = glider.running ? glider.to : row.contentX
            // A few items further, snapped to an item's edge.
            var by = Math.max(1, Math.floor(row.width / row.step) - 1) * row.step
            row.glide(Math.round(from / row.step) * row.step + arrow.modelData * by)
          }
        }
      }
    }
  }

  // A weather icon, a cloud breathing in its place till it's in.
  component WeatherIcon: Item {
    id: icon
    property real size: 28
    property string file: ""
    width: size
    height: size
    Shape {
      anchors.centerIn: parent
      width: icon.size
      height: icon.size * 0.62
      visible: opacity > 0.01
      opacity: picture.ready || !icon.file ? 0 : 1
      Behavior on opacity { MotionAnimation { theme: weather.theme; pace: "standard"; curve: "fade" } }
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        strokeWidth: -1
        fillColor: weather.theme.fill("strong")
        scale: Qt.size(icon.size / 28, icon.size / 28)
        PathSvg { path: "M 7 17 A 5 5 0 0 1 7.6 7.1 A 7 7 0 0 1 20.6 5.6 A 5.6 5.6 0 0 1 21.5 17 Z" }
      }
      SequentialAnimation on scale {
        running: !picture.ready && !!icon.file && weather.answer.active
        loops: Animation.Infinite
        NumberAnimation { from: 1; to: 0.88; duration: 750; easing.type: Easing.InOutSine }
        NumberAnimation { from: 0.88; to: 1; duration: 750; easing.type: Easing.InOutSine }
      }
    }
    Picture {
      id: picture
      anchors.fill: parent
      answer: weather.answer
      placeholder: false
      file: icon.file
      fillMode: Image.PreserveAspectFit
      sourceSize.width: icon.size * 2
    }
  }

  // The card: now, the hours, the scene.
  ClippingRectangle {
    width: parent.width
    height: cardBody.implicitHeight
    radius: 16
    color: weather.theme.fill("raised")
    opacity: weather.waiting ? 0.55 : 1
    Behavior on opacity { MotionAnimation { theme: weather.theme; pace: "standard"; curve: "fade" } }
    Column {
      id: cardBody
      width: parent.width
      // The hours' row between its arrows (just room for them at its
      // sides), whole hours filling it, each about 62 wide; what's above it
      // lined up with them, from the first hour's icon to the last one's.
      readonly property real rowX: 46
      readonly property real rowWidth: width - 2 * rowX
      readonly property int hours: Math.max(1, Math.round(rowWidth / 62))
      readonly property real hourWidth: rowWidth / hours
      readonly property real inset: (hourWidth - 28) / 2
      Item { width: 1; height: 18 }
      // "Now · São Paulo".
      Text {
        x: cardBody.rowX + cardBody.inset
        width: cardBody.rowWidth - 2 * cardBody.inset
        text: [weather.info.label, weather.info.place].filter(function(x) { return x }).join(" · ")
        color: weather.theme.text
        font.family: weather.theme.textFontFamily
        font.pixelSize: weather.theme.size.body
        font.weight: Font.Medium
        elide: Text.ElideRight
      }
      // The temperature large, its icon beside it; what it's like and how
      // it feels at the right.
      Item {
        x: cardBody.rowX + cardBody.inset
        width: cardBody.rowWidth - 2 * cardBody.inset
        height: Math.max(nowRow.height, said.height) + 8
        Row {
          id: nowRow
          anchors.verticalCenter: parent.verticalCenter
          spacing: 10
          Text {
            id: tempText
            anchors.verticalCenter: parent.verticalCenter
            text: weather.info.temp || ""
            color: weather.theme.text
            font.family: weather.theme.textFontFamily
            font.pixelSize: weather.theme.px(48)
            font.weight: Font.Normal
          }
          // (A day picked: its low after its high.)
          Text {
            visible: !!weather.info.low
            anchors.baseline: tempText.baseline
            text: "/" + (weather.info.low || "")
            color: weather.theme.secondary
            font.family: weather.theme.textFontFamily
            font.pixelSize: weather.theme.size.title2
          }
          WeatherIcon {
            anchors.verticalCenter: parent.verticalCenter
            size: 40
            file: weather.info.icon || ""
          }
        }
        Column {
          id: said
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(parent.width - nowRow.width - 16, Math.max(conditionText.implicitWidth, feelsText.implicitWidth))
          spacing: 2
          Text {
            id: conditionText
            width: parent.width
            horizontalAlignment: Text.AlignRight
            text: weather.info.condition || ""
            color: weather.theme.text
            font.family: weather.theme.textFontFamily
            font.pixelSize: weather.theme.size.body
            elide: Text.ElideRight
          }
          Text {
            id: feelsText
            width: parent.width
            horizontalAlignment: Text.AlignRight
            text: weather.info.feels || ""
            color: weather.theme.secondary
            font.family: weather.theme.textFontFamily
            font.pixelSize: weather.theme.size.callout
            elide: Text.ElideRight
          }
        }
      }
      // The coming hours: when, the chance of rain (when there is one), the
      // icon, the temperature.
      // (A little room between now and the hours.)
      Item { width: 1; height: 10 }
      Strip {
        x: cardBody.rowX
        width: cardBody.rowWidth
        height: 104
        itemWidth: cardBody.hourWidth
        arrowsOutside: true
        model: weather.info.hours || []
        delegate: Column {
          id: hour
          required property var modelData
          width: cardBody.hourWidth
          spacing: 4
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: hour.modelData.time
            color: weather.theme.secondary
            font.family: weather.theme.textFontFamily
            font.pixelSize: weather.theme.size.callout
          }
          Text {
            width: parent.width
            height: weather.theme.size.footnote + 4
            horizontalAlignment: Text.AlignHCenter
            text: hour.modelData.rain || ""
            color: weather.blue
            font.family: weather.theme.textFontFamily
            font.pixelSize: weather.theme.size.footnote
          }
          WeatherIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            size: 28
            file: hour.modelData.icon || ""
          }
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: hour.modelData.temp
            color: weather.theme.text
            font.family: weather.theme.textFontFamily
            font.pixelSize: weather.theme.size.body
            font.weight: Font.Medium
          }
        }
      }
      Item { width: 1; height: weather.info.scene ? 4 : 14 }
      // Google's scene for the weather, at the card's foot.
      // (Another day's scene: the one shown stays till the new one's
      // loaded, then gives way to it, never a gap between.)
      Item {
        visible: !!weather.info.scene
        width: parent.width
        height: visible ? Math.round(width * 107 / 652) : 0
        Picture {
          anchors.fill: parent
          answer: weather.answer
          file: scene.status === Image.Ready ? "" : weather.info.scene || ""
          visible: scene.status !== Image.Ready
        }
        Image {
          id: scene
          anchors.fill: parent
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          sourceSize.width: Math.round(width * 2)
        }
        Image {
          id: nextScene
          visible: false
          asynchronous: true
          sourceSize.width: Math.round(parent.width * 2)
          source: (weather.info.scene || "").charAt(0) === "/" ? "file://" + weather.info.scene : ""
          onStatusChanged: if (status === Image.Ready) scene.source = source
        }
      }
    }
    ThinkingDots { anchors.centerIn: parent; visible: weather.waiting; running: visible }
  }

  // The week's days (Google gives ten), all across the card's width, the
  // one shown marked; another pressed on Google's page, its hours read
  // anew.
  Row {
    id: daysRow
    readonly property int count: Math.max(1, (weather.info.days || []).length)
    width: parent.width
    height: 86
    spacing: 6
    Repeater {
      model: weather.info.days || []
      delegate: Rectangle {
        id: day
        required property var modelData
        required property int index
        readonly property bool pressable: weather.live && !day.modelData.on && !weather.waiting
        width: (daysRow.width - daysRow.spacing * (daysRow.count - 1)) / daysRow.count
        height: 86
        radius: 12
        color: dayMouse.containsMouse && pressable ? weather.theme.fill("strong") : weather.theme.fill("raised")
        Behavior on color { MotionColorAnimation { theme: weather.theme } }
        border.width: day.modelData.on ? 1.5 : 0
        border.color: weather.blue
        Column {
          anchors.centerIn: parent
          spacing: 4
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: day.modelData.day
            color: weather.theme.text
            font.family: weather.theme.textFontFamily
            font.pixelSize: weather.theme.size.callout
            font.weight: Font.Medium
          }
          WeatherIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            size: 24
            file: day.modelData.icon || ""
          }
          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: day.modelData.high + "/" + day.modelData.low
            color: weather.theme.secondary
            font.family: weather.theme.textFontFamily
            font.pixelSize: weather.theme.size.footnote
          }
        }
        MouseArea {
          id: dayMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: day.pressable ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: if (day.pressable) weather.answer.press("weather", weather.turn, weather.index, "day", day.index)
        }
        Tooltip { theme: weather.theme; text: day.modelData.condition }
      }
    }
  }

  // Google's credit, linked.
  Text {
    visible: !!weather.info.source
    text: weather.info.source ? weather.info.source.name : ""
    color: creditMouse.containsMouse ? weather.theme.text : weather.theme.secondary
    font.family: weather.theme.textFontFamily
    font.pixelSize: weather.theme.size.footnote
    font.underline: true
    MouseArea {
      id: creditMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: weather.answer.openUrl(weather.info.source.href)
    }
  }
}
