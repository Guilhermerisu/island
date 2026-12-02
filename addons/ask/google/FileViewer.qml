import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import "../../../components"

// A file (one Google made, one attached), previewed over everything on the
// screen (as ImageViewer shows a picture): the screen dimmed, a sheet with
// its name, zoom, Download and Close on top, and under them what it holds,
// scrolling (see search/overview.py's file_preview): a table's rows, a
// text's lines, a picture; a PDF drawn natively (see NativePdf: every page,
// its text to select, copy and search), else its first pages as pictures,
// else (neither there) opened in the user's own app for it. Esc, Close or a
// click outside closes it.
PanelWindow {
  id: viewer
  required property var answer
  // The file block (its path, name, type, size and preview).
  property var file: null
  signal dismissed()
  readonly property var theme: answer.host.theme
  readonly property var preview: file && file.preview ? file.preview : null
  readonly property string kind: preview ? preview.kind : ""
  readonly property bool isPdf: !!file && (String(file.type || "").toLowerCase() === "pdf" || /\.pdf$/i.test(String(file.path || "")))
  // QtPdf there and the PDF read: drawn natively.
  property bool nativeFailed: false
  readonly property bool drawnNative: isPdf && !nativeFailed && nativePdf.status === Loader.Ready && !!nativePdf.item
  // Neither natively nor as pictures: to the user's own app.
  onNativeFailedChanged: if (nativeFailed && kind !== "pages") { answer.openOutside(file.path); dismissed() }
  // How large it's shown (1: the pages at the sheet's width), in steps.
  property real zoom: 1
  // The content's margin from the sheet's edges: a scrollbar's lane.
  readonly property real inset: 22
  readonly property var zooms: [0.5, 0.67, 0.8, 1, 1.25, 1.5, 2, 3]
  function zoomBy(step) {
    var i = zooms.indexOf(zoom) + step
    if (i >= 0 && i < zooms.length) zoom = zooms[i]
  }

  color: "transparent"
  anchors { top: true; bottom: true; left: true; right: true }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "omarchy-island-file"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

  Item {
    id: stage
    anchors.fill: parent
    focus: true
    Keys.onEscapePressed: viewer.dismissed()
    // Ctrl and +, - or 0: larger, smaller, as it was; a native PDF's Ctrl+F
    // (its search), Ctrl+C (its selected text).
    Keys.onPressed: function(e) {
      if (!(e.modifiers & Qt.ControlModifier)) return
      if (viewer.drawnNative && e.key === Qt.Key_F) { searchField.forceActiveFocus(); searchField.selectAll() }
      else if (viewer.drawnNative && e.key === Qt.Key_C) nativePdf.item.copySelection()
      else if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal) viewer.zoomBy(1)
      else if (e.key === Qt.Key_Minus) viewer.zoomBy(-1)
      else if (e.key === Qt.Key_0) viewer.zoom = 1
      else return
      e.accepted = true
    }
    opacity: 0
    Component.onCompleted: opacity = 1
    Behavior on opacity { MotionAnimation { theme: viewer.theme; pace: "standard"; curve: "fade" } }

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.78)
    }
    MouseArea { anchors.fill: parent; onClicked: viewer.dismissed() }

    ClippingRectangle {
      id: sheet
      width: Math.round(Math.min(stage.width * 0.9, 900))
      height: Math.round(stage.height * 0.86)
      // Centred on whole pixels: half a pixel off blurs it.
      x: Math.round((stage.width - width) / 2)
      y: Math.round((stage.height - height) / 2)
      radius: 18
      color: viewer.theme.isLiquidGlass ? viewer.theme.popoverSurface : viewer.theme.background
      border.width: viewer.theme.isLiquidGlass ? 1 : 0
      border.color: viewer.theme.hairline
      scale: stage.opacity < 1 ? 0.97 : 1
      Behavior on scale { MotionAnimation { theme: viewer.theme; pace: "standard" } }
      // A click on the sheet itself doesn't close it.
      MouseArea { anchors.fill: parent }

      // Its type, name and size; zoom, Download, Close.
      Item {
        id: header
        width: parent.width
        height: 64
        readonly property var look: viewer.answer.fileLook(viewer.file ? String(viewer.file.type || "").toLowerCase() : "")
        Rectangle {
          id: badge
          x: 18
          anchors.verticalCenter: parent.verticalCenter
          width: 36
          height: 36
          radius: 9
          color: viewer.theme.withAlpha(header.look.color, 0.16)
          Text {
            anchors.centerIn: parent
            text: header.look.glyph
            color: header.look.color
            font.family: viewer.theme.fontFamily
            font.pixelSize: viewer.theme.px(20)
          }
        }
        Column {
          anchors.left: badge.right
          anchors.leftMargin: 12
          anchors.right: buttons.left
          anchors.rightMargin: 10
          anchors.verticalCenter: parent.verticalCenter
          spacing: 2
          Text {
            width: parent.width
            text: viewer.file ? viewer.file.name || viewer.file.title || "" : ""
            elide: Text.ElideMiddle
            color: viewer.theme.text
            font.family: viewer.theme.textFontFamily
            font.pixelSize: viewer.theme.size.body
            font.weight: Font.Medium
          }
          Text {
            width: parent.width
            text: viewer.file ? viewer.answer.fileDetails(viewer.file) : ""
            elide: Text.ElideRight
            color: viewer.theme.secondary
            font.family: viewer.theme.textFontFamily
            font.pixelSize: viewer.theme.size.footnote
          }
        }
        Row {
          id: buttons
          anchors.right: parent.right
          anchors.rightMargin: 14
          anchors.verticalCenter: parent.verticalCenter
          spacing: 4
          // A native PDF's search: Enter, the next match; Shift+Enter, the
          // one before.
          Rectangle {
            visible: viewer.drawnNative
            anchors.verticalCenter: parent.verticalCenter
            width: 180
            height: 32
            radius: 16
            color: viewer.theme.fill(searchField.activeFocus ? "strong" : "raised")
            Behavior on color { MotionColorAnimation { theme: viewer.theme } }
            Text {
              id: searchMark
              x: 10
              anchors.verticalCenter: parent.verticalCenter
              text: "󰍉"
              color: viewer.theme.secondary
              font.family: viewer.theme.fontFamily
              font.pixelSize: viewer.theme.px(14)
            }
            TextInput {
              id: searchField
              anchors.left: searchMark.right
              anchors.leftMargin: 6
              anchors.right: parent.right
              anchors.rightMargin: 12
              anchors.verticalCenter: parent.verticalCenter
              clip: true
              color: viewer.theme.text
              font.family: viewer.theme.textFontFamily
              font.pixelSize: viewer.theme.size.footnote
              selectByMouse: true
              Keys.onReturnPressed: function(e) { if (!viewer.drawnNative) return; if (e.modifiers & Qt.ShiftModifier) nativePdf.item.searchBack(); else nativePdf.item.searchNext() }
              Keys.onEscapePressed: { text = ""; stage.forceActiveFocus() }
              // How many it found ("2/5"), at its end.
              Text {
                visible: !!searchField.text && viewer.drawnNative
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: !visible ? "" : nativePdf.item.matches ? (Math.max(0, nativePdf.item.match) + 1) + "/" + nativePdf.item.matches : "0"
                color: viewer.theme.secondary
                font: searchField.font
              }
              Text {
                visible: !searchField.text
                text: "Search"
                color: viewer.theme.placeholder
                font: searchField.font
              }
            }
          }
          // Zoom: smaller, how large (a click: as it was), larger.
          IconButton {
            answer: viewer.answer
            glyph: "󰍴"
            label: "Zoom out"
            opacity: viewer.zoom > viewer.zooms[0] ? 1 : 0.4
            onClicked: viewer.zoomBy(-1)
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            width: 44
            horizontalAlignment: Text.AlignHCenter
            text: Math.round(viewer.zoom * 100) + "%"
            color: zoomReset.containsMouse ? viewer.theme.text : viewer.theme.secondary
            font.family: viewer.theme.textFontFamily
            font.pixelSize: viewer.theme.size.footnote
            font.weight: Font.Medium
            MouseArea { id: zoomReset; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: viewer.zoom = 1 }
          }
          IconButton {
            answer: viewer.answer
            glyph: "󰐕"
            label: "Zoom in"
            opacity: viewer.zoom < viewer.zooms[viewer.zooms.length - 1] ? 1 : 0.4
            onClicked: viewer.zoomBy(1)
          }
          Rectangle { width: 1; height: 20; anchors.verticalCenter: parent.verticalCenter; color: viewer.theme.fill("strong") }
          // (Not for a file of the user's own, attached.)
          DownloadButton { visible: !!viewer.file && !viewer.file.attached; answer: viewer.answer; file: viewer.file }
          IconButton {
            answer: viewer.answer
            glyph: "󰅖"
            label: "Close"
            onClicked: viewer.dismissed()
          }
        }
        Rectangle {
          anchors.bottom: parent.bottom
          width: parent.width
          height: 1
          color: viewer.theme.fill("subtle")
        }
      }

      // A PDF, drawn natively (see NativePdf), where the pages would be.
      Loader {
        id: nativePdf
        clip: true
        anchors.top: header.bottom
        anchors.topMargin: 8
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        active: viewer.isPdf && !viewer.nativeFailed
        source: "NativePdf.qml"
        onStatusChanged: if (status === Loader.Error) viewer.nativeFailed = true
        onLoaded: {
          item.path = Qt.binding(function() { return viewer.file ? viewer.file.path || "" : "" })
          item.zoom = Qt.binding(function() { return viewer.zoom })
          item.search = Qt.binding(function() { return searchField.text })
        }
        Connections {
          target: nativePdf.item
          function onFailed() { viewer.nativeFailed = true }
          function onZoomStep(step) { viewer.zoomBy(step) }
        }
      }
      Flickable {
        id: flick
        visible: !viewer.drawnNative
        // Inset alike on every side (what scrolls out goes at a margin, not
        // at the edge): the scrollbars' lanes on the right and the bottom,
        // their width kept on the left and the top.
        anchors.top: header.bottom
        anchors.topMargin: viewer.inset
        anchors.left: parent.left
        anchors.leftMargin: viewer.inset
        anchors.right: rightLane.left
        anchors.bottom: bottomLane.top
        clip: true
        // Its content at the zoom; a wide table (or a zoomed-in page)
        // scrolls sideways too.
        readonly property real naturalWidth: Math.max(body.width, table.visible ? table.width : 0)
        contentWidth: Math.max(width, naturalWidth * viewer.zoom + 16)
        contentHeight: body.implicitHeight * viewer.zoom + 16
        flickableDirection: contentWidth > width + 1 ? Flickable.HorizontalAndVerticalFlick : Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        // The page in the middle of the view (1 on).
        readonly property int page: {
          var mid = (contentY + height / 2 - 8) / viewer.zoom, n = pageRepeater.count, at = 1
          for (var i = 0; i < n; i++) {
            var it = pageRepeater.itemAt(i)
            if (it && it.y <= mid) at = i + 1
          }
          return at
        }
        Column {
          id: body
          x: 8
          y: 8
          width: flick.width - 16
          spacing: 16
          // (Drawn larger or smaller as a whole: text stays sharp.)
          scale: viewer.zoom
          transformOrigin: Item.TopLeft

          // A document's pages, one under another, at the sheet's width.
          Repeater {
            id: pageRepeater
            model: viewer.kind === "pages" ? viewer.preview.pages : []
            delegate: ClippingRectangle {
              id: pageBox
              required property string modelData
              width: body.width
              height: Math.round(width * (page.implicitHeight > 0 ? page.implicitHeight / page.implicitWidth : 1.294))
              radius: 6
              color: "white"
              Image {
                id: page
                anchors.fill: parent
                source: "file://" + pageBox.modelData
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
              }
            }
          }
          // Pages past the ones shown.
          Text {
            visible: viewer.kind === "pages" && viewer.preview.count > viewer.preview.pages.length
            width: body.width
            horizontalAlignment: Text.AlignHCenter
            text: visible ? "+" + (viewer.preview.count - viewer.preview.pages.length) + " more pages: download it to see them all" : ""
            color: viewer.theme.secondary
            font.family: viewer.theme.textFontFamily
            font.pixelSize: viewer.theme.size.callout
          }

          // A table's rows (a CSV, a spreadsheet's first sheet), its title
          // (a sheet's heading) over it.
          Text {
            visible: viewer.kind === "table" && !!viewer.preview.caption
            width: body.width
            text: visible ? viewer.preview.caption : ""
            wrapMode: Text.Wrap
            color: viewer.theme.text
            font.family: viewer.theme.textFontFamily
            font.pixelSize: viewer.theme.size.body
            font.weight: Font.DemiBold
          }
          TableBlock {
            id: table
            // Columns by how much each holds (about a letter's width each,
            // 40 at most): wider than the sheet, it scrolls sideways.
            readonly property real natural: {
              var rows = viewer.kind === "table" ? viewer.preview.rows || [] : [], n = 0, sum = 0
              rows.forEach(function(r) { n = Math.max(n, r.length) })
              for (var c = 0; c < n; c++) {
                var longest = 4
                rows.forEach(function(r) { longest = Math.max(longest, Math.min(40, String(r[c] || "").length)) })
                sum += longest * viewer.theme.size.body * 0.6 + 10
              }
              return sum
            }
            width: Math.max(body.width, natural)
            answer: viewer.answer
            block: ({ kind: viewer.kind === "table" ? "table" : "", modelData: { rows: viewer.kind === "table" ? viewer.preview.rows || [] : [], header: true } })
          }

          // A text: Markdown as it reads, the rest as written.
          Text {
            visible: viewer.kind === "text" || viewer.kind === "markdown"
            width: body.width
            text: visible ? viewer.preview.text : ""
            textFormat: viewer.kind === "markdown" ? Text.MarkdownText : Text.PlainText
            wrapMode: Text.Wrap
            color: viewer.theme.text
            font.family: viewer.kind === "markdown" ? viewer.theme.textFontFamily : "monospace"
            font.pixelSize: viewer.theme.size.body
            lineHeight: 1.25
            onLinkActivated: function(link) { viewer.answer.openUrl(link) }
          }

          // A picture, as itself.
          Image {
            visible: viewer.kind === "image"
            width: body.width
            height: visible ? Math.min(implicitHeight * width / Math.max(1, implicitWidth), flick.height - 40) : 0
            source: visible ? "file://" + viewer.file.path : ""
            fillMode: Image.PreserveAspectFit
            mipmap: true
          }

          // What the preview leaves out.
          Text {
            visible: !!viewer.preview && !!viewer.preview.more
            width: body.width
            horizontalAlignment: Text.AlignHCenter
            text: viewer.kind === "table" ? "First rows only: download it to see them all" : "The beginning only: download it to see it all"
            color: viewer.theme.secondary
            font.family: viewer.theme.textFontFamily
            font.pixelSize: viewer.theme.size.callout
          }
        }
      }

      // The scrollbars' lanes, along the right and the bottom, off the
      // sheet's edges.
      Item {
        id: rightLane
        anchors.top: flick.top
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.bottom: flick.bottom
        width: viewer.inset - 6
        visible: !viewer.drawnNative
        OverlayScrollbar { flickable: flick; theme: viewer.theme; alwaysShown: true }
      }
      Item {
        id: bottomLane
        readonly property bool needed: flick.contentWidth > flick.width + 1
        readonly property real ratio: flick.width / Math.max(1, flick.contentWidth)
        anchors.left: flick.left
        anchors.right: flick.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 6
        // (There even without its bar: the margin stays alike.)
        height: viewer.inset - 6
        visible: needed && !viewer.drawnNative
        Rectangle {
          readonly property bool engaged: laneMouse.containsMouse || laneMouse.pressed
          x: 2 + (parent.width - 4 - width) * (flick.contentX / Math.max(1, flick.contentWidth - flick.width))
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(28, (parent.width - 4) * bottomLane.ratio)
          height: engaged ? 9 : 6
          radius: height / 2
          color: viewer.theme.withAlpha(viewer.theme.text, engaged ? 0.55 : 0.4)
          Behavior on height { MotionAnimation { theme: viewer.theme; pace: "quick" } }
        }
        MouseArea {
          id: laneMouse
          anchors.fill: parent
          hoverEnabled: true
          preventStealing: true
          property real from: 0
          property real start: 0
          onPressed: function(e) { from = e.x; start = flick.contentX }
          onPositionChanged: function(e) {
            if (pressed) flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, start + (e.x - from) / bottomLane.ratio))
          }
        }
      }

      // Shift and the wheel: sideways (over the list, so it comes first;
      // without Shift the wheel goes on to the list).
      Item {
        anchors.fill: flick
        // (A MouseArea takes the wheel either way round: Shift can turn it
        // sideways before it gets here.)
        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.NoButton
          enabled: flick.contentWidth > flick.width + 1
          onWheel: function(e) {
            if (!(e.modifiers & Qt.ShiftModifier)) { e.accepted = false; return }
            // (Gliding there, as the answer does from the keyboard.)
            var from = sideGlide.running ? sideGlide.to : flick.contentX
            sideGlide.stop()
            sideGlide.to = Math.max(0, Math.min(flick.contentWidth - flick.width, from - (e.angleDelta.y || e.angleDelta.x)))
            sideGlide.start()
          }
        }
        NumberAnimation { id: sideGlide; target: flick; property: "contentX"; duration: viewer.theme.scaled(150); easing.type: Easing.OutCubic }
        // Ctrl and the wheel: zoom.
        WheelHandler {
          target: null
          acceptedModifiers: Qt.ControlModifier
          onWheel: function(e) { viewer.zoomBy(e.angleDelta.y > 0 ? 1 : -1) }
        }
      }

      // Which page is in view: "2 / 5", floating at the bottom.
      Rectangle {
        visible: viewer.drawnNative ? nativePdf.item.pageCount > 0 : viewer.kind === "pages" && viewer.preview.pages.length > 0
        anchors.horizontalCenter: flick.horizontalCenter
        anchors.bottom: flick.bottom
        anchors.bottomMargin: 16
        width: pageLabel.implicitWidth + 24
        height: 28
        radius: 14
        color: viewer.theme.withAlpha(viewer.theme.background, 0.86)
        Text {
          id: pageLabel
          anchors.centerIn: parent
          text: !visible ? "" : viewer.drawnNative ? (nativePdf.item.currentPage + 1) + " / " + nativePdf.item.pageCount
            : flick.page + " / " + Math.max(viewer.preview.count, viewer.preview.pages.length)
          color: viewer.theme.text
          font.family: viewer.theme.textFontFamily
          font.pixelSize: viewer.theme.size.footnote
          font.weight: Font.Medium
        }
      }
    }
  }
}
