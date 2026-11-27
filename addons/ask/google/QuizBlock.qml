import QtQuick
import "../../../components"

// Google's quiz (see overview.js readQuiz), played in the island: a bar of
// its questions (a click goes to one; ✓, ✕ or » over those answered, right,
// wrong or skipped), the question, its options. Picking one (or Skip) opens
// them all, each with its own line: the right one outlined green, the
// others red, the one picked tinted. A hint; Skip, then Next (to the next
// question not answered) or Finish; at the end, the score, and Review
// answers to go back over them. While Google still makes it, its pill; its
// questions come in as they're done. New quiz: Google's own "Create another
// quiz" (see AnswerView's anotherQuiz).
Column {
  id: quiz
  required property var answer
  required property var block
  readonly property var theme: answer.host.theme
  visible: block.kind === "quiz"
  width: parent.width
  spacing: 14

  readonly property var questions: block.kind === "quiz" ? (block.modelData.questions || []) : []
  readonly property bool making: block.kind === "quiz" && !!block.modelData.loading
  // As many as Google said it makes (25 at most), those done so far at least.
  readonly property int count: Math.min(25, Math.max(questions.length, block.kind === "quiz" ? block.modelData.total || 0 : 0))
  // The bar's pieces, kept in step with it (see segments).
  function syncPieces() {
    while (pieces.count < count) pieces.append({})
    while (pieces.count > count) pieces.remove(pieces.count - 1)
  }
  onCountChanged: syncPieces()
  property int at: 0
  // Each question's pick (an option's index), or -1.
  property var picks: []
  // The furthest question been to: those before it left unanswered are
  // skipped (jumped past, or left).
  property int furthest: 0
  property bool finished: false
  property bool hintOpen: false
  // The quiz is played whole on screen: the answer (and the island) grows
  // with it, as its options open (see AnswerView's quizItem). Only past
  // the screen's height is it brought into view.
  // (A block can become the quiz as the answer streams in: it's this one
  // whenever it is.)
  readonly property bool isQuiz: block.kind === "quiz"
  onIsQuizChanged: if (isQuiz) answer.quizItem = quiz
  Component.onCompleted: {
    if (isQuiz) answer.quizItem = quiz
    syncPieces()
  }
  Timer { id: revealLater; interval: quiz.openTime + 60; onTriggered: quiz.answer.reveal(quiz) }
  onPicksChanged: revealLater.restart()
  onFinishedChanged: revealLater.restart()
  onAtChanged: {
    hintOpen = false
    revealLater.restart()
  }

  readonly property var question: questions[at] || null
  // The question's pick: an option, -2 skipped (its answers shown, no
  // more answering), -1 neither yet.
  readonly property int picked: picks[at] !== undefined ? picks[at] : -1
  // Back over the questions after the score: every answer shown.
  property bool reviewing: false
  readonly property bool revealed: reviewing || picked !== -1
  readonly property int hits: questions.filter(function(q, i) { return picks[i] === q.answer }).length
  readonly property int misses: questions.filter(function(q, i) { return picks[i] !== undefined && picks[i] >= 0 && picks[i] !== q.answer }).length
  readonly property int skipped: questions.length - hits - misses
  // Options opening (their lines showing as they do), quickly.
  readonly property int openTime: theme.motionDuration("standard")
  // An option's line without the verdict it opens with ("Correct!",
  // "Incorrect.", in Google's language): the outline says it. The verdict
  // is the first word, when it ends in ! or . and opens the line of every
  // wrong option (or of the right one).
  function withoutVerdict(line, options, isRight) {
    var first = function(t) { var m = String(t || "").match(/^(\S{2,15}[.!])\s+/); return m ? m[1] : "" }
    var word = first(line)
    if (!word) return line
    var same = options.filter(function(o, i) { return first(o.feedback) === word }).length
    var expected = isRight ? 1 : options.length - 1
    return same === expected ? String(line).slice(word.length).trim() : line
  }
  readonly property color good: theme.system.green
  readonly property color bad: theme.system.red

  function pick(i) {
    if (revealed) return
    var next = picks.slice()
    next[at] = i
    picks = next
  }
  // Skipped: its answers shown, no answering it now.
  function skip() { pick(-2) }
  // The next question not answered yet: after this one, else before it;
  // -1 when none's left.
  readonly property int nextOpen: {
    var n = questions.length
    for (var k = 1; k < n; k++) {
      var i = (at + k) % n
      if (picks[i] === undefined || picks[i] === -1) return i
    }
    return -1
  }
  // Leaving a question that's open (answered): it closes first (its lines
  // and outlines going, its options folding back) and only once it's
  // neutral does the next one come in; nothing of the next shows early.
  property bool closing: false
  property int goingTo: -1
  function go(i) {
    var to = Math.max(0, Math.min(questions.length - 1, i))
    if (to === at && !finished) return
    if (finished) reviewing = true
    leave(to)
  }
  function score() { leave(-2) }
  // Between two answered questions: straight across, open (nothing to
  // fold and unfold). From an answered one to one not: it closes first.
  // From one not answered to one that is: it opens as it comes.
  function leave(to) {
    goingTo = to
    // To the score: straight there.
    if (to === -2) { arrive(); return }
    var fromOpen = revealed && !finished
    var toOpen = to >= 0 && (reviewing || (picks[to] !== undefined && picks[to] !== -1))
    if (fromOpen && !toOpen) {
      closing = true
      closeDone.restart()
    } else if (!fromOpen && toOpen) {
      closing = true
      arrive(true)
    } else {
      if (fromOpen && toOpen) {
        swapping = true
        swapDone.restart()
      }
      arrive()
    }
  }
  // (The next question in first, then the closing lifted: the other way
  // round, the one left would open again for a moment.)
  // Straight between answered questions (their height easing over).
  property bool swapping: false
  Timer { id: swapDone; interval: quiz.openTime + 20; onTriggered: quiz.swapping = false }
  function arrive(thenOpen) {
    if (goingTo === -2) finished = true
    else {
      finished = false
      at = goingTo
      furthest = Math.max(furthest, at)
    }
    // (Opening: lifted a moment later, once it's in closed, so it opens.)
    if (thenOpen) Qt.callLater(function() { quiz.closing = false })
    else closing = false
  }
  Timer { id: closeDone; interval: quiz.openTime + 20; onTriggered: quiz.arrive(false) }
  function restart() {
    reviewing = false
    picks = []
    furthest = 0
    goingTo = 0
    arrive()
  }

  // A pill button, as the island's.
  component QuizButton: Rectangle {
    id: qb
    property string label: ""
    property bool strong: false
    signal clicked()
    implicitWidth: qbLabel.implicitWidth + 32
    implicitHeight: 34
    radius: 17
    // The leading one in the theme's text colour (as the island's own
    // leading buttons), the rest in its fill: never the accent.
    color: strong ? quiz.theme.withAlpha(quiz.theme.text, qbMouse.containsMouse ? 0.85 : 1) : quiz.theme.fill(qbMouse.containsMouse ? "stronger" : "raised")
    opacity: enabled ? 1 : 0.45
    Behavior on color { MotionColorAnimation { theme: quiz.theme } }
    scale: qbMouse.pressed ? 0.95 : 1
    Behavior on scale { MotionAnimation { theme: quiz.theme; pace: qbMouse.pressed ? "press" : "standard" } }
    Text {
      id: qbLabel
      anchors.centerIn: parent
      text: qb.label
      color: qb.strong ? quiz.theme.background : quiz.theme.text
      font.family: quiz.theme.textFontFamily
      font.pixelSize: quiz.theme.size.callout
      font.weight: Font.Medium
    }
    MouseArea {
      id: qbMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: qb.clicked()
    }
  }

  // Being made: Google's pill, where the quiz will be.
  GeneratingPill {
    visible: quiz.visible && quiz.questions.length === 0
    height: visible ? implicitHeight : 0
    answer: quiz.answer
    text: "Generating quiz…"
    running: visible && quiz.answer.active
  }

  // Its title, and on its right the way between the questions and the
  // score once it's done: Review answers (at the score), Results (back
  // over the questions).
  Item {
    visible: quiz.visible && quiz.questions.length > 0
    width: parent.width
    height: Math.max(titleText.implicitHeight, reviewLink.implicitHeight)
    Text {
      id: titleText
      width: parent.width - (reviewLink.visible ? reviewLink.implicitWidth + 16 : 0)
      text: quiz.block.kind === "quiz" ? quiz.block.modelData.title || "" : ""
      wrapMode: Text.Wrap
      color: quiz.theme.text
      font.family: quiz.theme.textFontFamily
      font.pixelSize: quiz.theme.size.title2
      font.weight: Font.DemiBold
    }
    Text {
      id: reviewLink
      visible: quiz.finished || quiz.reviewing
      anchors.right: parent.right
      anchors.verticalCenter: titleText.lineCount > 1 ? undefined : titleText.verticalCenter
      text: quiz.finished ? "Review answers" : "Results"
      // Brightening under the pointer.
      color: linkHover.hovered ? quiz.theme.text : quiz.theme.secondary
      Behavior on color { MotionColorAnimation { theme: quiz.theme } }
      HoverHandler { id: linkHover; cursorShape: Qt.PointingHandCursor }
      font.family: quiz.theme.textFontFamily
      font.pixelSize: quiz.theme.size.subheadline + 1
      font.weight: Font.Medium
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: quiz.finished ? quiz.go(0) : quiz.score()
      }
    }
  }

  // The bar: a piece per question (a click goes to it), ✓ or ✗ over those
  // answered, and where you are.
  Item {
    visible: quiz.visible && quiz.questions.length > 0
    width: parent.width
    height: 24
    Text {
      id: counter
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.bottomMargin: -5
      text: (quiz.finished ? quiz.count : quiz.at + 1) + " / " + quiz.count + (quiz.making ? "…" : "")
      color: quiz.theme.secondary
      font.family: quiz.theme.textFontFamily
      font.pixelSize: quiz.theme.size.footnote
      font.weight: Font.Medium
    }
    // Up to 8 across; more, a strip that slides sideways (8 whole, half of
    // the 9th showing there's more), keeping the question you're on in the
    // middle once you're past the first few.
    ListView {
      id: segments
      // Reaching a little below the bar, for a click just under it.
      y: 0
      width: parent.width - counter.width - 14
      height: 38
      orientation: ListView.Horizontal
      interactive: false
      clip: true
      spacing: 3
      readonly property real across: quiz.count > 8 ? 8.5 : Math.max(1, quiz.count)
      readonly property real segmentWidth: (width - 2 - spacing * Math.ceil(across - 1)) / across
      readonly property real centred: quiz.at * (segmentWidth + spacing) + segmentWidth / 2 - width / 2
      // A pixel's room at either end, so the first and last pieces' round
      // ends aren't cut.
      leftMargin: 1
      rightMargin: 1
      contentX: Math.max(-leftMargin, Math.min(contentWidth - width + rightMargin, centred))
      Behavior on contentX { MotionAnimation { theme: quiz.theme; pace: "morph"; curve: "morph" } }
      // Pieces added as questions come (each growing in), never the bar
      // rebuilt.
      model: ListModel { id: pieces }
      add: Transition {
        ParallelAnimation {
          NumberAnimation { property: "opacity"; from: 0; to: 1; duration: quiz.theme.motionDuration("morph"); easing.type: Easing.OutCubic }
          NumberAnimation { property: "scale"; from: 0.4; to: 1; duration: quiz.theme.motionDuration("morph"); easing.type: Easing.OutCubic }
        }
      }
      displaced: Transition { NumberAnimation { property: "x"; duration: quiz.theme.motionDuration("morph"); easing.type: Easing.OutCubic } }
      delegate: Item {
          id: segment
          required property int index
          readonly property int pick: quiz.picks[index] !== undefined ? quiz.picks[index] : -1
          readonly property bool ready: index < quiz.questions.length
          readonly property bool current: index === quiz.at && !quiz.finished
          // Unanswered, and gone past (left, or jumped over).
          // Unanswered, and gone past (left, or jumped over): outlined.
          readonly property bool skipped: pick === -1 && !current && (index < quiz.furthest || quiz.finished)
          readonly property bool lit: segmentHover.hovered && ready
          width: segments.segmentWidth
          Behavior on width { MotionAnimation { theme: quiz.theme; pace: "morph"; curve: "morph" } }
          height: 38
          Text {
            visible: segment.pick !== -1
            anchors.horizontalCenter: parent.horizontalCenter
            y: 0
            // ✓ right, ✕ wrong, » skipped.
            text: segment.pick === -2 ? "»" : segment.ready && segment.pick === quiz.questions[segment.index].answer ? "✓" : "✕"
            color: segment.pick === -2 ? quiz.theme.secondary : segment.ready && segment.pick === quiz.questions[segment.index].answer ? quiz.good : quiz.bad
            font.pixelSize: quiz.theme.px(11)
            font.weight: Font.Bold
          }
          // Filled: where you are, or answered; outlined: skipped; grey:
          // not been to yet. Lit under the pointer (a click goes there).
          Rectangle {
            // At the bar's line (the piece's last 14px are room to click).
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 14
            width: parent.width
            height: segment.current || segment.lit ? 6 : 4
            Behavior on height { MotionAnimation { theme: quiz.theme; pace: "quick" } }
            radius: height / 2
            color: segment.current ? quiz.theme.text
              : segment.skipped ? "transparent"
              : segment.pick !== -1 ? quiz.theme.withAlpha(quiz.theme.text, segment.lit ? 0.7 : 0.45)
              : quiz.theme.fill(segment.lit ? "stronger" : "strong")
            border.width: segment.skipped ? 1 : 0
            border.color: quiz.theme.withAlpha(quiz.theme.text, segment.lit ? 0.8 : 0.5)
            Behavior on color { MotionColorAnimation { theme: quiz.theme } }
          }
          HoverHandler { id: segmentHover; cursorShape: segment.ready ? Qt.PointingHandCursor : Qt.ArrowCursor }
          MouseArea {
            anchors.fill: parent
            enabled: segment.ready
            onClicked: quiz.go(segment.index)
          }
        }
    }
  }

  // The question and its options; going straight between two answered
  // questions, their height eases from the one to the other.
  Item {
    visible: quiz.visible && !quiz.finished && !!quiz.question
    width: parent.width
    height: questionArea.implicitHeight
    Behavior on height { enabled: quiz.swapping; NumberAnimation { duration: quiz.openTime; easing.type: Easing.OutCubic } }
    clip: quiz.swapping
    Column {
      id: questionArea
      width: parent.width
      spacing: 14
      // The question.
      Text {
        visible: quiz.visible && !quiz.finished && !!quiz.question
        width: parent.width
        text: quiz.question ? (quiz.at + 1) + ". " + quiz.question.text : ""
        wrapMode: Text.Wrap
        color: quiz.theme.text
        font.family: quiz.theme.textFontFamily
        font.pixelSize: quiz.theme.size.title3
        font.weight: Font.DemiBold
        lineHeight: 1.15
      }

      // Its options: once one's picked, all open, each with its line.
      Column {
        visible: quiz.visible && !quiz.finished && !!quiz.question
        width: parent.width
        spacing: 8
        Repeater {
          model: quiz.question ? quiz.question.options : []
          delegate: Rectangle {
            id: option
            required property var modelData
            required property int index
            readonly property bool open: quiz.revealed && !quiz.closing
            readonly property bool isRight: quiz.question && index === quiz.question.answer
            readonly property bool chosen: index === quiz.picked
            readonly property color tone: isRight ? quiz.good : quiz.bad
            width: parent.width
            height: optionText.height + 24
            radius: 12
            color: open && chosen ? quiz.theme.withAlpha(tone, 0.16)
              : optionHover.hovered && !open ? quiz.theme.fill("strong") : quiz.theme.fill("raised")
            Behavior on color { MotionColorAnimation { theme: quiz.theme } }
            // Its outline, faded in as it opens.
            Rectangle {
              anchors.fill: parent
              radius: parent.radius
              color: "transparent"
              border.width: 1.5
              border.color: option.tone
              opacity: option.open ? 1 : 0
              Behavior on opacity { NumberAnimation { duration: quiz.openTime; easing.type: Easing.OutCubic } }
            }
            Column {
              id: optionText
              x: 16
              y: 12
              width: parent.width - 32
              // Unfolding to its line as it opens.
              height: optionLabel.implicitHeight + (option.open ? 6 + feedbackText.implicitHeight : 0)
              Behavior on height { NumberAnimation { duration: quiz.openTime; easing.type: Easing.OutCubic } }
              clip: true
              spacing: 6
              Text {
                id: optionLabel
                width: parent.width
                text: option.modelData.letter + ".  " + option.modelData.text
                wrapMode: Text.Wrap
                color: quiz.theme.text
                font.family: quiz.theme.textFontFamily
                font.pixelSize: quiz.theme.size.body
                font.weight: Font.Medium
              }
              Text {
                id: feedbackText
                opacity: option.open ? 1 : 0
                // Showing as its box opens.
                Behavior on opacity { NumberAnimation { duration: quiz.openTime; easing.type: Easing.OutCubic } }
                width: parent.width
                text: quiz.withoutVerdict(option.modelData.feedback, quiz.question ? quiz.question.options : [], option.isRight)
                wrapMode: Text.Wrap
                color: quiz.theme.withAlpha(quiz.theme.text, 0.75)
                font.family: quiz.theme.textFontFamily
                font.pixelSize: quiz.theme.size.subheadline
                lineHeight: 1.15
              }
            }
            HoverHandler { id: optionHover; cursorShape: option.open ? Qt.ArrowCursor : Qt.PointingHandCursor }
            MouseArea {
              anchors.fill: parent
              enabled: !option.open && !quiz.closing
              onClicked: quiz.pick(option.index)
            }
          }
        }
      }

    }
  }

  // Its hint, folded: a button whose chevron turns as it opens, the hint
  // unfolding under it (its gap folding with it, so nothing jumps after).
  Column {
    visible: quiz.visible && !quiz.finished && !!quiz.question && quiz.question.hint !== ""
    width: parent.width
    Row {
      spacing: 6
      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: quiz.hintOpen ? "Hide hint" : "Show hint"
        color: quiz.theme.secondary
        font.family: quiz.theme.textFontFamily
        font.pixelSize: quiz.theme.size.callout
        font.weight: Font.Medium
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        text: "󰅀"
        color: quiz.theme.secondary
        font.family: quiz.theme.fontFamily
        font.pixelSize: quiz.theme.size.callout
        rotation: quiz.hintOpen ? 180 : 0
        Behavior on rotation { MotionAnimation { theme: quiz.theme; pace: "morph"; curve: "morph" } }
      }
      TapHandler { onTapped: quiz.hintOpen = !quiz.hintOpen }
      HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
    Item {
      width: parent.width
      height: quiz.hintOpen ? hintText.implicitHeight + 8 : 0
      Behavior on height { MotionAnimation { theme: quiz.theme; pace: "morph"; curve: "morph" } }
      clip: true
      Text {
        id: hintText
        y: 8
        width: parent.width
        text: quiz.question ? quiz.question.hint : ""
        wrapMode: Text.Wrap
        color: quiz.theme.withAlpha(quiz.theme.text, 0.75)
        font.family: quiz.theme.textFontFamily
        font.pixelSize: quiz.theme.size.callout
        opacity: quiz.hintOpen ? 1 : 0
        Behavior on opacity { MotionAnimation { theme: quiz.theme; pace: "morph"; curve: "fade" } }
      }
    }
  }

  // One button: Skip (shows its answers, no answering it then) until it's
  // answered or skipped, then Next, or Finish on the last; going back over
  // them after the score, Results.
  Item {
    visible: quiz.visible && !quiz.finished && !!quiz.question
    width: parent.width
    height: 34
    // Next goes to the next question not answered; none left, Finish (more
    // still coming, Next waits for them).
    QuizButton {
      readonly property bool done: quiz.nextOpen < 0 && !quiz.making
      visible: !quiz.reviewing
      anchors.right: parent.right
      label: !quiz.revealed ? "Skip" : done ? "Finish" : "Next"
      strong: quiz.revealed
      enabled: !quiz.revealed || done || quiz.nextOpen >= 0
      onClicked: {
        if (!quiz.revealed) quiz.skip()
        else if (done) quiz.score()
        else quiz.go(quiz.nextOpen)
      }
    }
    // Going back over it: what the score offers, below.
    Row {
      visible: quiz.reviewing
      anchors.right: parent.right
      spacing: 8
      QuizButton { label: "Try again"; onClicked: quiz.restart() }
      QuizButton { label: "New quiz"; strong: true; onClicked: quiz.answer.anotherQuiz() }
    }
  }

  // The score.
  Column {
    visible: quiz.visible && quiz.finished
    width: parent.width
    spacing: 16
    Item {
      width: parent.width
      height: doneTitle.implicitHeight
      Text {
        id: doneTitle
        text: "Quiz complete"
        color: quiz.theme.text
        font.family: quiz.theme.textFontFamily
        font.pixelSize: quiz.theme.size.title3
        font.weight: Font.DemiBold
      }
    }
    Row {
      width: parent.width
      spacing: 10
      Text {
        id: percent
        anchors.verticalCenter: parent.verticalCenter
        width: quiz.theme.px(120)
        text: Math.round(100 * quiz.hits / Math.max(1, quiz.questions.length)) + "%"
        color: quiz.theme.text
        font.family: quiz.theme.textFontFamily
        font.pixelSize: quiz.theme.px(44)
        font.weight: Font.Medium
      }
      Repeater {
        model: [
          { label: "Correct", value: quiz.hits, tone: quiz.good },
          { label: "Incorrect", value: quiz.misses, tone: quiz.bad },
          { label: "Skipped", value: quiz.skipped, tone: "" }
        ]
        delegate: Rectangle {
          required property var modelData
          width: (parent.width - percent.width - 30) / 3
          height: 56
          radius: 12
          color: modelData.tone ? quiz.theme.withAlpha(modelData.tone, 0.2) : quiz.theme.fill("raised")
          border.width: modelData.tone ? 1 : 0
          border.color: modelData.tone ? quiz.theme.withAlpha(modelData.tone, 0.6) : "transparent"
          Text {
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            text: modelData.label
            color: quiz.theme.text
            font.family: quiz.theme.textFontFamily
            font.pixelSize: quiz.theme.size.subheadline
          }
          Text {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            text: modelData.value
            color: quiz.theme.text
            font.family: quiz.theme.textFontFamily
            font.pixelSize: quiz.theme.px(26)
          }
        }
      }
    }
    Item {
      width: parent.width
      height: 34
      Row {
        anchors.right: parent.right
        spacing: 8
        QuizButton {
          label: "Try again"
          onClicked: quiz.restart()
        }
        // Another quiz: Google's own "Create another quiz" (see
        // AnswerView's anotherQuiz).
        QuizButton {
          label: "New quiz"
          strong: true
          onClicked: quiz.answer.anotherQuiz()
        }
      }
    }
  }
}
