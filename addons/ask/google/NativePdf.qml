import QtQuick
import QtQuick.Pdf

// A PDF drawn by Qt's own PDF module (QtPdf, in qt6-webengine: Omarchy has
// it, through fcitx5's Chinese addons): every page, sharp at any zoom, its
// text selectable and searchable, its links working. Loaded on its own
// (see FileViewer's nativePdf): without the module only this fails, and the
// viewer falls back to the pages as pictures.
Item {
  id: pdfView
  // (The view draws its pages past its own edges as they scale: kept in.)
  clip: true
  property string path: ""
  // The viewer's zoom (1: the pages at the view's width).
  property real zoom: 1
  // What to look for in it ("" for nothing).
  property string search: ""
  readonly property bool ready: doc.status === PdfDocument.Ready
  readonly property int pageCount: doc.pageCount
  readonly property int currentPage: view.currentPage
  // The search's matches, and which one's shown (0 on; -1: none yet).
  readonly property int matches: view.searchModel.count
  readonly property int match: view.searchModel.currentResult
  // It couldn't be read (damaged, locked by a password).
  signal failed()
  // Ctrl and the wheel: up, larger (1); down, smaller (-1).
  signal zoomStep(int step)

  PdfDocument {
    id: doc
    source: pdfView.path ? "file://" + pdfView.path : ""
    onStatusChanged: function() {
      if (status === PdfDocument.Error) pdfView.failed()
      else if (status === PdfDocument.Ready) Qt.callLater(pdfView.applyScale)
    }
  }
  // The pages at the view's width, times the zoom. (Set, not bound: the
  // view sets its own scale as it opens the document.)
  readonly property real fit: ready && doc.maxPageWidth > 0 ? (width - 24) / doc.maxPageWidth : 1
  function applyScale() { if (ready) view.renderScale = fit * zoom }
  onFitChanged: applyScale()
  onZoomChanged: applyScale()
  PdfMultiPageView {
    id: view
    anchors.fill: parent
    document: doc
    searchString: pdfView.search
  }
  // (Over the view, which takes the wheel itself: kept only with Ctrl held,
  // passed on to it otherwise, so the wheel alone still scrolls it.)
  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.NoButton
    onWheel: function(e) {
      if (!(e.modifiers & Qt.ControlModifier)) { e.accepted = false; return }
      pdfView.zoomStep(e.angleDelta.y > 0 ? 1 : -1)
    }
  }
  function searchNext() { view.searchForward() }
  function searchBack() { view.searchBack() }
  function copySelection() { view.copySelectionToClipboard() }
}
