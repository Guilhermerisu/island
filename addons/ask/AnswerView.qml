import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "../../components"
import "../../components/Pictures.js" as Pictures
import "google"

// Answers to what's typed in the launcher. Google (the default): its AI Mode
// answer read off the search (see search/overview.py), laid out as on its
// page (its parts in google/), a conversation to go on with (a reply box
// at its foot, the account's conversations in the menu top left, the
// Google account it goes as top right). The AIs: sent through the
// command-line tool you're signed in to (Claude Code's `claude -p`, `codex
// exec`, or Gemini / Antigravity's `agy -p`), answered Siri-style, in large
// type as it arrives. While either is on its way, three dots at the
// island's resting height. Closed while it's on its way, it goes on in the
// background (see AskAddon).
Item {
  id: answer
  required property var host
  // The addon (see AskAddon), which holds the question and the AI.
  required property var ask
  property bool active: false
  // This view, for its parts (see google/): their `answer` property would
  // shadow the id here.
  readonly property Item answerView: answer

  readonly property var provider: ask.provider
  property string question: ""
  property string text: ""
  property string error: ""
  property bool busy: false

  // Google's answer: its blocks, sources, pictures and quick web results, and
  // the search itself, to open in the browser.
  readonly property bool google: ask.google
  property var sources: []
  // Pictures from the answer, saved by overview.py to a folder in RAM.
  property var images: []
  // The answer's blocks (text, headings, lists, code, tables, maps, products,
  // places, images; see search/overview.js), each with its citations.
  property var blocks: []
  // Quick web results (for a name: a brand, a site), as two cards.
  property var links: []
  property string searchUrl: ""
  // Google asked whether a person is searching: Verify shows its page to answer.
  property bool blocked: false
  // Google needs an account for this (making images): Sign in opens its
  // sign-in, for the island's profile; signed in, the search runs again.
  property bool needsSignin: false
  // WebKit gone since the island started (uninstalled meanwhile): said
  // with Install WebKit (see AskAddon's installWebkit); the island told
  // once the answer closes, so Ask doesn't switch to Claude under it.
  property bool needsWebkit: false
  // Google making an image (or thinking longer): a pill ("Generating
  // image…", "Thinking…") where the image or answer will be, until it comes.
  property bool generating: false
  property string generatingLabel: ""
  // An image shown large, over the whole screen (a file path), or "".
  property string expandedImage: ""
  // A file (one Google made, one attached) previewed over the screen (see
  // google/FileViewer).
  property var previewedFile: null
  // The answer is an image Google made (or is making).
  readonly property bool madeImage: blocks.some(function(b) { return b.kind === "generated" || b.kind === "making" })
  // A notice rather than an answer (a limit's note, a sign-in, Google's
  // check, an error, no answer): shown clean, without the answer's close.
  readonly property bool notice: needsSignin || blocked || error !== "" || generating || brief
  // A short note with nothing to back it (a daily limit reached, "can't
  // make images"): a few short paragraphs, no sources, no citations, nothing
  // but text. A real answer always has more.
  readonly property bool brief: {
    if (!google || streaming || !blocks.length || blocks.length > 3 || sources.length || links.length || images.length) return false
    var chars = 0
    for (var i = 0; i < blocks.length; i++) {
      var b = blocks[i]
      if (b.kind !== "text" || (b.cites || []).length) return false
      chars += String(b.text || "").length
    }
    return chars < 300
  }
  // Google still writing: the answer so far shows, written out as it comes
  // (see the blocks' typing), its pictures held in place until the end.
  property bool streaming: false
  // Google's mark that it's done, as the answer streams in; not yet, with
  // the words all written, for a moment: it's making something more.
  property bool googleDone: false
  property bool stillMaking: false
  readonly property bool awaiting: streaming && written && !googleDone
  onAwaitingChanged: if (awaiting) makingLater.restart(); else { makingLater.stop(); stillMaking = false }
  Timer { id: makingLater; interval: 1500; onTriggered: answer.stillMaking = answer.awaiting }
  // The block being written out (those before it are); past the last, all.
  property int typingAt: 0
  readonly property bool written: typingAt >= blockModel.count
  // Google's answer is a conversation, as on its page (AI Mode): the
  // turns before the latest (each what was asked and Google's answer to
  // it), shown above it; the latest is the answer above (its blocks,
  // sources, pictures), what was asked for it `asked`. A reply goes on
  // with it (see reply), as do Google's choices answered and another
  // quiz; the account's conversations open from the menu top left (see
  // google/ConversationMenu, openThread).
  property var pastTurns: []
  readonly property int turnIndex: pastTurns.length
  // The rows before the latest turn: shown whole (any still being written
  // out finished at once, so nothing above the new message moves).
  property int settledRows: 0
  // A later turn shows as the first did: its message at the top of the
  // view (it glides up there as it's sent), its answer coming in under it,
  // the island at its usual height; a block to see whole (a quiz, an image
  // Google made) grows the island to its end, no more; the next message,
  // back to the usual (see the scroller's height, and turnRoom).
  // The latest turn's message (its row), and where it is in the list (-1
  // till it's laid out).
  property Item latestAsked: null
  // The latest turn's block to see whole (a quiz, an image Google made or
  // is making), if it has one: the island grows to its end, no further
  // (what comes after it, choices say, scrolls as ever).
  property Item grower: null
  // (Its bubble's top: a later message's row has some room above it,
  // apart from the turn before.)
  readonly property real askedGap: host.theme.px(18)
  // (The first message, a conversation begun in the hub: the list's top,
  // no room above it.)
  // (A conversation opened, its latest turn put in first, at the top:
  // there, till the turns before it come in above.)
  readonly property real turnTop: !latestAsked ? -1 : turnIndex === 0 ? 0
    : latestAsked.y > 0 ? latestAsked.y + askedGap : landing ? 0 : -1
  // The view moving by itself (`attached`: from a message sent, an answer
  // opened, the arrow below, till it's scrolled by hand; back at the end,
  // again): a turn making something (a quiz, an image, a file) keeps its
  // message at the top; any other follows its answer down as it's written
  // out, its message at the top first. Always gliding, never jumping.
  property bool attached: false
  property bool glideNext: false
  readonly property bool makingTurn: generating || stillMaking
    || blocks.some(function(b) { return /^(quiz|generated|making|file)$/.test(b.kind) })
  readonly property real turnStart: turnIndex === 0 ? 0 : turnTop
  function attach() {
    attached = true
    glideNext = true
    keepInView()
  }
  function detach() {
    attached = false
    viewGlide.stop()
  }
  function keepInView() {
    if (!attached || turnStart < 0) return
    var to = Math.max(0, makingTurn ? Math.min(scroller.maxY, turnStart) : scroller.maxY)
    if (landing) {
      viewGlide.stop()
      glideNext = false
      scroller.contentY = to
      return
    }
    // (Kept on a turn's message: held there; following: chased, smoothly.)
    if (glideNext || viewGlide.running || !makingTurn) {
      glideNext = false
      if (viewGlide.running && Math.abs(viewGlide.to - to) < 0.5) return
      viewGlide.stop()
      viewGlide.to = to
      viewGlide.start()
    } else {
      scroller.contentY = to
    }
  }
  onTurnStartChanged: keepInView()
  onMakingTurnChanged: { glideNext = true; keepInView() }
  // The arrow's: down to the end (a turn making something: left there;
  // any other: following its answer again).
  function toBottom() {
    if (!makingTurn) { attach(); return }
    attached = false
    viewGlide.stop()
    viewGlide.to = scroller.maxY
    viewGlide.start()
  }
  property string asked: ""
  // The conversations Google keeps for the account, the open one marked
  // (see overview.py's tell_threads): the menu's, and the answer's title.
  property var threads: []
  readonly property string title: {
    var open = threads.filter(function(t) { return t.current })[0]
    return hub ? greeting : open ? open.title : pastTurns.length ? pastTurns[0].asked : question
  }
  // Waiting for the first answer: the dots alone, at the island's resting
  // height (see thinking); a later one waits under its question.
  // (Something open outside the island for it: files being chosen in the
  // system's chooser, a file previewed in the user's app; the island down
  // to the dots too, out of its way, still there, till it closes: see
  // pickFiles, openOutside.)
  readonly property bool waiting: (thinking && !inChat) || elsewhere || cancelling
  // Stopped from its dots (see cancelSearch): kept as the dots as it closes.
  property bool cancelling: false
  property bool elsewhere: false
  // (Held open meanwhile: no keybinding closes it or moves it to the
  // background; only the chooser closing ends it.)
  Binding { target: answer.host; property: "viewHeld"; value: answer.elsewhere }
  // Begun in the hub: a conversation from its first message (the message
  // up top, Google's dots in a bubble under it, at the usual height), not
  // the dots alone a search waits with.
  property bool fromHub: false
  readonly property bool inChat: turnIndex > 0 || fromHub

  // What the model is told, plus facts about this install so answers about
  // the desktop are concrete instead of guesses: where things are
  // configured, the Omarchy commands for common jobs, and the live list of
  // key bindings (loaded once, like the Keybindings view does).
  readonly property string systemPrompt: "You answer questions typed into the search bar of Omarchy, "
    + "Be brief: give the direct answer first, then at most a few short sentences or a short list. "
    + "Reply in plain text like Siri: no Markdown, no bold, no headings, no code formatting; "
    + "write key combinations as Super+Alt+Space. For questions about this "
    + "desktop, prefer Omarchy's own tools and the facts below. Only name commands, menu entries, or "
    + "key bindings that appear below or that you are sure exist; if you are unsure, say so.\n\n"
    + "Facts about this install:\n"
    + "- Hyprland is configured in Lua in ~/.config/hypr/ (bindings.lua, hyprland.lua, input.lua, "
    + "monitors.lua, looknfeel.lua, autostart.lua). There is no hyprland.conf.\n"
    + "- Omarchy's own settings are in ~/.config/omarchy/.\n"
    + "- The Omarchy menu (Super+Alt+Space) has Style, Setup, Install, Remove, Update, and System sections.\n"
    + "- Theme: Omarchy menu > Style > Theme, or `omarchy-theme-set <name>` (`omarchy-theme-list` lists them).\n"
    + "- Wallpaper: Omarchy menu > Style > Background, `omarchy-theme-bg-next` for the next one, or "
    + "`omarchy-theme-bg-set <file>`. Extra wallpapers go in ~/.config/omarchy/backgrounds/<theme>/.\n"
    + "- Font: Omarchy menu > Style > Font, or `omarchy-font-set <name>`.\n"
    + "- Update everything: `omarchy-update` (Omarchy menu > Update).\n"
    + "- Packages: `omarchy-pkg-install` / `omarchy-pkg-remove`, or the Install and Remove menus. Web apps: `omarchy-webapp-install`.\n"
    + "- Restart the desktop shell: `omarchy-restart-shell`.\n"
    + (bindings ? "\nKey bindings (keys → action):\n" + bindings : "")

  property string bindings: ""
  Process {
    running: true
    command: ["bash", "-c", 'set -- --print; source "$(command -v omarchy-menu-keybindings)" >/dev/null; output_binding_records | cut -f1']
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: answer.bindings = String(text || "").split("\n")
        .map(function(line) { return line.replace(/\s{2,}/g, " ").trim() })
        .filter(function(line) { return line.indexOf("→") > 0 })
        .join("\n")
    }
  }

  // The island's view (a Surface) eases its content in as the island grows
  // to it: a touch smaller and higher until it's there (its `grown`). Growing
  // for the account menu isn't arriving, so meanwhile the answer undoes that
  // ease, and stays put.
  readonly property var surface: { var p = parent; while (p && p.grown === undefined) p = p.parent; return p }
  readonly property real grownNow: surface ? surface.grown : 1
  readonly property bool menuMoving: accountButton.shown || accountButton.menuReach > 0
    || conversationMenu.shown || conversationMenu.menuReach > 0
  transform: [
    Scale {
      origin.x: answer.width / 2
      xScale: answer.menuMoving ? 1 / (0.985 + 0.015 * answer.grownNow) : 1
      yScale: xScale
    },
    Translate { y: answer.menuMoving ? 6 * (1 - answer.grownNow) : 0 }
  ]
  // While a menu (the account's, the conversations') is open, a click
  // anywhere off it closes it: on the answer, doing nothing else; on the
  // header (its title too), the header working as ever, a menu's own button
  // toggling its menu.
  MouseArea {
    anchors.fill: parent
    z: 5
    visible: accountButton.menuOpen || conversationMenu.menuOpen
    function inside(item, x, y) {
      var p = mapToItem(item, x, y)
      return p.x >= 0 && p.y >= 0 && p.x < item.width && p.y < item.height
    }
    onPressed: function(mouse) {
      // On a menu: its own.
      if (inside(accountButton.menuArea, mouse.x, mouse.y) || inside(conversationMenu.menuArea, mouse.x, mouse.y)) {
        mouse.accepted = false
        return
      }
      if (!inside(accountButton, mouse.x, mouse.y)) accountButton.menuOpen = false
      if (!inside(conversationMenu, mouse.x, mouse.y)) conversationMenu.menuOpen = false
      if (inside(answerHeader, mouse.x, mouse.y)) mouse.accepted = false
    }
  }
  // Tall enough for the account menu too, while it's open (it hangs below the
  // header, over the answer).
  implicitHeight: Math.max(layout.implicitHeight, accountButton.height + Math.max(accountButton.menuReach, conversationMenu.menuReach))

  // A search under way or an answer kept in the background (see AskAddon):
  // from its start until it's closed.
  property bool session: false
  // Google's hub: no conversation yet, a greeting and the box to ask in
  // (the `answer` keybinding with nothing under way, New conversation, the
  // open conversation deleted). What's sent there starts one.
  property bool hub: false
  // Closed by the `answer` keybinding: kept in the background, done or not
  // (see AskAddon), till opened again or its time's up.
  property bool keepClosed: false
  readonly property string firstName: {
    var who = ask.account
    return who && who.name ? String(who.name).trim().split(/\s+/)[0] : ""
  }
  // Its greeting, one of a few, picked each time it opens (by name, the
  // account's first, where one's known).
  property string greeting: ""
  function pickGreeting() {
    var n = firstName
    var lines = [
      "Where should we begin?",
      "Ready when you are.",
      "What's on your mind?",
      "Ask away, I'm all ears.",
      "What are we curious about today?",
      "Got a question? I've got tabs.",
      "Let's go down a rabbit hole.",
      "Hit me with your best question.",
      "What shall we figure out?",
      "Curiosity loaded. Ask away.",
      "May the search be with you.",
      "To infinity and beyond… what?",
      "Elementary, my dear… what?",
      "Shall we Google it together?",
      "One question to rule them all?",
      "What's the quest today?",
      "Press start to ask.",
      "Achievement unlocked: curiosity.",
      "Loading… your next big question.",
      "Ask me anything. Well, almost.",
      "The answer might be 42. Ask anyway.",
      "Let's make today a little smarter.",
      "Wonder something out loud.",
      "What's the plot twist today?",
      "Brain fuel, coming right up.",
      "Your sidekick is ready.",
      "Let's solve a mystery.",
      "Pick a topic, any topic.",
      "Feeling curious? Same.",
      "What would you like to know?"
    ].concat(n ? [
      "How can I help, " + n + "?",
      "Hi, " + n + "! What's on your mind?",
      "What are we looking into, " + n + "?",
      "Welcome back, " + n + ".",
      "Hey " + n + ", what's the quest?",
      "Good to see you, " + n + ".",
      "Ready, Player " + n + "?",
      n + ", let's go on an adventure.",
      "What's cooking, " + n + "?",
      "At your service, " + n + ".",
      "The floor is yours, " + n + ".",
      "Your move, " + n + ".",
      "Hey " + n + ", ask me something fun.",
      "Ahoy, " + n + "! Where to?",
      "Hello there, " + n + "."
    ] : ["How can I help?", "Hello there.", "Your move."])
    var next = greeting
    while (next === greeting && lines.length > 1) next = lines[Math.floor(Math.random() * lines.length)]
    greeting = next
  }
  function enterHub() {
    pickGreeting()
    dismiss()
    clear()
    pageOpen = false
    hub = true
    if (active) Qt.callLater(function() { replyField.forceActiveFocus() })
  }
  onActiveChanged: {
    if (active) {
      // Opened with nothing under way (from the command line, say): searched
      // here.
      if (hub) {}
      else if (!session) start(ask.question)
      else attach()
      Qt.callLater(function() { if (answer.google) replyField.forceActiveFocus(); else answer.forceActiveFocus() })
    } else {
      previewedFile = null
      expandedImage = ""
      // (Its menus shut with it, never seen closing as it opens again.)
      accountButton.shut()
      conversationMenu.shut()
      // Closed (Esc, a click outside, another view) while it's still coming:
      // it goes to the background (see AskAddon), to wait there till it's
      // opened; closed once it's in, it goes.
      // (The hub stays the hub as it closes, so nothing changes shape on
      // the way out; what opens next says what it is: see start, enterHub.)
      if (!busy && !keepClosed) dismiss()
      keepClosed = false
    }
  }
  Connections {
    target: answer.ask
    function onSearchRequested() { answer.start(answer.ask.question) }
    function onHubRequested() { answer.enterHub() }
    function onBackgroundRequested() {
      if (!answer.active) return
      answer.keepClosed = !answer.hub
      answer.host.view = "rest"
    }
  }
  // Esc: a large image closes first, then the answer.
  function pressEscape() {
    if (expandedImage) expandedImage = ""
    else host.view = "rest"
  }
  onBusyChanged: if (session) ask.answerState = busy ? "working" : "done"
  // In, in the background: gone after a while.
  Timer {
    running: !answer.active && answer.ask.answerState === "done"
    interval: answer.ask.keptFor
    onTriggered: answer.dismiss()
  }
  // A search stopped for good (a right click on its dots): gone, the
  // island closed.
  function cancelSearch() {
    cancelling = true
    host.view = "rest"
    dismiss()
  }
  // The answer gone: its search stopped, its files deleted.
  function dismiss() {
    if (needsWebkit) ask.recheckWebkit()
    queued = null
    runner.running = false
    previewedFile = null
    expandedImage = ""
    clearFiles()
    session = false
    busy = false
    ask.answerState = ""
    pageGone()
  }
  Keys.onEscapePressed: pressEscape()
  // Typing (the reply box having lost the keyboard to a click) goes on in
  // the reply box: its first letter carried over.
  Keys.onPressed: function(event) {
    if (waiting) return
    // Scrolling the answer: arrows a step, Page Up/Down most of a view,
    // Home/End its ends.
    var step = { [Qt.Key_Up]: -64, [Qt.Key_Down]: 64, [Qt.Key_PageUp]: -scroller.height * 0.85,
                 [Qt.Key_PageDown]: scroller.height * 0.85, [Qt.Key_Home]: -1e9, [Qt.Key_End]: 1e9 }[event.key]
    if (step !== undefined && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
      scroller.glideBy(step)
      event.accepted = true
      return
    }
    if (!google) return
    if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return
    // (Enter, the reply box not yet holding the keyboard: sent all the same.)
    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
      event.accepted = true
      sendReply()
      return
    }
    var t = event.text
    if (!t || t.length !== 1 || t.charCodeAt(0) < 32 || t.charCodeAt(0) === 127) return
    event.accepted = true
    replyField.forceActiveFocus()
    if (!replyBar.held) replyField.insert(replyField.cursorPosition, t)
  }

  // The answer's quiz, if it has one (see QuizBlock).
  property Item quizItem: null
  // Something to play or answer in it (a quiz, Google's choices): the
  // answer shows whole (the island stretching to it), without Open in
  // Google.
  readonly property bool playable: !!quizItem && quizItem.visible
  // Brings `item` whole into view (its bottom, without losing its top).
  function reveal(item) {
    // (Every block carries a quiz, hidden unless it is one: only a shown
    // one is brought into view.)
    if (!item || !item.visible) return
    detach()
    var y = item.mapToItem(scroller.contentItem, 0, 0).y
    var to = scroller.contentY
    if (y + item.height > to + scroller.height) to = y + item.height - scroller.height
    if (y < to) to = y
    scroller.glideTo(to)
  }
  function start(q) {
    var wasHub = hub
    hub = false
    searchedAs = ask.account ? ask.account.email : ""
    question = String(q || "").trim()
    clear()
    asked = question
    if ((!question && !(ask.questionImages || []).length) || !provider) return
    session = true
    busy = true
    ask.answerState = "working"
    clearFiles()
    launch()
    fromHub = wasHub
    if (fromHub) compose()
    // The answer followed down as it's written out (see attached).
    attach()
  }
  // Another quiz, Google's own (its "Create another quiz" on the page the
  // conversation keeps open: never the same one), as the conversation's
  // next turn; the page gone, the question asked anew.
  function anotherQuiz() {
    if (!runner.running) { start(question); return }
    goOn("New quiz", "another")
  }
  // Google's choices answered (each question's picks): marked and sent on
  // its page; the picks are the user's message (`said`), its next answer
  // comes after them.
  function choose(picks, said) {
    if (!runner.running) return
    goOn(said || "", "choose " + JSON.stringify(picks))
  }
  function sendReply() {
    if (!replyBar.sendable) return
    var words = replyField.text
    var pictures = replyImages
    replyField.text = ""
    replyImages = []
    reply(words, pictures)
  }
  // Pictures pasted into the reply box (Ctrl+V, 10 at most), sent with its
  // words (see overview.py's reply).
  property var replyImages: []
  ClipboardPicture {
    id: replyPaste
    onPasted: function(path) { if (answer.replyImages.length < 10) answer.replyImages = answer.replyImages.concat([path]) }
    onNoPicture: replyField.paste()
  }
  // Files attached from the user's own file chooser (the system's, through
  // its portal: whichever they have), from the reply box's clip: pictures
  // and PDFs, with the pasted ones, 10 at most. Meanwhile the island stays
  // open, down to the dots (no window goes over it), the keyboard let go;
  // the chooser floated, larger, in the screen's middle (see chooserFit).
  function pickFiles() {
    if (filePicker.running || replyImages.length >= 10) return
    elsewhere = true
    handOver(true)
    filePicker.command = ["env", "GTK_USE_PORTAL=1", "python3", ask.overviewScript.replace(/overview\.py$/, "pick.py"), String(10 - replyImages.length)]
    filePicker.running = true
    chooserFit.running = true
  }
  // The chooser's window (by its title, whichever the user's chooser is),
  // once it shows: floated, 1100×720 (less on a small screen), centred.
  Process {
    id: chooserFit
    command: ["sh", "-c", 'for i in $(seq 50); do hyprctl clients -j | grep -q \'"title": "Island - Attach files"\' && break; sleep 0.1; done; '
      + 'w="title:^(Island - Attach files)$"; '
      + 'hyprctl dispatch "hl.dsp.window.float({ action = \\"on\\", window = \\"$w\\" })" >/dev/null; '
      + 'hyprctl dispatch "hl.dsp.window.resize({ x = 1100, y = 720, relative = false, window = \\"$w\\" })" >/dev/null; '
      + 'hyprctl dispatch "hl.dsp.window.center({ window = \\"$w\\" })" >/dev/null']
  }
  Process {
    id: filePicker
    stdout: StdioCollector {
      onStreamFinished: {
        var picked = []
        try { picked = JSON.parse(String(text || "[]")) } catch (e) {}
        var next = answer.replyImages.slice()
        picked.forEach(function(p) { if (next.length < 10 && next.indexOf(p) < 0) next.push(p) })
        answer.replyImages = next
      }
    }
    onExited: {
      answer.elsewhere = false
      answer.handOver(false)
      Qt.callLater(function() { replyField.forceActiveFocus() })
    }
  }
  // The pictures of the turn Google's on (its message's), a later one's.
  property var askedPictures: []
  // A reply (the reply box's), asked on in the conversation; the page gone
  // (it ended: an error; or the hub), asked as a new question.
  function reply(words, pictures) {
    words = String(words || "").trim()
    pictures = pictures || []
    if ((!words && !pictures.length) || busy || !written) return
    if (!runner.running && !stoppedThread) {
      ask.question = words
      ask.questionImages = pictures
      start(words)
      return
    }
    goOn(words, "reply " + JSON.stringify(pictures.length ? { text: words, pictures: pictures } : words), pictures)
  }
  // The answer so far goes up into the conversation, the user's message
  // under it (shown at once, the dots under it), and `command` goes to
  // Google's page (see overview.py's read_answer); the next answer comes
  // in as the first did.
  property string lastCommand: ""
  function goOn(message, command, pictures) {
    // (A turn that didn't come, or was stopped, keeps its note.)
    pastTurns = pastTurns.concat([{ asked: asked, pictures: turnIndex === 0 ? (ask.questionImages || []).slice() : askedPictures,
                                    blocks: blocks, sources: sources, photos: images, links: links, note: turnNote }])
    askedPictures = pictures || []
    freshTurn()
    settledRows = blockModel.count
    typingAt = Math.max(typingAt, blockModel.count)
    asked = message
    lastCommand = command
    busy = true
    compose()
    // (The page closed, a reply stopped: the conversation opened again
    // on Google, the message sent once it's open: see resume.)
    if (runner.running) runner.write(command + "\n")
    else if (stoppedThread) { verifyThread = stoppedThread; stoppedThread = ""; resume() }
    attach()
  }
  // A reply stopped on its way (its loading bubble's ×): its page closed,
  // the turn marked so; the conversation (its id, the open one's) goes on
  // from the next message (see goOn).
  property string stoppedThread: ""
  // The first message of a new conversation stopped: nothing to go on
  // with yet, back to the hub (it fades in as the island morphs to it).
  function cancelTurn() {
    if (turnIndex === 0 && fromHub) { enterHub(); return }
    var open = threads.filter(function(t) { return t.current })[0]
    stoppedThread = open ? open.id : ""
    busy = false
    failTurn("You stopped this answer.")
    runner.running = false
  }
  // One of the account's conversations (its id, from the menu), opened
  // whole (see overview.py's read_thread), to go on with.
  function openThread(id) {
    clear()
    question = ""
    asked = ""
    threads = threads.map(function(t) { return { id: t.id, title: t.title, current: t.id === id } })
    session = true
    busy = true
    ask.answerState = "working"
    ask.questionImages = []
    clearFiles()
    run(["python3", ask.overviewScript]
      .concat(accountArgs())
      .concat(["--thread", id, host.theme.isLight ? "--light" : "--dark"]))
  }
  // A conversation read whole (see openThread): its turns, the last one
  // the answer.
  function loadConversation(turns) {
    var list = (turns || []).map(function(t) {
      return { asked: t.asked || "", pictures: [], blocks: t.blocks || [], photos: t.photos || [], links: t.links || [],
               sources: (t.sources || []).filter(function(s) { return (s.link || s.href) && (s.site || s.title) }) }
    })
    var last = list.pop()
    if (!last) { error = "Couldn't open that conversation"; busy = false; return }
    pastTurns = list
    question = list.length ? list[0].asked : last.asked
    ask.question = question
    asked = last.asked
    sources = last.sources
    images = last.photos
    links = last.links
    text = plainText(last.blocks)
    // Shown whole, at its end at once: not written out, nor scrolled down
    // to (it's all there already). Its latest turn first (a few rows: the
    // island opens onto it smoothly), the turns before it put in above,
    // once it's open, a row a frame, the view kept at the end (see earlierRows).
    busy = false
    blocks = last.blocks
    var rows = composedRows()
    var from = rows.findIndex(function(r) { return r.turn === answer.turnIndex })
    settledRows = rows.length
    typingAt = rows.length
    landing = true
    earlierRows = rows.slice(0, Math.max(0, from))
    setRows(rows.slice(Math.max(0, from)))
    attach()
    if (earlierRows.length) earlierWait.restart()
    else landed.restart()
  }
  // (Not while the island morphs to it: each row a moment's work, its
  // frames would stall.)
  Timer {
    id: earlierWait
    interval: answer.host.theme.motionDuration("morph") + 120
    onTriggered: earlier.start()
  }
  // An opened conversation's rows still to put in above (see
  // loadConversation): the last first, each at the top.
  property var earlierRows: []
  Timer {
    id: earlier
    interval: 16
    repeat: true
    onTriggered: {
      var rows = answer.earlierRows
      if (rows.length) blockModel.insert(0, { json: JSON.stringify(rows.pop()) })
      answer.earlierRows = rows
      if (!rows.length) { stop(); landed.restart() }
    }
  }
  // A conversation opened whole: the view put at its end, no glide, while
  // it settles (pictures coming in, rows laid out).
  property bool landing: false
  Timer { id: landed; interval: 800; onTriggered: answer.landing = false }
  // A sources list opened (a turn's, or the answer's), brought into view:
  // down to its end, but never past the footer's top reaching the
  // answer's (a long list then scrolls on from there, its "sources" button
  // still in view).
  function revealSources(footer) {
    detach()
    Qt.callLater(function() {
      // (Where the list will end, open: it grows meanwhile.)
      var top = footer.mapToItem(scroller.contentItem, 0, 0).y
      var end = top + footer.openHeight - scroller.height
      revealSourcesGlide.glideTo(Math.max(scroller.contentY, Math.min(end, top)))
    })
  }
  // A clean slate for an answer: a new conversation.
  // The latest turn whose message opened (see the bubble's): each opens
  // once.
  property int lastOpened: -1
  function clear() {
    stoppedThread = ""
    // (Out of the hub: whatever clears it starts something else, a search,
    // a conversation opened from the menu; enterHub sets it after.)
    hub = false
    cancelling = false
    pastTurns = []
    askedPictures = []
    lastOpened = -1
    fromHub = false
    threadsEnded = false
    asked = ""
    searchUrl = ""
    settledRows = 0
    attached = false
    viewGlide.stop()
    replyField.text = ""
    replyImages = []
    freshTurn()
    earlierWait.stop()
    earlier.stop()
    earlierRows = []
    blockModel.clear()
    typingAt = 0
    expandedImage = ""
    previewedFile = null
    // A new search starts fresh: the menus closed, at the top, nothing
    // selected; no conversation marked open till Google says which.
    threads = threads.map(function(t) { return { id: t.id, title: t.title, current: false } })
    selFrom = null
    selTo = null
    selectionMarks = []
    selection = ""
    accountButton.menuOpen = false
    conversationMenu.menuOpen = false
    scroller.scrollTo(0)
  }
  // The latest answer, empty (the conversation before it kept).
  function freshTurn() {
    quizItem = null
    text = ""
    error = ""
    sources = []
    images = []
    blocks = []
    links = []
    blocked = false
    needsSignin = false
    generating = false
    streaming = false
    googleDone = false
    generatingLabel = ""
    turnNote = ""
    canRetry = false
    needsWebkit = false
    sourcesFooter.open = false
  }
  // Runs `command`; one still running (a conversation's page kept open)
  // stops first, and this starts once it's gone (so its end isn't taken
  // for this one's: see the runner's onExited).
  property var queued: null
  function run(command) {
    pageOpen = false
    if (runner.running) {
      queued = command
      runner.running = false
      pageGone()
      return
    }
    runner.command = command
    runner.running = true
  }
  function launch() {
    var command
    if (provider.cli === "google") {
      searchUrl = "https://www.google.com/search?q=" + encodeURIComponent(question)
      command = ["python3", ask.overviewScript]
        .concat(accountArgs())
        .concat([].concat.apply([], (ask.questionImages || []).map(function(f) { return ["--image", f] })))
        .concat([host.theme.isLight ? "--light" : "--dark", "--", question])
    } else if (provider.cli === "claude") {
      var claudeModel = String(ask.claudeModel || "haiku")
      command = ["claude", "-p",
        "--setting-sources", "", "--strict-mcp-config", "--tools", "",
        "--model", claudeModel, "--no-session-persistence",
        "--output-format", "stream-json", "--include-partial-messages", "--verbose",
        "--system-prompt", systemPrompt, question]
    } else if (provider.cli === "agy") {
      // No --dangerously-skip-permissions: like Claude (no tools) and Codex
      // (read-only), Gemini only answers; with an empty stdin nothing can
      // approve a tool call.
      var geminiModel = String(ask.geminiModel || "gemini-3.8-flash-low")
      var effort = /high/.test(geminiModel) ? "high" : /medium/.test(geminiModel) ? "medium" : "low"
      command = ["sh", "-c", 'command -v agy >/dev/null || { echo "Gemini CLI (agy) not found" >&2; exit 127; }; exec agy -p "$1" --model "$2" --effort "$3" --output-format stream-json --disable-slash-commands < /dev/null',
        "sh", systemPrompt + "\n\nQuestion: " + question, geminiModel, effort]
    } else {
      // Codex adds anything piped to it to the prompt and waits for the
      // pipe to close, so give it an empty stdin.
      var codexModel = String(ask.codexModel || "gpt-5.6-terra")
      command = ["sh", "-c", 'exec codex exec -m "$2" --json --skip-git-repo-check --ephemeral -s read-only "$1" < /dev/null',
        "sh", systemPrompt + "\n\nQuestion: " + question, codexModel]
    }
    run(command)
  }

  // Google's code colours, kept as they are, except any that would be hard to
  // read on the island's background (a "theme" look can be any colour):
  // that one is moved toward the island's text colour, step by step, only
  // until it reads (WCAG's 3:1 for highlighted text), so it keeps its hue.
  // The account searches go as, for overview.py: its --account argument
  // (none signed out), and the account itself (the first one when there's
  // none): its email, which Google's authuser takes and which stays that
  // account however Google numbers them.
  function accountArgs() { return ask.signedIn && ask.account ? ["--account", accountIndex()] : [] }
  function accountIndex() { return ask.account ? String(ask.account.email || ask.account.index) : "0" }
  function readable(colour) {
    var theme = host.theme, c = Qt.color(colour)
    for (var k = 0; k < 12 && theme.contrastRatio(c, theme.background) < 3; k++)
      c = Qt.tint(c, theme.withAlpha(theme.text, 0.15))
    return c
  }
  function readableColours(rich) {
    return String(rich).replace(/color:(#[0-9a-fA-F]{6})/g, function(all, hex) { return "color:" + readable(hex).toString() })
  }
  // The blocks as plain text (the answer's text: what marks it answered):
  // items as bullets, code indented.
  function plainText(list) {
    return (list || []).map(function(b) {
      if (b.kind === "item") return "    ".repeat(b.level || 0) + (b.marker || "•") + " " + b.text
      if (b.kind === "places") return (b.items || []).map(function(p) { return [p.name, p.rating ? "\u2605 " + p.rating : "", p.category, p.info, p.phoneLabel].filter(function(x) { return x }).join(" \u00b7 ") }).join("\n")
      if (b.kind === "products") return (b.items || []).map(function(p) { return p.title + (p.price ? " — " + p.price : "") + (p.store ? " (" + p.store + ")" : "") }).join("\n")
      if (b.kind === "code") return b.text.split("\n").map(function(l) { return "    " + l }).join("\n")
      if (b.kind === "file") return b.name || b.title || ""
      return b.text
    }).join("\n\n")
  }
  // An answer as text, as Google's own Copy has it: its words line by line
  // (lists as bullets), code as it is, a table's rows, a quiz whole (each
  // question, its options and hint, then the answer key), Google's choices,
  // places, products, videos and files by name; pictures left out.
  // Links as Google's Copy has them: a linked name with its address after
  // it ("Rome (https://…)"), each paragraph's sources after it, numbered
  // through the answer ("[1] (https://…)").
  function copyable(list) {
    var out = [], numbers = {}, next = 1
    function linked(b) {
      var line = b.text || "", from = 0
      ;(b.links || []).forEach(function(l) {
        if (!l.text || !l.href) return
        var at = line.indexOf(l.text, from)
        if (at < 0) return
        var put = l.text + " (" + l.href + ")"
        line = line.slice(0, at) + put + line.slice(at + l.text.length)
        from = at + put.length
      })
      ;(b.cites || []).forEach(function(c) {
        if (!c.href) return
        if (!numbers[c.href]) numbers[c.href] = next++
        line += " [" + numbers[c.href] + "] (" + c.href + ")"
      })
      return line
    }
    ;(list || []).forEach(function(b) {
      var k = b.kind
      if (k === "heading") { if (out.length) out.push(""); out.push(linked(b)) }
      else if (k === "item") out.push("    ".repeat(b.level || 0) + (b.marker || "\u2022") + " " + linked(b))
      else if (/^(text|quote|math)$/.test(k)) out.push(linked(b))
      else if (k === "code") { out.push(""); out.push(b.text); out.push("") }
      else if (k === "table") (b.rows || []).forEach(function(r) { out.push(r.join("\t")) })
      else if (k === "site") out.push(b.title + " (" + b.href + ")")
      // (The conditions now, then the week: "Mon: Cloudy, 26°/19°".)
      else if (k === "weather") {
        out.push(b.text)
        ;(b.days || []).forEach(function(d) { out.push(d.day + ": " + d.condition + ", " + d.high + "/" + d.low) })
      }
      else if (k === "quiz") {
        if (b.title) { out.push(""); out.push(b.title) }
        var qs = b.questions || []
        qs.forEach(function(q, i) {
          out.push("")
          out.push((i + 1) + ".")
          out.push(q.text)
          ;(q.options || []).forEach(function(o) { out.push(o.letter + ") " + o.text) })
          if (q.hint) { out.push("Hint:"); out.push(q.hint) }
        })
        if (qs.length) {
          out.push("")
          out.push("Answer key")
          out.push("")
          qs.forEach(function(q, i) {
            var right = (q.options || [])[q.answer]
            if (!right) return
            out.push((i + 1) + ". " + right.letter + ") " + right.text)
            if (right.feedback) out.push("\u2022 " + right.feedback)
          })
        }
      }
      else if (k === "choices") (b.questions || []).forEach(function(q) {
        out.push(q.text)
        ;(q.options || []).forEach(function(o) { out.push("\u2022 " + o) })
      })
      else if (k === "places") (b.items || []).forEach(function(p) {
        out.push([p.name, p.rating ? "\u2605 " + p.rating : "", p.category, p.info].filter(function(x) { return x }).join(" \u00b7 "))
      })
      else if (k === "products") (b.items || []).forEach(function(p) {
        out.push(p.title + (p.price ? " \u2014 " + p.price : "") + (p.store ? " (" + p.store + ")" : ""))
      })
      else if (k === "video") out.push(b.title + (b.href ? " (" + b.href + ")" : ""))
      else if (k === "file") out.push(b.name || b.title || "")
    })
    return out.join("\n").replace(/\n{3,}/g, "\n\n").trim()
  }
  function handleOverview(result) {
    // The account's conversations (the menu's, and the title): the page's
    // first ones merged into those loaded further down (see moreThreads).
    if (result.state === "redrawn") { redrawn(result); return }
    if (result.state === "forgot") { forgot(result.id, result.ok); return }
    if (result.state === "meta") {
      pageOpen = true
      takeThreads(result.threads || [], !!result.more)
      return
    }
    if (result.url) searchUrl = result.url
    if (result.state === "conversation") {
      if (resuming) { runner.write(resuming + "\n"); resuming = ""; return }
      loadConversation(result.turns)
      return
    }
    if (result.state === "generating") {
      // The answer so far, with the image's card where the image will be
      // (at the end, when Google hasn't placed it yet).
      var list = result.blocks || []
      if (!list.some(function(b) { return b.kind === "making" })) list = list.concat([{ kind: "making", text: "", cites: [] }])
      setBlocks(list)
      generating = true
      // (The island's own words: Google's are in the page's language.)
      generatingLabel = result.thinking ? "Thinking…" : ""
      return
    }
    generating = false
    if (result.state === "partial") {
      googleDone = !!result.done
      sources = (result.sources || []).filter(function(s) { return (s.link || s.href) && (s.site || s.title) })
      images = result.photos || []
      links = result.links || []
      streaming = true
      setBlocks(result.blocks || [])
      return
    }
    streaming = false
    if (result.state === "ok") {
      text = plainText(result.blocks)
      sources = (result.sources || []).filter(function(s) { return (s.link || s.href) && (s.site || s.title) })
      // The carousel's pictures, saved by overview.py.
      images = result.photos || []
      links = result.links || []
      setBlocks(result.blocks || [])
    } else if (result.state === "none") {
      text = "Google didn't answer this one."
      canRetry = true
    } else if (result.state === "timeout" || result.state === "failed") {
      // Google didn't answer (it gave up, or said so: its own words then).
      text = result.message || "Couldn't answer this one."
      canRetry = true
    } else if (result.state === "unreadable") {
      // Google answered, but its page changed beyond what the island reads:
      // the answer's a click away, in the browser.
      text = "Couldn't read Google's answer here. Open it in Google to see it."
    } else if (result.state === "signin") {
      // Google's own words, in the user's language; the island's if it has none.
      text = result.message || "Creating images needs a Google account. Sign in once, and this runs again."
      needsSignin = true
    } else if (result.state === "blocked") {
      showBlocked()
    } else if (result.state === "offline") {
      error = "No internet connection."
    } else if (result.state === "missing") {
      text = "Google's answers need WebKit, which isn't installed."
      needsWebkit = true
      // (Asked from the launcher too: shown as the hub's first message is,
      // the message up top, the notice in Google's place.)
      fromHub = true
    } else {
      error = String(result.error || "Couldn't search Google")
    }
    // An answer in a conversation that didn't come (a later one, or the
    // first of one begun in the hub): said in its place, the conversation
    // kept above it (Google's check keeps its Verify, below).
    if (inChat && !/^(ok|blocked|signin)$/.test(result.state)) failTurn(error || text)
    busy = false
    compose()
  }
  // A later answer that didn't come: why, in Google's place (see the
  // "notice" row), the conversation kept above it.
  property string turnNote: ""
  // Google didn't answer the message (see "timeout"): its notice offers to
  // send it again.
  property bool canRetry: false
  function retry() {
    if (busy) return
    canRetry = false
    turnNote = ""
    text = ""
    if (runner.running && turnIndex > 0) {
      busy = true
      compose()
      runner.write(lastCommand + "\n")
      attach()
    } else {
      // (The first message, or the page gone: asked anew, as it was.)
      var q = asked
      hub = inChat
      start(q)
    }
  }
  function failTurn(why) {
    error = ""
    text = why
    turnNote = why
    compose()
  }

  // The blocks, kept in blockModel by changing only what changed (each a
  // row of its JSON): blocks already shown stay as they are (their typing
  // carries on), new ones join at the end.
  ListModel { id: blockModel }
  function setBlocks(list) {
    blocks = list
    compose()
  }
  // The conversation as rows (blockModel's): each turn its message (the
  // user's, on the right), its photos and quick links, its blocks, and, a
  // turn done, its sources; the latest turn's sources close the answer
  // (see sourcesFooter). Each row carries its turn.
  function compose() {
    // (An opened conversation's still going in: the rest at once.)
    if (earlier.running || earlierWait.running) { earlierWait.stop(); earlier.stop(); earlierRows = []; landed.restart() }
    setRows(composedRows())
  }
  function composedRows() {
    var rows = []
    function turn(t, k) {
      rows.push({ kind: "asked", text: t.asked || "", pictures: t.pictures || [], turn: k })
      if ((t.photos || []).length) rows.push({ kind: "photos", photos: t.photos, turn: k })
      if ((t.links || []).length) rows.push({ kind: "links", links: t.links, turn: k })
      // (Each chart and weather card its place among its answer's own: see
      // press.)
      var nth = {}
      ;(t.blocks || []).forEach(function(b) {
        var place = /^(chart|weather)$/.test(b.kind) ? { nth: nth[b.kind] = (nth[b.kind] === undefined ? 0 : nth[b.kind] + 1) } : {}
        rows.push(Object.assign({}, b, { turn: k }, place))
      })
      if (k < turnIndex && t.note) rows.push({ kind: "notice", text: t.note, action: "", turn: k })
      else if (k < turnIndex) rows.push({ kind: "sources", sources: t.sources || [], blocks: (t.sources || []).length ? [] : t.blocks || [],
                                     copy: copyable(t.blocks), turn: k })
    }
    pastTurns.forEach(turn)
    turn({ asked: asked, pictures: turnIndex === 0 ? ask.questionImages || [] : askedPictures, blocks: blocks, photos: images, links: links }, turnIndex)
    // Google's check, a sign-in, a later answer that didn't come: said in
    // Google's place, its button (if it has one) with it.
    if (blocked || needsSignin || needsWebkit || turnNote)
      rows.push({ kind: "notice", text: turnNote || text, action: blocked ? "verify" : needsSignin ? "signin" : needsWebkit ? "webkit" : canRetry ? "retry" : "", turn: turnIndex })
    return rows
  }
  function setRows(list) {
    for (var i = 0; i < list.length; i++) {
      var json = JSON.stringify(list[i])
      if (i >= blockModel.count) blockModel.append({ json: json })
      else if (blockModel.get(i).json !== json) blockModel.setProperty(i, "json", json)
    }
    if (blockModel.count > list.length) blockModel.remove(list.length, blockModel.count - list.length)
  }
  // Typing: `html` cut after its first `count` letters (tags kept, those
  // left open closed), its last few fading in, newest faintest.
  readonly property int typingFade: 14
  function typeOut(html, count) {
    var out = "", seen = 0, open = [], i = 0
    var ink = host.theme.text
    while (i < html.length && seen < count) {
      var c = html[i]
      if (c === "<") {
        var end = html.indexOf(">", i)
        if (end < 0) break
        var tag = html.slice(i, end + 1)
        if (/^<\//.test(tag)) open.pop()
        else if (!/\/>$/.test(tag) && !/^<br/i.test(tag)) open.push(tag.match(/^<(\w+)/)[1])
        out += tag
        i = end + 1
        continue
      }
      var letter = c
      if (c === "&") {
        var semi = html.indexOf(";", i)
        if (semi > i && semi - i < 10) letter = html.slice(i, semi + 1)
      }
      var age = count - seen
      out += age <= typingFade
        ? '<span style="color:rgba(' + Math.round(ink.r * 255) + "," + Math.round(ink.g * 255) + "," + Math.round(ink.b * 255) + "," + (age / typingFade).toFixed(2) + ')">' + letter + "</span>"
        : letter
      seen++
      i += letter.length
    }
    while (open.length) out += "</" + open.pop() + ">"
    return out
  }
  function letterCount(html) {
    return String(html).replace(/<[^>]*>/g, "").replace(/&[^;\s]{1,8};/g, "x").length
  }
  function escaped(text) {
    return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>")
  }

  function handle(line) {
    var event
    if (google) {
      try { event = JSON.parse(line) } catch (e) { return }
      handleOverview(event)
      return
    }
    try { event = JSON.parse(line) } catch (e) {
      var trimmed = String(line || "").trim()
      if (trimmed && !text && /error|failed|denied|unauthorized|tier/i.test(trimmed)) {
        error = trimmed
        busy = false
      }
      return
    }
    if (event.type === "stream_event" && event.event && event.event.type === "content_block_delta"
        && event.event.delta && event.event.delta.type === "text_delta") {
      text += event.event.delta.text
    } else if (event.event === "step_update" && event.step_update && event.step_update.text_delta) {
      text += event.step_update.text_delta
    } else if (event.event === "result" && event.result) {
      if (event.result.status && event.result.status !== "SUCCESS") {
        error = String(event.result.error || event.result.response || "Gemini couldn't answer")
      } else if (event.result.response) {
        text = String(event.result.response)
      }
      busy = false
    } else if (event.event === "error") {
      error = String(event.error || "Gemini couldn't answer")
      busy = false
    } else if (event.type === "result") {
      if (event.is_error) error = String(event.result || "Claude couldn't answer")
      else if (!text) text = String(event.result || "")
      busy = false
    } else if (event.type === "item.completed" && event.item && event.item.type === "agent_message") {
      text = String(event.item.text || "")
    } else if (event.type === "turn.completed") {
      busy = false
    } else if (event.type === "error" || event.type === "turn.failed") {
      error = String((event.error && event.error.message) || event.message || "Couldn't get an answer")
      busy = false
    }
  }

  Process {
    id: runner
    workingDirectory: "/tmp"
    // (Google's search, a quiz on its page, takes "another" here; the
    // AIs' tools get none: one would wait on it.)
    stdinEnabled: answer.google
    stdout: SplitParser { onRead: function(line) { answer.handle(line) } }
    stderr: StdioCollector { id: runnerErr; waitForEnd: true }
    onExited: function(code) {
      // The one before, stopped for this: now it's gone, this starts.
      if (answer.queued) {
        runner.command = answer.queued
        answer.queued = null
        runner.running = true
        return
      }
      // Google's search ending without its answer (stopped, or failed):
      // said in the log, for working out why.
      if (answer.google && answer.busy)
        console.warn("[ask] Google's search ended without its answer (exit " + code + "): "
          + String(runnerErr.text || "").trim().split("\n").slice(-3).join(" | "))
      if (answer.busy && !answer.text && !answer.error) {
        var why = code === 0 ? "No answer came back" : (String(runnerErr.text || "").trim().split("\n").pop() || "Couldn't get an answer")
        if (answer.google && answer.inChat) answer.failTurn(why)
        else answer.error = why
      }
      answer.busy = false
    }
  }

  Process { id: helper }
  // The account's conversations further down (the menu's list scrolled to
  // its end): from the conversation's page (`pageOpen`), else a page of
  // their own (see overview.py's MORE_THREADS), 20 more at a time.
  property bool pageOpen: false
  property bool threadsLoading: false
  readonly property int threadsTotal: threads.length && threads[0].of ? threads[0].of : 0
  // (Asked for more and none came: the end, whatever Google's count says.)
  property bool threadsEnded: false
  readonly property bool moreThreadsThere: !threadsEnded && (threadsTotal ? threads.length < threadsTotal : threads.length >= 10)
  // On their way (more of them, or the first: the search's page still
  // coming), for the menu's dots.
  readonly property bool threadsComing: threadsLoading
    || (!threads.length && google && ask.signedIn && session && !pageOpen && !hub)
  function moreThreads() {
    if (threadsLoading || !moreThreadsThere || !google || !ask.signedIn) return
    var count = String(threads.length + 20)
    threadsLoading = true
    if (pageOpen && runner.running) runner.write("threads " + count + "\n")
    else {
      threadsJob.command = ["python3", ask.overviewScript, "--threads", accountIndex(), count]
      threadsJob.running = true
    }
  }
  // A button of Google's own pressed on its page, kept open while the
  // conversation is: a finance chart's period (see google/ChartBlock,
  // overview.py's "period"), a weather card's day (google/WeatherCard,
  // "day"). The block is read anew then and put in its place. One at a
  // time; meanwhile that block dims, the dots over it.
  readonly property bool pageLive: google && pageOpen && runner.running
  // The block being redrawn ("<kind>:<turn>:<its place among its kind>").
  property string redrawing: ""
  function press(kind, turn, index, command, value) {
    if (!pageLive || redrawing) return
    redrawing = kind + ":" + turn + ":" + index
    runner.write(command + " " + turn + " " + index + " " + value + "\n")
  }
  function redrawn(result) {
    redrawing = ""
    if (!result.block) return
    var swap = function(list) {
      var n = 0
      return list.map(function(b) { return b.kind === result.kind && n++ === result.index ? result.block : b })
    }
    if (result.turn === turnIndex) blocks = swap(blocks)
    else if (result.turn < pastTurns.length) {
      var past = pastTurns.slice()
      past[result.turn] = Object.assign({}, past[result.turn], { blocks: swap(past[result.turn].blocks || []) })
      pastTurns = past
    }
    compose()
  }
  // Deleted, on Google (the menu's trash): each clicked waits in turn, its
  // row staying, marked, till Google's done it, then going (the open one:
  // off to the hub then); not done, it's as it was. Done on the open
  // conversation's page when there is one (quick; see overview.py's
  // FORGET_THREAD), else on a page of its own (--forget), kept open for
  // the ones after it.
  property var forgetQueue: []
  // (On the page: its end, the page closing, starts it anew on its own.)
  property bool forgetOnPage: false
  // Deleted, for good: kept out of any list Google sends a moment late.
  property var forgotten: ({})
  function forgetThread(id) {
    if (forgetQueue.indexOf(id) >= 0 || !threads.some(function(t) { return t.id === id })) return
    forgetQueue = forgetQueue.concat([id])
    if (forgetQueue.length === 1) tellForget(id)
  }
  // The page closed (the answer gone, another search): a deletion it was
  // doing, done anew on a page of its own.
  function pageGone() {
    if (!forgetOnPage || !forgetQueue.length) return
    forgetOnPage = false
    tellForget(forgetQueue[0])
  }
  function tellForget(id) {
    forgetOnPage = pageOpen && runner.running
    if (forgetOnPage) runner.write("forget " + id + "\n")
    else if (forgetJob.running && forgetJobOpen) {
      forgetJobFor = id
      forgetJob.write(id + "\n")
    } else if (!forgetJob.running) {
      forgetJobFor = id
      forgetJobOpen = true
      forgetJob.command = ["python3", ask.overviewScript, "--forget", accountIndex(), id]
      forgetJob.running = true
    }
  }
  function forgot(id, ok) {
    if (forgetQueue[0] !== id) return
    forgetOnPage = false
    // (Gone from the list before off the queue: its row never shown
    // undimmed again on its way out.)
    var wasOpen = false
    if (ok) {
      var gone = Object.assign({}, forgotten)
      gone[id] = true
      forgotten = gone
      wasOpen = threads.some(function(t) { return t.id === id && t.current })
      threads = threads.filter(function(t) { return t.id !== id })
    }
    forgetQueue = forgetQueue.slice(1)
    if (wasOpen) enterHub()
    // None left: the page of its own let go.
    if (!forgetQueue.length && forgetJob.running && forgetJobOpen) {
      forgetJobOpen = false
      forgetJob.write("done\n")
    }
    if (forgetQueue.length) Qt.callLater(function() { if (answer.forgetQueue.length) answer.tellForget(answer.forgetQueue[0]) })
  }
  // The one a page of its own is deleting; open: it takes more.
  property string forgetJobFor: ""
  property bool forgetJobOpen: false
  Process {
    id: forgetJob
    stdinEnabled: true
    // Ended: its one, if it didn't say, not done; the next, if one waits
    // for this page to be free, started.
    onExited: Qt.callLater(function() {
      var was = answer.forgetJobFor
      answer.forgetJobFor = ""
      answer.forgetJobOpen = false
      if (forgetJob.running || answer.forgetOnPage || !answer.forgetQueue.length) return
      if (answer.forgetQueue[0] === was) answer.forgot(was, false)
      else answer.tellForget(answer.forgetQueue[0])
    })
    stdout: SplitParser {
      onRead: function(line) {
        var result
        try { result = JSON.parse(line) } catch (e) { return }
        if (result.state === "forgot") answer.forgot(result.id, result.ok)
      }
    }
  }
  // `more`: the ones asked for (see moreThreads), else the page's first ten
  // (Google naming the conversation, say), told on their own.
  function takeThreads(list, more) {
    var before = threads.length
    var fetching = more && threadsLoading
    if (more) threadsLoading = false
    if (!list.length) { if (fetching) threadsEnded = true; return }
    var ids = {}
    list.forEach(function(t) { ids[t.id] = true })
    list = list.filter(function(t) { return !answer.forgotten[t.id] })
    // (A shorter list, the page's first ten: the rest kept after it.)
    threads = list.concat(threads.filter(function(t) { return !ids[t.id] }).map(function(t) {
      return { id: t.id, title: t.title, current: false, of: t.of }
    }))
    if (fetching && threads.length <= before) threadsEnded = true
  }
  // The account's conversations, for the menu, when no page of Google's is
  // open to tell them (its search ended: see overview.py --threads).
  Process {
    id: threadsJob
    onExited: answer.threadsLoading = false
    stdout: SplitParser {
      onRead: function(line) {
        var result
        try { result = JSON.parse(line) } catch (e) { return }
        if (result.state === "meta") answer.takeThreads(result.threads || [], !!result.more)
      }
    }
  }
  // The menu opened with no list, no page of Google's open to tell it (the
  // hub): fetched on its own.
  Connections {
    target: conversationMenu
    function onMenuOpenChanged() {
      if (conversationMenu.menuOpen && !answer.threads.length && !answer.pageOpen && answer.ask.signedIn && !threadsJob.running) {
        answer.threadsLoading = true
        threadsJob.command = ["python3", answer.ask.overviewScript, "--threads"].concat(answer.ask.account ? [answer.accountIndex()] : [])
        threadsJob.running = true
      }
    }
  }
  // Google's check (overview.py --verify), for the account and look the
  // search goes as: hidden unless Google asks; let through, it reads the
  // answer itself, in the same page (Google's pass holds for the address it
  // was given at), and the answer comes as a search's does.
  Process {
    id: verifier
    command: ["python3", answer.ask.overviewScript, "--verify"]
      .concat(answer.accountArgs())
      .concat([answer.host.theme.isLight ? "--light" : "--dark", "--", answer.question])
    stdout: SplitParser {
      onRead: function(line) {
        var result
        try { result = JSON.parse(line) } catch (e) { return }
        if (result.state === "verified") answer.verified = true
        // Google's check shown in a window: the island out of its way (at
        // rest, ringed while it waits; never over the window).
        else if (result.state === "checking") { answer.checkShown = true; answer.host.view = "rest" }
      }
    }
    // Let through: asked again (see verify); not (the check closed):
    // Google's check again. Either way the island has the keyboard back,
    // and, stepped aside for the check, opens again.
    onExited: {
      answer.handOver(false)
      if (!answer.verified) showBlocked()
      else if (answer.verifyThread) answer.resume()
      else answer.start(answer.question)
      answer.verified = false
      if (answer.checkShown) answer.host.view = "answer"
      answer.checkShown = false
    }
  }
  property bool verified: false
  property bool checkShown: false
  function showBlocked() {
    busy = false
    text = turnIndex > 0 ? "Google wants to check it's you. Verify once, and your message goes again."
      : "Google wants to check it's you. Verify once, and the search runs again."
    blocked = true
    compose()
  }
  // While Google's check may be up (the island on its dots), the island
  // lets go of the keyboard and the rest of the screen (the check wants
  // clicks, maybe typing): a click on it doesn't close the island. Taken
  // back after.
  function handOver(away) {
    if (!surface) return
    surface.wantsKeyboard = !away
    surface.closesOnOutsideClick = !away
  }
  // Copies a picture (a file the search kept) to the clipboard, as an image
  // of its own type.
  function copyImage(file) {
    helper.command = ["sh", "-c", 'wl-copy --type "$(file -b --mime-type "$1")" < "$1"', "sh", file]
    helper.startDetached()
  }
  // (The Downloads folder, as $d, made if it isn't there: the user's own,
  // else ~/Downloads.)
  readonly property string downloadsFolder: 'd=$(xdg-user-dir DOWNLOAD 2>/dev/null); [ -n "$d" ] && [ "$d" != "$HOME" ] || d="$HOME/Downloads"; mkdir -p "$d"; '
  // Saves a picture (a file the search kept) to the Downloads folder, named
  // by the time, with its type's extension.
  function saveImage(file) {
    helper.command = ["sh", "-c", downloadsFolder
      + 'case $(file -b --mime-type "$1") in image/png) e=png;; image/webp) e=webp;; *) e=jpg;; esac; '
      + 'cp "$1" "$d/google-image-$(date +%Y%m%d-%H%M%S).$e"', "sh", file]
    helper.startDetached()
  }
  // Saves a file Google made to the Downloads folder under its own name
  // ("name (2).csv" when that's taken): copied from where the search kept
  // it, or, too large to fetch ahead (see overview.py's FILE_MAX), fetched
  // from Google's link.
  function saveFile(file, name) { saveToDownloads('cp "$1" "$to"', file, name) }
  function saveFromUrl(url, name) { saveToDownloads('curl -sfL -o "$to.part" -- "$1" && mv "$to.part" "$to" || rm -f "$to.part"', url, name) }
  function saveToDownloads(how, from, name) {
    helper.command = ["sh", "-c", downloadsFolder
      + 'base="${2%.*}"; ext="${2##*.}"; [ "$ext" = "$2" ] && ext="" || ext=".$ext"; to="$d/$2"; n=2; '
      + 'while [ -e "$to" ]; do to="$d/$base ($n)$ext"; n=$((n+1)); done; ' + how, "sh", from, name || "file"]
    helper.startDetached()
  }
  // A file's type as files show in file managers: its glyph (Material
  // Design Icons) and colour.
  function fileLook(type) {
    if (type === "pdf") return { glyph: "󰈦", color: "#e5534b" }
    if (/^(docx?|odt|rtf)$/.test(type)) return { glyph: "󰈬", color: "#4c8bf5" }
    if (/^(xlsx?|ods|csv|tsv)$/.test(type)) return { glyph: "󰈛", color: "#34a853" }
    if (/^(pptx?|odp)$/.test(type)) return { glyph: "󰈧", color: "#f29900" }
    if (/^(md|markdown|txt)$/.test(type)) return { glyph: "󰈙", color: host.theme.secondary }
    return { glyph: "󰈮", color: host.theme.secondary }
  }
  // "PDF · 13 KB · 3 pages".
  function fileDetails(file) {
    var n = file.size || 0
    var size = !(n > 0) ? "" : n < 1024 ? n + " B" : n < 1048576 ? (n / 1024).toFixed(n < 10240 ? 1 : 0) + " KB" : (n / 1048576).toFixed(1) + " MB"
    var bits = [String(file.type || "").toUpperCase(), size]
    var p = file.preview
    if (p && p.kind === "pages" && p.count > 0) bits.push(p.count === 1 ? "1 page" : p.count + " pages")
    return bits.filter(function(x) { return x }).join(" · ")
  }
  // A file looked at: in the island whenever it can show it (a picture in
  // the image viewer; a file it reads, in the file viewer: see
  // overview.py's file_preview); else in the user's own app for it (see
  // openOutside). `file`: one Google made (its preview read already), or
  // an attached one's path (previewed now).
  function openFile(file) {
    if (!file) return
    if (typeof file === "string") {
      if (Pictures.isPicture(file)) { expandedImage = file; return }
      previewJob.command = ["python3", ask.overviewScript, "--preview", file]
      previewJob.running = true
      return
    }
    if (file.preview || String(file.type || "").toLowerCase() === "pdf") previewedFile = file
    else openOutside(file.path)
  }
  Process {
    id: previewJob
    stdout: StdioCollector {
      onStreamFinished: {
        var got = null
        try { got = JSON.parse(String(text || "").trim().split("\n").pop()) } catch (e) {}
        if (!got) return
        got.attached = true
        // (A PDF goes to the viewer even without pictures of its pages: it
        // draws it natively, or else hands it on: see FileViewer.)
        if (got.preview || got.type === "pdf") answer.previewedFile = got
        else answer.openOutside(got.path)
      }
    }
  }
  // In the user's own app for it: the one there is (the system's
  // recommended ones for its type), straight away; with several (or none),
  // the system's chooser asks. The island steps aside
  // meanwhile: the answer (or the hub, as it was) to the background, as
  // the `answer` keybinding sends it, to be opened again by it.
  // As a preview (see search/outside.sh: its window floated, centred), the
  // island down to the dots meanwhile, held, the keyboard let go; back as
  // it was once that window closes.
  function openOutside(path) {
    if (!path || fileOpener.running) return
    fileOpener.path = path
    fileOpener.command = ["sh", ask.overviewScript.replace(/overview\.py$/, "outside.sh"), path]
    fileOpener.running = true
    elsewhere = true
    handOver(true)
  }
  Process {
    id: fileOpener
    property string path: ""
    // Several apps for it (or none): the system's chooser asks.
    stdout: SplitParser {
      onRead: function(line) { if (String(line).trim() === "ask") Qt.openUrlExternally("file://" + fileOpener.path) }
    }
    onExited: {
      answer.elsewhere = false
      answer.handOver(false)
      Qt.callLater(function() { replyField.forceActiveFocus() })
    }
  }
  // The files a search fetched (see overview.py's FILES) go with its
  // answer: when it closes, or another search starts.
  Process { id: fileSweeper }
  function clearFiles() {
    fileSweeper.command = ["sh", "-c", 'd="${XDG_RUNTIME_DIR:-/tmp}/island-files"; [ -d "$d" ] && find "$d" -mindepth 1 -maxdepth 1 -exec rm -rf {} +']
    fileSweeper.startDetached()
  }
  // Searched again as another account; one picked while the account menu
  // is open (the one in use taken off) once it closes, so nothing jumps
  // under it.
  property string searchedAs: ""
  function followAccount() {
    var now = ask.account ? ask.account.email : ""
    if (now === searchedAs || accountButton.menuOpen) return
    searchedAs = now
    if (active && google && question) start(question)
  }
  Connections {
    target: answer.ask
    function onAccountChanged() { answer.followAccount() }
  }
  Connections {
    target: accountButton
    function onMenuOpenChanged() { answer.followAccount() }
  }
  // Verify: the island stays, its dots up, while Google's check runs (in a
  // window on its own workspace only if Google asks; see overview.py's
  // verify). Let through: the first answer asked again; a later one (the
  // check came on the conversation's page, on a reply), the conversation
  // opened again and the message sent once more (see resume).
  property string verifyThread: ""
  function verify() {
    if (verifier.running) return
    var open = threads.filter(function(t) { return t.current })[0]
    verifyThread = turnIndex > 0 && open ? open.id : ""
    blocked = false
    text = ""
    turnNote = ""
    canRetry = false
    busy = true
    compose()
    handOver(true)
    verifier.running = true
  }
  // Through Google's check: the conversation, open again on a page of its
  // own (shown as it is: see handleOverview's "conversation"), and the
  // last message sent on it again.
  property string resuming: ""
  function resume() {
    resuming = lastCommand
    run(["python3", ask.overviewScript]
      .concat(accountArgs())
      .concat(["--thread", verifyThread, host.theme.isLight ? "--light" : "--dark"]))
  }
  function copy() { copyText(text) }
  // The answer's text picked out: its block (one at a time), and a pill
  // beside its end once the drag settles, to copy it or search it anew.
  // A selection across the whole answer (see blockList's drag): from one
  // point to another ({i: block, p: place in it}), the text in between
  // picked out block by block: the words of text, headings, items; code
  // whole (marked); tables, maps, pictures, cards, quizzes left out.
  property var selFrom: null
  property var selTo: null
  property string selection: ""
  // Where the selection ends, in the answer: its pill shows there.
  property point selectionTip: Qt.point(0, 0)
  // The whole blocks in it (code), as marks over them.
  property var selectionMarks: []
  Timer { id: selectionSettled; interval: 350 }
  // The block and place under a point (in blockList): before a block (the
  // gap above it), its start; past the last, the last one's end; on a
  // block without words, its start or end (the nearer).
  function selectionAt(pt) {
    var last = null
    for (var i = 0; i < blockRepeater.count; i++) {
      var it = blockRepeater.itemAt(i)
      if (!it || !it.visible) continue
      if (pt.y < it.y) return { i: i, p: 0 }
      if (pt.y <= it.y + it.height) {
        if (it.textEdit) {
          var q = it.textEdit.mapFromItem(blockList, pt.x, pt.y)
          return { i: i, p: it.textEdit.positionAt(q.x, q.y) }
        }
        return { i: i, p: pt.y < it.y + it.height / 2 ? 0 : 1 }
      }
      last = { i: i, p: it.textEdit ? it.textEdit.length : 1 }
    }
    return last
  }
  function showSelection() {
    var a = selFrom, b = selTo
    if (!a || !b) return
    if (b.i < a.i || (b.i === a.i && b.p < a.p)) { var t = a; a = b; b = t }
    var parts = [], marks = [], tip = null
    for (var i = 0; i < blockRepeater.count; i++) {
      var it = blockRepeater.itemAt(i)
      if (!it) continue
      var within = i >= a.i && i <= b.i
      if (it.textEdit) {
        var from = i === a.i ? a.p : 0, to = i === b.i ? b.p : it.textEdit.length
        if (!within || to <= from) { it.textEdit.deselect(); continue }
        it.textEdit.select(from, to)
        // (What shows picked, as is: getText can drop a letter at a bold
        // word's edge in rich text.)
        // (A list's mark, spaced with non-breaking spaces to show, as
        // "• " in plain text.)
        var picked = it.textEdit.selectedText.replace(/[\u2029\u2028]/g, "\n").replace(/\u00a0/g, " ")
        if (it.kind === "item") picked = picked.replace(/^(\S+) {2}/, "$1 ")
        parts.push({ text: picked, item: it.kind === "item" })
        var r = it.textEdit.positionToRectangle(to)
        tip = it.textEdit.mapToItem(answer, r.x, r.y + r.height)
      } else if (it.wholeCopy && within && !(i === a.i && a.p === 1) && !(i === b.i && b.p === 0)) {
        parts.push({ text: it.plainCopy(), item: false })
        marks.push({ x: it.x, y: it.y, width: it.width, height: it.height })
        tip = it.mapToItem(answer, it.width / 2, it.height)
      }
    }
    // Paragraphs apart by a blank line; a list's items, a line each.
    var text = ""
    parts.forEach(function(part, k) {
      if (k > 0) text += part.item && parts[k - 1].item ? "\n" : "\n\n"
      text += part.text
    })
    selectionMarks = marks
    selection = text
    if (tip) selectionTip = tip
    selectionSettled.restart()
  }
  // A double click on a block's words: the word under it.
  function selectWordAt(index, edit, x, y) {
    clearSelection()
    edit.cursorPosition = edit.positionAt(x, y)
    edit.selectWord()
    selFrom = { i: index, p: edit.selectionStart }
    selTo = { i: index, p: edit.selectionEnd }
    showSelection()
  }
  function clearSelection() {
    for (var i = 0; i < blockRepeater.count; i++) {
      var it = blockRepeater.itemAt(i)
      if (it && it.textEdit) it.textEdit.deselect()
    }
    selFrom = null
    selTo = null
    selectionMarks = []
    selection = ""
  }
  function copyText(t) {
    helper.command = ["wl-copy", "--", t]
    helper.startDetached()
  }
  // In the user's own default browser: the window already open, or the first
  // empty workspace (see search/open.py).
  function openUrl(url) {
    if (!url) return
    helper.command = ["python3", ask.openScript, url]
    helper.startDetached()
    host.view = "rest"
  }

  readonly property bool thinking: busy && !text && !error && !generating && !streaming
  // While it thinks, the island at its resting height, only wider; then wide
  // enough for the answer.
  // (The hub a fifth narrower than a conversation: it widens into one as
  // its first message goes.)
  readonly property int surfaceWidth: waiting ? 220 : hub ? 680 : google ? 780 : 580
  // (Its reply box growing and shrinking: the island follows softly.)
  readonly property bool surfaceCalm: google && !waiting
  readonly property int surfacePadding: waiting ? 0 : 28
  // Google's full answer takes the island's usual corners (0: the default);
  // the dots while it thinks and the AIs' answers keep rounder ones.
  readonly property int surfaceRadius: google && !waiting ? 0 : 44
  HoverHandler { id: hover }

  ColumnLayout {
    id: layout
    anchors.left: parent.left
    anchors.right: parent.right
    spacing: 14


    // Google: the conversations' menu on the left (see
    // google/ConversationMenu), the conversation's name in the middle
    // (Google's, once it's named it; what was asked till then), and the
    // Google account it goes as on the right (see google/AccountButton).
    RowLayout {
      id: answerHeader
      visible: answer.google && !answer.waiting
      Layout.fillWidth: true
      Layout.bottomMargin: 2
      // A little into the island's margin, as far on either side.
      Layout.rightMargin: -8
      Layout.leftMargin: -8
      // Over the answer below, for the menus that open down onto it.
      z: 10
      spacing: 10
      ConversationMenu { id: conversationMenu; answer: answerView }
      Text {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        // (The hub's greeting here too, larger: see hubTop.)
        text: answer.title
        elide: Text.ElideRight
        maximumLineCount: 1
        color: answer.host.theme.text
        font.family: answer.host.theme.textFontFamily
        font.pixelSize: answer.hub ? answer.host.theme.size.title2 : answer.host.theme.size.body
        font.weight: answer.hub ? Font.Normal : Font.DemiBold
        // (Only while open: opening, it's the new one at once, not the
        // last one first.)
        Behavior on text { enabled: answer.active; SequentialAnimation {
          NumberAnimation { target: titleFade; property: "opacity"; to: 0; duration: answer.host.theme.scaled(120) }
          PropertyAction {}
          NumberAnimation { target: titleFade; property: "opacity"; to: 1; duration: answer.host.theme.scaled(180) }
        } }
        id: titleFade
      }
      AccountButton { id: accountButton; answer: answerView }
    }

    // The hub's room for its greeting and ways to begin (see hubTop, over
    // it): gone at once as its first message goes, the conversation taking
    // its place while they fade where they were.
    Item {
      id: hubSpace
      visible: answer.hub && !answer.elsewhere
      Layout.fillWidth: true
      Layout.preferredHeight: hubTop.implicitHeight
    }

    // Thinking, for the first answer (searching, Google's check, a
    // conversation opening): the dots alone, at the island's resting
    // height. Closed, the search goes on in the background (see
    // onActiveChanged); a right click on them stops it for good.
    Item {
      visible: answer.waiting
      Layout.fillWidth: true
      Layout.preferredHeight: answer.host.clockHeight
      ThinkingDots { anchors.centerIn: parent; running: answer.waiting && answer.active }
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        enabled: answer.busy && !answer.elsewhere
        onClicked: answer.cancelSearch()
      }
    }

    // The answer in large type, like Siri; it grows as words stream in.
    Flickable {
      id: scroller
      // Google's long answers: a thin, quiet bar that stays shown (it's for
      // using, not just a hint), clear of the text (see the body's width).
      // Its bar, out in the island's margin on the right (see scrollLane):
      // the answer's column is as wide as the reply box, nothing beside it.
      OverlayScrollbar {
        flickable: scroller; parent: scrollLane; theme: answer.host.theme
        alwaysShown: answer.google
        // A little air above and below, so it doesn't run into the ends.
        anchors.topMargin: answer.google ? 4 : 0
        anchors.bottomMargin: answer.google ? 4 : 0
        restThickness: answer.google ? 3 : 6
        engagedThickness: answer.google ? 5 : 9
        restAlpha: answer.google ? 0.22 : 0.4
      }
      opacity: answer.waiting ? 0 : 1
      // (Nothing to show in the hub.)
      visible: opacity > 0.01 && !answer.hub
      Behavior on opacity { id: opacityMotion; MotionAnimation { theme: answer.host.theme; pace: towards(opacityMotion.targetValue, answer.waiting ? "exit" : "fade"); curve: "fade" } }
      Layout.fillWidth: true
      // (The list's height where its last item lies, after the rows shown:
      // its own implicit height can fall short of them, a conversation's
      // rows coming and going; its children's rect counts rows not shown
      // yet, waiting their turn to be written out.)
      readonly property real shownHeight: blockList.visible ? turnRoom.y + turnRoom.height : body.implicitHeight
      // How tall it is: an answer scrolls past `usual`; one to see whole
      // (an image Google made, a quiz played on screen, choices) grows the
      // island to it, up to the screen's height. The first answer: as tall
      // as it is, up to that. A later one (see attached): `usual`, or, to
      // see whole, its turn's height (its message and answer), between
      // `usual` and the screen's.
      readonly property real usual: 460
      readonly property bool whole: answer.madeImage || answer.playable
      readonly property real most: Screen.height - 220
      // The latest turn's height, from its message to the answer's end.
      readonly property real tail: answer.turnTop >= 0 ? turnRoom.y - answer.turnTop : 0
      // From its message to the end of its block to see whole.
      readonly property real from: !answer.inChat ? 0 : Math.max(0, answer.turnTop)
      readonly property real wholeHeight: answer.grower ? answer.grower.y + answer.grower.height - from + blockList.spacing : 0
      readonly property bool grows: whole && !!answer.grower
      readonly property real grown: Math.max(usual, Math.min(most, wholeHeight))
      readonly property real view: !answer.inChat ? Math.min(shownHeight, grows ? grown : usual)
        : grows ? grown : usual
      // Reaching under the whole reply box (see replyBar) in opaque mode, with
      // as much room after the answer. In Liquid Glass mode the reply bar is
      // translucent, so stop the scroller cleanly above it instead.
      readonly property real under: (replyBar.visible && !answer.host.theme.isLiquidGlass) ? replyBar.Layout.preferredHeight : 0
      // The reply box grown past a line (more lines, pictures): up into the
      // answer, the island's height kept.
      readonly property real boxGrown: replyBar.visible ? replyBar.Layout.preferredHeight - (replyBar.button + 2 * replyBar.pad) : 0
      Layout.preferredHeight: Math.max(0, view - boxGrown) + under
      contentHeight: shownHeight + under
      // A mouse drag selects the answer's text rather than moving it (the
      // wheel, a touchpad and touch still scroll).
      acceptedButtons: Qt.NoButton
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      // Along with the sources list opening: its time and curve.
      NumberAnimation {
        id: revealSourcesGlide
        target: scroller
        property: "contentY"
        duration: sourcesFooter.revealTime
        easing.type: Easing.InOutCubic
        function glideTo(y) { to = y; restart() }
      }
      // Scrolled as Settings' pages are: Qt's own scrolling, latched to the
      // answer (see WheelLatch) so a carousel or a code card passing under
      // the pointer doesn't take the scroll mid-way.
      WheelLatch { id: answerLatch; flickable: scroller; parent: scroller; handOffAtEnds: true }
      // Scrolled by hand: the view's the user's (see attached); back at the
      // end of an answer that follows, it follows again.
      Connections {
        target: answerLatch
        function onWheel() { answer.detach() }
      }
      onContentYChanged: if (!answer.attached && !answer.makingTurn && !viewGlide.running && contentY >= maxY - 2 && answer.session) answer.attached = true
      // (Next moment: its end, maxY, is worked out from them after this;
      // a conversation landing (rows going in above): held at its end in
      // the same frame, never seen jumping.)
      function holdEnd() {
        if (!answer.landing || !answer.attached) return false
        viewGlide.stop()
        contentY = Math.max(0, contentHeight - height)
        return true
      }
      onContentHeightChanged: if (!holdEnd()) Qt.callLater(answer.keepInView)
      onHeightChanged: if (!holdEnd()) Qt.callLater(answer.keepInView)
      // The view moving by itself (see attached).
      NumberAnimation { id: viewGlide; target: scroller; property: "contentY"; duration: answer.host.theme.scaled(260); easing.type: Easing.OutCubic }
      // More below what's shown (scrolled up, or a quiz kept in view with
      // more after it): an arrow over the answer's foot, down to its end
      // (see toBottom).
      Rectangle {
        id: downArrow
        parent: scroller
        // (Not while it follows the answer down: it's on its way there.)
        readonly property bool shown: answer.google && !answer.waiting && scroller.maxY - scroller.contentY > 24
          && !(answer.attached && !answer.makingTurn)
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        // (Clear of the reply box, over the answer's foot.)
        anchors.bottomMargin: 10 + scroller.under
        z: 30
        width: 36
        height: 36
        radius: 18
        color: arrowHover.hovered ? answer.host.theme.solid("stronger") : answer.host.theme.solid("raised")
        Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
        border.width: 1
        border.color: answer.host.theme.hairline
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { id: arrowFade; MotionAnimation { theme: answer.host.theme; pace: towards(arrowFade.targetValue, downArrow.shown ? "standard" : "exit"); curve: "fade" } }
        scale: (shown ? 1 : 0.8) * (arrowMouse.pressed ? 0.92 : 1)
        Behavior on scale { id: arrowScale; MotionAnimation { theme: answer.host.theme; pace: towards(arrowScale.targetValue, arrowMouse.pressed ? "press" : "standard") } }
        Chevron {
          anchors.centerIn: parent
          anchors.verticalCenterOffset: 1
          theme: answer.host.theme
          angle: 90
          color: answer.host.theme.text
          pixelSize: answer.host.theme.px(15)
        }
        HoverHandler { id: arrowHover; cursorShape: Qt.PointingHandCursor }
        MouseArea {
          id: arrowMouse
          anchors.fill: parent
          onClicked: answer.toBottom()
        }
      }
      readonly property real maxY: Math.max(0, contentHeight - height)
      // Straight to a place (a new answer).
      function scrollTo(y) { contentY = Math.max(0, Math.min(maxY, y)) }
      function glideTo(y) {
        keyGlide.stop()
        keyGlide.to = Math.max(0, Math.min(maxY, y))
        keyGlide.start()
      }
      // From the keyboard: gliding there, presses in a row adding up.
      NumberAnimation { id: keyGlide; target: scroller; property: "contentY"; duration: answer.host.theme.scaled(150); easing.type: Easing.OutCubic }
      function glideBy(dy) {
        answer.detach()
        var from = keyGlide.running ? keyGlide.to : contentY
        keyGlide.stop()
        keyGlide.to = Math.max(0, Math.min(maxY, from + dy))
        keyGlide.start()
      }
      Text {
        id: body
        visible: !blockList.visible
        width: scroller.width
        // Plain text, like Siri; strip any Markdown the model slips in, and
        // Codex's web-search citation markers (wrapped in private-use
        // characters, e.g. "citeturn2search1").
        text: answer.error || answer.text.replace(/[^]*/g, "").replace(/[-]/g, "")
          .replace(/\*\*(.+?)\*\*/g, "$1").replace(/__(.+?)__/g, "$1")
          .replace(/`([^`]+)`/g, "$1").replace(/^#+\s*/gm, "").replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
          .replace(/[ \t]+$/gm, "").trim()
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: answer.error ? answer.host.theme.urgent : answer.host.theme.text
        font.family: answer.host.theme.textFontFamily
        // Google's overviews run long: smaller type than an AI's short answer.
        readonly property int size: answer.google ? answer.host.theme.size.title3 : answer.host.theme.size.title1
        font.pixelSize: size
        font.letterSpacing: answer.host.theme.tracking(answer.host.theme.textFontFamily, size)
        lineHeight: answer.google ? 1.2 : 1.1
      }

      // The selection's whole blocks (code), marked.
      Item {
        x: blockList.x
        y: blockList.y
        z: 1
        Repeater {
          model: answer.selectionMarks
          delegate: Rectangle {
            required property var modelData
            x: modelData.x - 4
            y: modelData.y - 4
            width: modelData.width + 8
            height: modelData.height + 8
            radius: 14
            color: answer.host.theme.withAlpha(answer.host.theme.text, 0.12)
          }
        }
      }
      // Google: block by block, like the search page: headings, paragraphs,
      // bullets and code, each followed by a chip for its sources ("Wikipedia
      // +2"), which opens the first of them.
      Column {
        id: blockList
        visible: answer.google && (answer.blocks.length > 0 || answer.inChat || answer.blocked || answer.needsSignin) && !answer.error
        width: scroller.width
        spacing: 12
        // A drag selects the answer's text, from block to block, scrolling
        // on at the edges; a double click, a word; a click, none.
        property point dragScene: Qt.point(0, 0)
        function dragTo(scenePoint) {
          dragScene = scenePoint
          var at = answer.selectionAt(blockList.mapFromItem(null, scenePoint.x, scenePoint.y))
          if (at) { answer.selTo = at; answer.showSelection() }
        }
        DragHandler {
          id: selectDrag
          target: null
          acceptedButtons: Qt.LeftButton
          dragThreshold: 4
          onActiveChanged: {
            if (!active) return
            // (Selecting: the view's the user's, no longer kept on the
            // latest message.)
            answer.detach()
            answer.clearSelection()
            answer.selFrom = answer.selectionAt(centroid.pressPosition)
            blockList.dragTo(centroid.scenePosition)
          }
          onCentroidChanged: if (active) blockList.dragTo(centroid.scenePosition)
        }
        // Past the answer's top or bottom edge while selecting: scrolled on.
        Timer {
          interval: 16
          repeat: true
          running: selectDrag.active
          onTriggered: {
            var y = scroller.mapFromItem(null, 0, blockList.dragScene.y).y
            var step = y < 24 ? -Math.min(24, 24 - y) : y > scroller.height - 24 ? Math.min(24, y - scroller.height + 24) : 0
            if (!step) return
            var top = Math.max(0, Math.min(scroller.contentHeight - scroller.height, scroller.contentY + step / 2))
            if (top === scroller.contentY) return
            scroller.contentY = top
            blockList.dragTo(blockList.dragScene)
          }
        }
        // (Between the blocks; on a block's words, its own: see blockText.)
        TapHandler {
          acceptedButtons: Qt.LeftButton
          onSingleTapped: if (answer.selection !== "") answer.clearSelection()
        }
        Repeater {
          id: blockRepeater
          model: blockModel
          delegate: Column {
            id: block
            required property string json
            readonly property var modelData: JSON.parse(json)
            // For the answer's selection (see showSelection): its words, if
            // it has some to pick from; or, for code, whole. (Tables, as
            // maps and pictures, are passed over.)
            readonly property Item textEdit: textHolder.visible ? blockText : kind === "asked" && askedText.visible ? askedText : null
            readonly property bool wholeCopy: kind === "code"
            function plainCopy() { return modelData.text || "" }
            readonly property var cites: modelData.cites || []
            // In the turn Google's on (else an earlier one, done: see
            // AnswerView's pastTurns).
            readonly property bool live: (modelData.turn || 0) === answer.turnIndex
            // The latest turn's message: the answer keeps it at the top (see
            // attached).
            readonly property bool latestAsked: kind === "asked" && live
            function claimLatest() {
              if (latestAsked) answer.latestAsked = block
              else if (answer.latestAsked === block) answer.latestAsked = null
            }
            onLatestAskedChanged: claimLatest()
            // The latest turn's block to see whole (see AnswerView's grower).
            readonly property bool grower: live && /^(quiz|generated|making)$/.test(kind)
            function claimGrower() {
              if (grower) answer.grower = block
              else if (answer.grower === block) answer.grower = null
            }
            onGrowerChanged: claimGrower()
            Component.onDestruction: {
              if (answer.latestAsked === block) answer.latestAsked = null
              if (answer.grower === block) answer.grower = null
            }
            width: blockList.width
            spacing: 6
            // Arriving while Google writes: written out in turn, one block
            // after another, letter by letter at a reading pace (a little
            // quicker when Google gets well ahead), its last letters fading
            // in; a block with no text of its own (a card, code, a table, a
            // chart) opens when its turn comes: its height growing, fading
            // in, rising a little (see `shown`).
            readonly property string html: !!modelData.rich && kind !== "code" ? modelData.rich
                .replace(/<b>/g, '<span style="font-weight:600">').replace(/<\/b>/g, "</span>")
                .replace(/<code>/g, '<span style="font-family:monospace">').replace(/<\/code>/g, "</span>")
              : answer.escaped(modelData.text || "")
            required property int index
            readonly property bool written: /^(text|heading|item|quote|math)$/.test(kind)
            readonly property int letters: written ? answer.letterCount(html) : 0
            property real typed: 0
            readonly property bool typing: typed < letters && index >= answer.settledRows
            // Its turn: the blocks before it written out.
            readonly property bool turn: index <= answer.typingAt
            // (A quiz Google's still making holds what comes after it back
            // till it's made: Google writes its closing words first.)
            readonly property bool holding: kind === "quiz" && !!modelData.loading && !(modelData.questions || []).length
            function passOn() { if (turn && !typing && !holding && answer.typingAt === index) answer.typingAt = index + 1 }
            // (Next moment: passing it on changes what decides its turn. A
            // timer of the row's own: gone with it, never run after.)
            Timer { id: passOnLater; interval: 0; onTriggered: block.passOn() }
            onHoldingChanged: passOnLater.restart()
            onTypingChanged: passOnLater.restart()
            onTurnChanged: { passOnLater.restart(); if (turn) open() }
            // Whatever comes while searching (as Google writes, its end) is
            // written out; only a block from before (a conversation opened
            // whole) shows whole.
            Component.onCompleted: {
              typed = answer.busy ? 0 : letters
              passOn()
              claimLatest()
              claimGrower()
              if (turn) open()
            }
            visible: turn
            // How far it's opened (0 to 1): a block with no text of its own
            // opening as its turn comes while the answer comes in (one shown
            // whole, from before or a conversation opened, is there at once).
            property real shown: 1
            // (A pill alone, an image or a file being made: fading in on its
            // own, never drawn in; see google/GeneratingPill.)
            readonly property bool opens: !written && kind !== "asked" && kind !== "sources"
              && kind !== "making" && !(kind === "file" && !modelData.path)
            function open() {
              if (!opens || answer.landing || !(answer.busy || !answer.written) || index < answer.settledRows) return
              opening.stop()
              shown = 0
              opening.start()
            }
            NumberAnimation { id: opening; target: block; property: "shown"; to: 1; duration: answer.host.theme.motionDuration("expressive") * 1.6; easing.type: Easing.OutCubic }
            height: shown < 1 ? Math.round(implicitHeight * shown) : implicitHeight
            clip: shown < 1
            transform: Translate { y: (1 - block.shown) * 12 }
            opacity: turn ? (block.opens ? block.shown : 1) : 0
            Behavior on opacity { enabled: !block.opens && (answer.busy || block.typing); MotionAnimation { theme: answer.host.theme; pace: "standard"; curve: "fade" } }
            function typeOn(seconds) {
              var behind = block.letters - block.typed
              var pace = Math.min(600, 120 + behind * 1.2)
              block.typed = Math.min(block.letters, block.typed + pace * Math.min(seconds, 0.05))
            }
            FrameAnimation {
              running: block.typing && block.turn && answer.active
              onTriggered: block.typeOn(frameTime)
            }
            // In the background, too, at the same pace (nothing's drawn to
            // tick it): opened again, it's as far along as if it had stayed
            // open, and the reply box free as soon.
            Timer {
              interval: 50
              repeat: true
              running: block.typing && block.turn && !answer.active
              onTriggered: block.typeOn(0.05)
            }
            readonly property string kind: modelData.kind
            // Text, headings, list items (numbered, nested), quotes and code:
            // one line of text, rich (bold, italics) when it has any.
            Item {
              id: textHolder
              visible: !/^(table|image|code|products|places|map|generated|making|quiz|choices|file|video|chart|match|weather|site|graph|asked|photos|links|sources|notice)$/.test(block.kind)
              width: parent.width
              height: visible ? blockText.implicitHeight : 0
              // A quote's bar.
              Rectangle {
                visible: block.kind === "quote"
                width: 3
                height: parent.height
                radius: 1.5
                color: answer.host.theme.fill("stronger")
              }
              // Its part of the answer's selection shows here (picked by the
              // drag over the whole answer: see blockList).
              TextEdit {
                id: blockText
                readOnly: true
                selectByMouse: false
                activeFocusOnPress: false
                persistentSelection: true
                selectionColor: answer.host.theme.withAlpha(answer.host.theme.text, 0.28)
                selectedTextColor: answer.host.theme.text
                // Its clicks are its own (the answer's handlers under it
                // never see them): a click clears the selection, a double
                // click picks a word. (A drag is the answer's: see blockList.)
                TapHandler {
                  acceptedButtons: Qt.LeftButton
                  onSingleTapped: if (answer.selection !== "") answer.clearSelection()
                  onDoubleTapped: function(point) { answer.selectWordAt(block.index, blockText, point.position.x, point.position.y) }
                }
                HoverHandler { cursorShape: Qt.IBeamCursor }
                readonly property bool item: block.kind === "item"
                readonly property string marker: item ? (block.modelData.marker || "•") + "  " : ""
                width: parent.width
                // Bold as semibold (a full bold glares on the island), inline
                // code in monospace.
                // Rich throughout (plain text escaped), so the typing and the
                // end lay out alike.
                // (Its lines 1.2 apart, as the rich text's own line height.)
                text: '<div style="line-height:120%">' + answer.escaped(marker).replace(/ /g, "&nbsp;")
                  + (block.typing ? answer.typeOut(block.html, Math.floor(block.typed)) : block.html) + "</div>"
                textFormat: TextEdit.RichText
                wrapMode: block.kind === "code" ? TextEdit.WrapAnywhere : TextEdit.Wrap
                color: answer.host.theme.text
                leftPadding: block.kind === "code" ? 14 : block.kind === "quote" ? 14 : item ? (block.modelData.level || 0) * 20 : 0
                rightPadding: block.kind === "code" ? 14 : 0
                // Headings get room above them, apart from what came before. A
                // formula on its own is centred, larger, in a serif face (as on
                // Google's page).
                topPadding: block.kind === "heading" ? 10 : block.kind === "math" ? 6 : 0
                bottomPadding: block.kind === "math" ? 6 : 0
                horizontalAlignment: block.kind === "math" ? TextEdit.AlignHCenter : TextEdit.AlignLeft
                font.family: block.kind === "math" ? "serif" : answer.host.theme.textFontFamily
                font.pixelSize: block.kind === "heading" || block.kind === "math" ? answer.host.theme.size.title2
                  : answer.host.theme.size.title3
                font.weight: block.kind === "heading" ? Font.DemiBold : Font.Normal
                font.italic: block.kind === "quote"
              }
            }
            // What was asked (the user's message): on the right, in a
            // bubble, with the pictures asked about; a later one apart from
            // the turn before.
            Item {
              visible: block.kind === "asked"
              width: parent.width
              height: visible ? bubble.height + (block.modelData.turn > 0 ? answer.askedGap : 0) + answer.host.theme.px(4) : 0
              Rectangle {
                id: bubble
                readonly property real pad: answer.host.theme.px(14)
                // Sent: it opens out of its square corner (a message of the
                // conversation going on, not one opened whole).
                transformOrigin: Item.TopRight
                property real opened: 1
                scale: 0.6 + 0.4 * opened
                opacity: opened
                MotionAnimation { id: bubbleOpen; target: bubble; property: "opened"; to: 1; theme: answer.host.theme; pace: "morph" }
                Component.onCompleted: {
                  var turn = block.modelData.turn || 0
                  if (block.kind === "asked" && block.live && !answer.landing && turn > answer.lastOpened) {
                    answer.lastOpened = turn
                    opened = 0
                    bubbleOpen.start()
                  }
                }
                readonly property var pictures: block.kind === "asked" ? block.modelData.pictures || [] : []
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: answer.host.theme.px(4)
                width: Math.min(parent.width * 0.78, Math.max(askedText.implicitWidth, pictureRow.implicitWidth) + 2 * pad)
                height: bubbleColumn.implicitHeight + 2 * answer.host.theme.px(10)
                // Its corner toward the top right (where it comes from) nearly
                // square, the others round.
                radius: answer.host.theme.px(20)
                topRightRadius: answer.host.theme.px(5)
                color: answer.host.theme.fill("raised")
                Column {
                  id: bubbleColumn
                  x: bubble.pad
                  y: answer.host.theme.px(10)
                  width: bubble.width - 2 * bubble.pad
                  spacing: answer.host.theme.px(8)
                  Flow {
                    id: pictureRow
                    visible: bubble.pictures.length > 0
                    width: parent.width
                    layoutDirection: Qt.RightToLeft
                    spacing: answer.host.theme.px(6)
                    Repeater {
                      // (Right to left: in their own order, read from the
                      // left.)
                      model: bubble.pictures.slice().reverse()
                      delegate: ClippingRectangle {
                        id: asked
                        required property string modelData
                        readonly property real tall: answer.host.theme.px(56)
                        readonly property bool pdf: !Pictures.isPicture(modelData)
                        readonly property real shape: pdf ? 1 : askedImage.implicitHeight > 0 ? askedImage.implicitWidth / askedImage.implicitHeight : 1
                        height: tall
                        width: Math.round(tall * shape)
                        radius: answer.host.theme.px(8)
                        color: answer.host.theme.fill("strong")
                        FileTile {
                          visible: asked.pdf
                          anchors.fill: parent
                          theme: answer.host.theme
                          path: asked.modelData
                          readonly property var look: answer.fileLook(String(asked.modelData.split(".").pop()).toLowerCase())
                          glyph: look.glyph
                          glyphColor: look.color
                        }
                        Image {
                          id: askedImage
                          visible: !asked.pdf
                          anchors.fill: parent
                          source: visible ? "file://" + asked.modelData : ""
                          fillMode: Image.PreserveAspectCrop
                          sourceSize.height: Math.round(asked.tall * 2)
                          asynchronous: true
                        }
                        MouseArea {
                          anchors.fill: parent
                          cursorShape: Qt.PointingHandCursor
                          onClicked: answer.openFile(asked.modelData)
                        }
                      }
                    }
                  }
                  // (Picked out with the answer's selection, as its words are:
                  // see blockList's drag.)
                  TextEdit {
                    id: askedText
                    visible: text !== ""
                    width: parent.width
                    text: block.kind === "asked" ? block.modelData.text || "" : ""
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.Wrap
                    readOnly: true
                    selectByMouse: false
                    activeFocusOnPress: false
                    persistentSelection: true
                    selectionColor: answer.host.theme.withAlpha(answer.host.theme.text, 0.28)
                    selectedTextColor: answer.host.theme.text
                    color: answer.host.theme.text
                    font.family: answer.host.theme.textFontFamily
                    font.pixelSize: answer.host.theme.size.title3
                    TapHandler {
                      acceptedButtons: Qt.LeftButton
                      onSingleTapped: if (answer.selection !== "") answer.clearSelection()
                      onDoubleTapped: function(point) { answer.selectWordAt(block.index, askedText, point.position.x, point.position.y) }
                    }
                    HoverHandler { cursorShape: Qt.IBeamCursor }
                  }
                }
              }
            }
            // Google's check, a sign-in, an answer that didn't come: in
            // Google's place, a bubble on the left (as its loading one),
            // its button in it.
            Item {
              visible: block.kind === "notice"
              width: parent.width
              height: visible ? noticeBubble.height : 0
              Rectangle {
                id: noticeBubble
                readonly property real pad: answer.host.theme.px(16)
                readonly property string action: block.kind === "notice" ? block.modelData.action || "" : ""
                width: Math.min(parent.width * 0.78, Math.max(noticeText.implicitWidth, noticeAction.visible ? noticeAction.width : 0) + 2 * pad)
                height: noticeColumn.implicitHeight + 2 * answer.host.theme.px(12)
                radius: answer.host.theme.px(20)
                topLeftRadius: answer.host.theme.px(5)
                color: answer.host.theme.fill("raised")
                Column {
                  id: noticeColumn
                  x: noticeBubble.pad
                  y: answer.host.theme.px(12)
                  width: noticeBubble.width - 2 * noticeBubble.pad
                  spacing: answer.host.theme.px(12)
                  Text {
                    id: noticeText
                    width: parent.width
                    text: block.kind === "notice" ? block.modelData.text || "" : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: answer.host.theme.text
                    font.family: answer.host.theme.textFontFamily
                    font.pixelSize: answer.host.theme.size.title3
                    lineHeight: 1.15
                  }
                  PillButton {
                    id: noticeAction
                    theme: answer.host.theme
                    visible: noticeBubble.action !== "" && block.live
                    strong: true
                    label: noticeBubble.action === "verify" ? (verifier.running ? "Verifying…" : "Verify")
                      : noticeBubble.action === "retry" ? "Try again"
                      : noticeBubble.action === "webkit" ? (answer.ask.installing ? "Installing…" : "Install WebKit")
                      : answer.ask.accountBusy ? "Signing in…" : "Sign in to Google"
                    enabled: !verifier.running && !answer.ask.accountBusy && !answer.busy
                    onClicked: noticeBubble.action === "verify" ? answer.verify()
                      : noticeBubble.action === "retry" ? answer.retry()
                      : noticeBubble.action === "webkit" ? answer.ask.installWebkit() : answer.ask.signIn()
                  }
                }
              }
            }
            PhotoCarousel {
              answer: answerView
              images: block.kind === "photos" ? block.modelData.photos || [] : []
            }
            QuickLinks {
              answer: answerView
              width: parent.width
              links: block.kind === "links" ? block.modelData.links || [] : []
            }
            // A turn done: its sources close it.
            SourcesFooter {
              id: turnSources
              answer: answerView
              visible: block.kind === "sources"
              width: parent.width
              live: false
              sources: block.kind === "sources" ? block.modelData.sources || [] : []
              blocks: block.kind === "sources" ? block.modelData.blocks || [] : []
              copyable: block.kind === "sources" ? block.modelData.copy || "" : ""
              onOpened: answer.revealSources(turnSources)
            }
            // The block's card, by its kind: only that one made, for each
            // row (a card with nothing to show yet, `shown` false, takes no
            // room). A made image keeps its own width.
            Loader {
              id: card
              readonly property var kinds: ({ code: codeCard, table: tableCard, places: placeCards, map: mapBlock,
                                              products: productShelf, quiz: quizBlock, choices: choiceBlock, file: fileCard,
                                              video: videoCard, chart: chartBlock, match: matchCard, weather: weatherCard, site: siteCard,
                                              graph: graphBlock })
              width: parent.width
              sourceComponent: kinds[block.kind] || null
              visible: !!item && item.shown !== false
            }
            Loader {
              sourceComponent: block.kind === "generated" ? generatedImage : null
              visible: !!item && item.shown
            }
            Component { id: codeCard; CodeCard { answer: answerView; block: card.parent } }
            Component { id: tableCard; TableCard { answer: answerView; block: card.parent } }
            Component { id: placeCards; PlaceCards { answer: answerView; block: card.parent } }
            Component { id: mapBlock; MapBlock { answer: answerView; block: card.parent } }
            Component { id: productShelf; ProductShelf { answer: answerView; block: card.parent } }
            Component { id: generatedImage; GeneratedImage { answer: answerView; block: card.parent } }
            Component { id: quizBlock; QuizBlock { answer: answerView; block: card.parent } }
            Component { id: choiceBlock; ChoiceBlock { answer: answerView; block: card.parent } }
            Component { id: fileCard; FileCard { answer: answerView; block: card.parent } }
            Component { id: videoCard; VideoCard { answer: answerView; block: card.parent } }
            Component { id: chartBlock; ChartBlock { answer: answerView; block: card.parent } }
            Component { id: matchCard; MatchCard { answer: answerView; block: card.parent } }
            Component { id: weatherCard; WeatherCard { answer: answerView; block: card.parent } }
            Component { id: siteCard; SiteCard { answer: answerView; block: card.parent } }
            Component { id: graphBlock; GraphBlock { answer: answerView; block: card.parent } }
            // A file Google's making (or the island fetching, for its
            // preview): a pill where its card will be.
            GeneratingPill {
              visible: block.kind === "file" && !block.modelData.path && !block.modelData.tooLarge && answer.busy && block.live
              height: visible ? implicitHeight : 0
              answer: answerView
              text: "Generating file…"
              running: visible && answer.active
            }
            // An image being made (or Google thinking longer): a pill where
            // it will be (see google/GeneratingPill).
            GeneratingPill {
              visible: block.kind === "making"
              height: visible ? implicitHeight : 0
              answer: answerView
              text: answer.generatingLabel || "Generating image…"
              running: block.kind === "making" && answer.generating && answer.active
            }
            // A picture inside the answer (a chart, a diagram), at the
            // column's width at most, with rounded corners.
            Item {
              visible: block.kind === "image" && !!block.modelData.src
              // Its shape as the page had it (known before the picture
              // comes), the picture's own otherwise.
              readonly property real pw: block.modelData.w > 0 ? block.modelData.w : picture.implicitImageWidth
              readonly property real ph: block.modelData.h > 0 ? block.modelData.h : picture.implicitImageHeight
              width: pw > 0 ? Math.min(parent.width, pw * Math.min(1, 280 / ph)) : parent.width
              height: visible ? (ph > 0 ? Math.min(280, ph * Math.min(1, parent.width / pw)) : 180) : 0
              Picture {
                id: picture
                answer: answerView
                anchors.fill: parent
                file: block.modelData.src || ""
                fillMode: Image.PreserveAspectFit
                sourceSize.width: Math.round(block.width * 2)
              }
            }
            Rectangle {
              visible: block.cites.length > 0
              // Once its text is written out.
              opacity: block.typing ? 0 : 1
              Behavior on opacity { MotionAnimation { theme: answer.host.theme; pace: "standard"; curve: "fade" } }
              width: Math.min(citeLabel.implicitWidth + 18, block.width)
              height: 22
              radius: 11
              color: answer.host.theme.fill(citeMouse.containsMouse ? "strong" : "subtle")
              Text {
                id: citeLabel
                anchors.left: parent.left
                anchors.leftMargin: 9
                anchors.right: parent.right
                anchors.rightMargin: 9
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                // "YouTube · RB Games linux" reads as its site, "YouTube".
                text: block.cites.length ? String(block.cites[0].name).split(" · ")[0]
                  + (block.cites.length > 1 ? "  +" + (block.cites.length - 1) : "") : ""
                color: answer.host.theme.withAlpha(answer.host.theme.text, 0.8)
                font.family: answer.host.theme.textFontFamily
                font.pixelSize: answer.host.theme.size.subheadline
              }
              MouseArea {
                id: citeMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: answer.openUrl(block.cites[0].href)
              }
            }
          }
        }
        // A later answer on its way: the dots under its question, in a
        // bubble of Google's, on the left (its corner toward the top left
        // nearly square, as the user's toward the top right); gone as the
        // answer comes.
        Item {
          visible: answer.thinking && answer.inChat
          width: blockList.width
          height: visible ? loadingBubble.height : 0
          Rectangle {
            id: loadingBubble
            // It opens out of its square corner as it shows.
            transformOrigin: Item.TopLeft
            property real opened: 1
            scale: 0.6 + 0.4 * opened
            opacity: opened
            MotionAnimation { id: loadingOpen; target: loadingBubble; property: "opened"; to: 1; theme: answer.host.theme; pace: "morph" }
            onVisibleChanged: if (visible) { opened = 0; loadingOpen.start() }
            width: answer.host.theme.px(66)
            height: answer.host.theme.px(40)
            radius: answer.host.theme.px(20)
            topLeftRadius: answer.host.theme.px(5)
            color: answer.host.theme.fill("raised")
            ThinkingDots { anchors.centerIn: parent; opacity: stopHover.hovered ? 0 : 1; running: loadingBubble.visible && answer.active
              Behavior on opacity { MotionAnimation { theme: answer.host.theme; pace: "quick"; curve: "fade" } } }
            // Under the pointer: an × in the dots' place, to stop it.
            HoverHandler { id: stopHover; cursorShape: Qt.PointingHandCursor }
            Text {
              anchors.centerIn: parent
              text: "󰅖"
              opacity: stopHover.hovered ? 1 : 0
              Behavior on opacity { MotionAnimation { theme: answer.host.theme; pace: "quick"; curve: "fade" } }
              color: answer.host.theme.text
              font.family: answer.host.theme.fontFamily
              font.pixelSize: answer.host.theme.px(16)
            }
            TapHandler { onTapped: answer.cancelTurn() }
          }
        }
        // Google still at it with the words all written (no mark it's done
        // for a moment): a quiz on its way. Its pill, where it'll be. (Not
        // for a graph's: Google's frame still loading, the island's drawn.)
        GeneratingPill {
          visible: answer.stillMaking && !(answer.quizItem && answer.quizItem.visible)
            && !answer.blocks.some(function(b) { return b.kind === "graph" })
          height: visible ? implicitHeight : 0
          answer: answerView
          text: "Generating quiz…"
          running: visible && answer.active
        }
        SourcesFooter {
          id: sourcesFooter
          answer: answerView
          width: blockList.width
          sources: answer.sources
          blocks: answer.blocks
          copyable: answer.copyable(answer.blocks)
          onOpened: answer.revealSources(sourcesFooter)
        }
        // A later turn's room: its message can sit at the top of the view,
        // however short its answer still is (less, as the answer grows).
        // (Always there, the list's end: none for the first turn. A pixel at
        // least: a column leaves an item with no height where it was.)
        Item {
          id: turnRoom
          width: 1
          height: Math.max(1, answer.inChat ? scroller.view - scroller.tail : 0)
        }
      }
    }

    // Google: the reply box, to go on with the conversation: a capsule with
    // the clip (files to attach) on its left and Send on its right, in it;
    // the files attached over the words; a message past a line takes the
    // box's width, the buttons going under it, and grows it (up into the
    // answer) to `maxLines`, then scrolls in it. Enter sends (Shift+Enter, a
    // new line); it waits while an answer comes in, and is written out.
    Rectangle {
      id: replyBar
      // (Kept, off, while Google's check or a sign-in is asked for: see the
      // "notice" row.)
      visible: answer.google && !answer.waiting && !answer.error
      readonly property bool held: answer.blocked || answer.needsSignin || answer.needsWebkit
      // Not while an answer comes in, nor while it's still being written
      // out.
      readonly property bool waitsForAnswer: !answer.hub && (answer.busy || !answer.written)
      readonly property bool sendable: (replyField.text.trim() !== "" || answer.replyImages.length > 0) && !waitsForAnswer && !held
      // Attached files over the words: pictures as square thumbnails, other
      // files as cards, five to a row (see attachedFlow).
      readonly property real thumb: 56
      readonly property real fileCard: Math.floor((width - 28 - 4 * 8) / 5)
      readonly property real thumbs: answer.replyImages.length ? attachedFlow.implicitHeight + 10 : 0
      readonly property real pad: 8
      readonly property real button: 34
      readonly property int maxLines: 6
      // On one line while it fits between the buttons (measured whole, so
      // the two shapes never trade places back and forth).
      readonly property real narrow: width - 2 * (pad + button + 8)
      readonly property bool tall: answer.replyImages.length > 0 || replyField.text.indexOf("\n") >= 0 || oneLine.advanceWidth > narrow - 4
      readonly property real textHeight: Math.min(replyField.contentHeight, maxLines * fieldFont.lineSpacing)
      Layout.fillWidth: true
      // Over the answer's foot: the answer goes on under it, out of sight
      // at its middle (see the scroller's `under`), as a chat's box.
      // (The column's own spacing undone too: the answer goes on under the
      // whole box.)
      Layout.topMargin: (answer.hub || answer.host.theme.isLiquidGlass) ? 0 : -scroller.under - layout.spacing
      z: 5
      Layout.preferredHeight: tall ? 14 + thumbs + textHeight + 6 + button + pad : button + 2 * pad
      Behavior on Layout.preferredHeight { MotionAnimation { theme: answer.host.theme; pace: "morph"; curve: "morph" } }
      radius: tall ? 22 : (button + 2 * pad) / 2
      Behavior on radius { MotionAnimation { theme: answer.host.theme; pace: "morph" } }
      // (Opaque in classic mode; frosted glass pill in Liquid Glass mode.)
      color: answer.host.theme.isLiquidGlass
        ? (replyField.activeFocus ? answer.host.theme.wellHover : answer.host.theme.card)
        : answer.host.theme.solid(replyField.activeFocus ? "raised" : "subtle")
      Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
      border.width: 1
      border.color: replyField.activeFocus ? answer.host.theme.fill("stronger")
        : (answer.host.theme.isLiquidGlass ? answer.host.theme.hairline : "transparent")
      FontMetrics { id: fieldFont; font: replyField.font }
      TextMetrics { id: oneLine; font: replyField.font; text: replyField.text }
      // Behind its lower half, the island's own black in classic opaque mode
      // (hidden in Liquid Glass so no black bar cuts across the translucent pill).
      Rectangle {
        z: -1
        visible: !answer.host.theme.isLiquidGlass
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: parent.height / 2
        color: answer.host.theme.background
      }
      // A click on the box (not its buttons): into the text.
      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.IBeamCursor
        onClicked: replyField.forceActiveFocus()
      }
      // The attached files (pasted, or from the clip), over the words (see
      // AttachmentThumb: a click opens one, its × takes it out); each comes
      // in growing, the others moving over as one goes.
      ListModel { id: pastedModel }
      Connections {
        target: answer
        function onReplyImagesChanged() {
          var list = answer.replyImages
          for (var r = pastedModel.count - 1; r >= 0; r--) if (list.indexOf(pastedModel.get(r).path) < 0) pastedModel.remove(r)
          list.forEach(function(p, i) { if (i >= pastedModel.count || pastedModel.get(i).path !== p) pastedModel.insert(i, { path: p }) })
        }
      }
      Flow {
        id: attachedFlow
        x: 14
        y: 12
        width: replyBar.width - 28
        spacing: 8
        visible: opacity > 0.01
        opacity: answer.replyImages.length > 0 ? 1 : 0
        Behavior on opacity { MotionAnimation { theme: answer.host.theme; pace: "standard"; curve: "fade" } }
        add: Transition {
          ParallelAnimation {
            MotionAnimation { theme: answer.host.theme; property: "opacity"; from: 0; to: 1; pace: "standard"; curve: "fade" }
            MotionAnimation { theme: answer.host.theme; property: "scale"; from: 0.7; to: 1; pace: "standard" }
          }
        }
        move: Transition { MotionAnimation { theme: answer.host.theme; properties: "x,y"; pace: "standard" } }
        Repeater {
          model: pastedModel
          delegate: AttachmentThumb {
            id: pasted
            width: pasted.card ? replyBar.fileCard : replyBar.thumb
            readonly property var look: answer.fileLook(String(path.split(".").pop()).toLowerCase())
            markGlyph: look.glyph
            markColor: look.color
            height: replyBar.thumb
            theme: answer.host.theme
            onRemoved: answer.replyImages = answer.replyImages.filter(function(p) { return p !== pasted.path })
            onOpened: answer.openFile(pasted.path)
          }
        }
      }
      // The text: between the buttons on one line; past it, the box's width
      // over them, scrolling once it's `maxLines` tall.
      Flickable {
        id: fieldView
        x: replyBar.tall ? 18 : replyBar.pad + replyBar.button + 8
        y: replyBar.tall ? 14 + replyBar.thumbs : (replyBar.height - height) / 2
        width: replyBar.tall ? replyBar.width - 18 - 8 : replyBar.narrow
        height: replyBar.tall ? replyBar.textHeight : fieldFont.lineSpacing
        Behavior on x { MotionAnimation { theme: answer.host.theme; pace: "morph" } }
        Behavior on y { MotionAnimation { theme: answer.host.theme; pace: "morph" } }
        contentWidth: width
        contentHeight: replyField.contentHeight
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        // The caret kept in view as it moves.
        function show(r) {
          if (r.y < contentY) contentY = r.y
          else if (r.y + r.height > contentY + height) contentY = r.y + r.height - height
        }
        OverlayScrollbar { flickable: fieldView; parent: fieldView; theme: answer.host.theme; restThickness: 3; engagedThickness: 5; restAlpha: 0.22 }
        TextEdit {
          id: replyField
          // (Held (Google's check, a sign-in, WebKit to install): nothing
          // typed till it's done.)
          readOnly: replyBar.held
          // (Past a line, clear of the scrollbar's lane on the right.)
          width: fieldView.width - (replyBar.tall ? 14 : 0)
          wrapMode: TextEdit.Wrap
          textFormat: TextEdit.PlainText
          color: answer.host.theme.text
          selectionColor: answer.host.theme.withAlpha(answer.host.theme.text, 0.28)
          selectedTextColor: answer.host.theme.text
          selectByMouse: true
          // (As large as the messages.)
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.title3
          onCursorRectangleChanged: fieldView.show(cursorRectangle)
          // (Ctrl+V: a picture in the clipboard is taken as one, its text
          // left; without one, the text pasted as ever: see replyPaste.)
          Keys.onPressed: function(event) {
            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_V && answer.google && !replyBar.held) {
              replyPaste.paste()
              event.accepted = true
              return
            }
            event.accepted = false
          }
          // Enter sends; Shift+Enter, a new line.
          Keys.onReturnPressed: function(event) {
            if (event.modifiers & Qt.ShiftModifier) { event.accepted = false; return }
            answer.sendReply()
          }
          Keys.onEnterPressed: answer.sendReply()
          Text {
            visible: replyField.text === ""
            text: replyBar.held ? (answer.blocked ? "Verify to keep going"
                : answer.needsWebkit ? (answer.ask.installing ? "Waiting for WebKit to install…" : "Install WebKit to keep going")
                : "Sign in to keep going")
              : replyBar.waitsForAnswer ? "Google is answering…" : answer.hub ? "Ask anything" : "Reply to Google"
            color: answer.host.theme.placeholder
            font: replyField.font
          }
        }
      }
      // The clip, bottom left: files to attach (see pickFiles).
      Rectangle {
        x: replyBar.pad
        anchors.bottom: parent.bottom
        anchors.bottomMargin: replyBar.pad
        width: replyBar.button
        height: replyBar.button
        radius: width / 2
        color: plusTip.hovered ? answer.host.theme.wellHover : "transparent"
        Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
        scale: plusMouse.pressed ? 0.92 : 1
        Behavior on scale { id: plusScale; MotionAnimation { theme: answer.host.theme; pace: towards(plusScale.targetValue, plusMouse.pressed ? "press" : "standard") } }
        Text {
          anchors.centerIn: parent
          text: "󰏢"
          color: plusTip.hovered ? answer.host.theme.text : answer.host.theme.secondary
          font.family: answer.host.theme.fontFamily
          font.pixelSize: answer.host.theme.px(19)
        }
        Tooltip { id: plusTip; theme: answer.host.theme; text: answer.replyImages.length >= 10 ? "10 files at most" : "Attach files" }
        MouseArea { id: plusMouse; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: answer.pickFiles() }
      }
      // Send, bottom right.
      Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: replyBar.pad
        anchors.bottom: parent.bottom
        anchors.bottomMargin: replyBar.pad
        width: replyBar.button
        height: replyBar.button
        radius: width / 2
        color: replyBar.sendable ? answer.host.theme.text : answer.host.theme.fill("strong")
        Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
        scale: sendMouse.pressed && replyBar.sendable ? 0.92 : 1
        Behavior on scale { id: sendScale; MotionAnimation { theme: answer.host.theme; pace: towards(sendScale.targetValue, sendMouse.pressed ? "press" : "standard") } }
        Text {
          anchors.centerIn: parent
          text: "󰁝"
          color: replyBar.sendable ? answer.host.theme.background : answer.host.theme.secondary
          font.family: answer.host.theme.fontFamily
          font.pixelSize: answer.host.theme.px(18)
        }
        Tooltip { theme: answer.host.theme; alignEnd: true; text: "Send" }
        MouseArea {
          id: sendMouse
          anchors.fill: parent
          cursorShape: replyBar.sendable ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: answer.sendReply()
        }
      }
    }
  }

  // The hub's ways to begin, a row under its greeting (the header's title:
  // see answer.title), each putting its start in the box, to be finished
  // there; over hubSpace, fading out where they are as the hub's first
  // message goes, not moving.
  Column {
    id: hubTop
    // (Under the layout: the menus opening down from its header go over it.)
    z: -1
    x: layout.x
    y: layout.y + answerHeader.y + answerHeader.height + layout.spacing
    width: layout.width
    topPadding: 10
    bottomPadding: 14
    opacity: answer.hub && !answer.elsewhere ? 1 : 0
    Behavior on opacity { MotionAnimation { theme: answer.host.theme; pace: "standard"; curve: "fade" } }
    visible: opacity > 0.01
    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: 8
      Repeater {
        model: [
          { glyph: "󰋩", label: "Create an image", start: "Create an image of " },
          { glyph: "󰘥", label: "Make a quiz", start: "Make a quiz about " },
          { glyph: "󰌵", label: "Explain", start: "Explain " },
          { glyph: "󰍎", label: "Find a place", start: "Find a place " }
        ]
        delegate: Rectangle {
          id: way
          required property var modelData
          width: wayRow.implicitWidth + 28
          height: 34
          radius: 17
          color: answer.host.theme.fill(wayMouse.containsMouse ? "strong" : "raised")
          Behavior on color { MotionColorAnimation { theme: answer.host.theme } }
          scale: wayMouse.pressed ? 0.96 : 1
          Behavior on scale { id: wayScale; MotionAnimation { theme: answer.host.theme; pace: towards(wayScale.targetValue, wayMouse.pressed ? "press" : "standard") } }
          Row {
            id: wayRow
            anchors.centerIn: parent
            spacing: 8
            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: way.modelData.glyph
              color: answer.host.theme.secondary
              font.family: answer.host.theme.fontFamily
              font.pixelSize: answer.host.theme.px(15)
            }
            Text {
              anchors.verticalCenter: parent.verticalCenter
              text: way.modelData.label
              color: answer.host.theme.text
              font.family: answer.host.theme.textFontFamily
              font.pixelSize: answer.host.theme.size.callout
            }
          }
          MouseArea {
            id: wayMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              replyField.text = way.modelData.start
              replyField.cursorPosition = replyField.text.length
              replyField.forceActiveFocus()
            }
          }
        }
      }
    }
  }

  // The answer's scrollbar's lane, in the island's margin right of the
  // answer, as tall as what shows of it (down to the reply box's middle).
  Item {
    id: scrollLane
    x: layout.x + scroller.x + scroller.width + 8
    y: layout.y + scroller.y
    width: 10
    height: Math.max(0, scroller.height - scroller.under)
    visible: scroller.visible
    opacity: scroller.opacity
  }

  // Over a selection, once the drag settles: Copy it, or Search it anew.
  Rectangle {
    readonly property bool shown: answer.selection.trim() !== "" && !selectDrag.active && !selectionSettled.running
    readonly property point at: answer.selectionTip
    z: 20
    visible: opacity > 0.01
    opacity: shown ? 1 : 0
    // In gently, out at once.
    Behavior on opacity { id: pillFade; NumberAnimation { duration: pillFade.targetValue > 0 ? answer.host.theme.scaled(110) : 70; easing.type: Easing.OutCubic } }
    x: Math.round(Math.max(0, Math.min(answer.width - width, at.x - width / 2)))
    y: Math.round(Math.min(answer.height - height, at.y + 6))
    width: pillRow.implicitWidth + 8
    height: 32
    radius: 16
    color: answer.host.theme.isLiquidGlass ? answer.host.theme.popoverSurface : answer.host.theme.solid("raised")
    border.width: 1
    border.color: answer.host.theme.hairline
    Row {
      id: pillRow
      anchors.centerIn: parent
      Repeater {
        model: [{ label: "Copy", act: "copy" }, { label: "Search", act: "search" }]
        delegate: Rectangle {
          id: pillButton
          required property var modelData
          width: pillLabel.implicitWidth + 22
          height: 26
          radius: 13
          color: pillHover.hovered ? answer.host.theme.fill("strong") : "transparent"
          Text {
            id: pillLabel
            anchors.centerIn: parent
            text: pillButton.modelData.label
            color: answer.host.theme.text
            font.family: answer.host.theme.textFontFamily
            font.pixelSize: answer.host.theme.size.subheadline
            font.weight: Font.Medium
          }
          HoverHandler { id: pillHover; cursorShape: Qt.PointingHandCursor }
          TapHandler {
            onTapped: {
              var picked = answer.selection.trim()
              answer.clearSelection()
              if (pillButton.modelData.act === "copy") answer.copyText(picked)
              // (Asked on in the conversation, as a reply; an AI's answer,
              // a conversation of its own: asked anew.)
              else if (answer.google) answer.reply(picked, [])
              else { answer.ask.question = picked; answer.ask.questionImages = []; answer.start(picked) }
            }
          }
        }
      }
    }
  }

  // Copy: out of the way until you hover, floating over the bottom corner so
  // it doesn't take space from the answer.
  Rectangle {
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.bottomMargin: -4
    // Not on Google's answer.
    visible: !answer.google && answer.text !== "" && opacity > 0.01
    width: actions.implicitWidth + 24
    height: actions.implicitHeight + 12
    radius: height / 2
    color: answer.host.theme.isLiquidGlass ? answer.host.theme.popoverSurface : answer.host.theme.background
    border.width: answer.host.theme.isLiquidGlass ? 1 : 0
    border.color: answer.host.theme.hairline
    opacity: hover.hovered && !answer.busy ? 1 : 0
    Behavior on opacity { MotionAnimation { theme: answer.host.theme; pace: "fade"; curve: "fade" } }
    RowLayout {
      id: actions
      anchors.centerIn: parent
      spacing: 8
      Rectangle {
        scale: copyMouse.pressed ? 0.95 : 1
        Behavior on scale { id: scaleMotion; MotionAnimation { theme: answer.host.theme; pace: towards(scaleMotion.targetValue, copyMouse.pressed ? "press" : "standard") } }
        implicitWidth: copyLabel.implicitWidth + 26
        implicitHeight: 28
        radius: 14
        color: answer.host.theme.fill(copyMouse.containsMouse ? "stronger" : "raised")
        Text {
          id: copyLabel
          anchors.centerIn: parent
          text: "Copy"
          color: answer.host.theme.text
          font.family: answer.host.theme.textFontFamily
          font.letterSpacing: answer.host.theme.tracking(answer.host.theme.textFontFamily, answer.host.theme.size.callout)
          font.pixelSize: answer.host.theme.size.callout
          font.weight: Font.Medium
        }
        MouseArea {
          id: copyMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: answer.copy()
        }
      }
    }
  }

  // A file previewed over everything on the screen (see google/FileViewer).
  LazyLoader {
    active: answer.previewedFile !== null
    FileViewer {
      answer: answerView
      file: answer.previewedFile
      screen: answer.QsWindow.window ? answer.QsWindow.window.screen : null
      onDismissed: answer.previewedFile = null
    }
  }

  // An image shown large, over everything on the screen (see
  // google/ImageViewer).
  LazyLoader {
    active: answer.expandedImage !== ""
    ImageViewer {
      answer: answerView
      file: answer.expandedImage
      screen: answer.QsWindow.window ? answer.QsWindow.window.screen : null
      onDismissed: answer.expandedImage = ""
    }
  }
}
