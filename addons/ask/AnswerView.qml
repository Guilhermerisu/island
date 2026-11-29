import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "../../components"
import "google"
import "google/languages.js" as Languages

// Answers to what's typed in the launcher. Google (the default): its AI Mode
// answer read off the search (see search/overview.py), laid out as on its
// page (its parts in google/), with the search box on top and the Google
// account it goes as. The AIs: sent through the command-line tool you're
// signed in to (Claude Code's `claude -p`, `codex exec`, or Gemini /
// Antigravity's `agy -p`), answered Siri-style, in large type as it
// arrives. While either is on its way, three dots at the island's resting
// height. Esc closes (and stops a pending answer).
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
  readonly property bool google: provider && provider.cli === "google"
  // Google's answer keeps this gutter on its right: the carousel's right
  // arrow reaches 14px into it, and the scrollbar sits clear of both.
  readonly property int gutter: google ? 34 : 0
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
  // Google making an image (or thinking longer): a pill ("Generating
  // image…", "Thinking…") where the image or answer will be, until it comes.
  property bool generating: false
  property string generatingLabel: ""
  // An image shown large, over the whole screen (a file path), or "".
  property string expandedImage: ""
  // A file Google made, previewed over the screen (see google/FileViewer).
  property var previewedFile: null
  // The answer is an image Google made (or is making).
  readonly property bool madeImage: blocks.some(function(b) { return b.kind === "generated" || b.kind === "making" })
  // A file Google made (see google/FileCard), or tried to: the code it ran
  // for it, folded (see google/CodeCard). Made for this asking, not a
  // search to open in Google.
  readonly property bool madeFile: blocks.some(function(b) { return b.kind === "file" || (b.kind === "code" && b.folded) })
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
  // Written out quickly (a saved answer: no waiting on Google to pace).
  property bool quickTyping: false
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
  // The sources list under the answer, open or not; closed for each search.
  property bool sourcesOpen: false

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
  transform: [
    Scale {
      origin.x: answer.width / 2
      xScale: answer.menuMoving ? 1 / (0.985 + 0.015 * answer.grownNow) : 1
      yScale: xScale
    },
    Translate { y: answer.menuMoving ? 6 * (1 - answer.grownNow) : 0 }
  ]
  // While the account menu is open, a click anywhere else on the answer
  // closes it (and does nothing else); the header, above, works as ever.
  MouseArea {
    anchors.fill: parent
    z: 5
    visible: accountButton.menuOpen
    function inside(item, x, y) {
      var p = mapToItem(item, x, y)
      return p.x >= 0 && p.y >= 0 && p.x < item.width && p.y < item.height
    }
    onPressed: function(mouse) {
      // On the menu or the header: theirs (passed on to them).
      if (inside(accountButton.menuArea, mouse.x, mouse.y) || inside(answerHeader, mouse.x, mouse.y)) {
        mouse.accepted = false
        return
      }
      accountButton.menuOpen = false
    }
  }
  // Tall enough for the account menu too, while it's open (it hangs below the
  // header, over the answer).
  implicitHeight: Math.max(layout.implicitHeight, accountButton.height + accountButton.menuReach)

  // A search under way or an answer kept in the background (see AskAddon):
  // from its start until it's closed.
  property bool session: false
  onActiveChanged: {
    if (active) {
      // Opened with nothing under way (from the command line, say): searched
      // here.
      if (!session) start(ask.question)
      Qt.callLater(function() { answer.forceActiveFocus() })
    } else {
      previewedFile = null
      expandedImage = ""
      // Closed (Esc, a click outside, another view) while it's still coming:
      // it goes to the background (see AskAddon), to wait there till it's
      // opened; closed once it's in, it goes.
      if (!busy) dismiss()
    }
  }
  Connections {
    target: answer.ask
    function onSearchRequested() { answer.start(answer.ask.question) }
    function onEscapeRequested() { if (answer.active) answer.pressEscape() }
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
  // The answer gone: its search stopped, its files deleted.
  function dismiss() {
    runner.running = false
    previewedFile = null
    expandedImage = ""
    clearFiles()
    session = false
    busy = false
    ask.answerState = ""
  }
  Keys.onEscapePressed: pressEscape()
  // Google's answer keeps a search box on top: clicking it, "/", or typing
  // (its first letter, carried over) goes back to the menu's search.
  Keys.onPressed: function(event) {
    if (thinking) return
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
    var t = event.text
    if (!t || t.length !== 1 || t.charCodeAt(0) < 32 || t.charCodeAt(0) === 127) return
    event.accepted = true
    searchAgain(t === "/" ? "" : t)
  }
  // Back to the Omarchy menu's search (Super+Space's "Search or ask"), at
  // its top level, with what was typed already in.
  function searchAgain(seed) {
    host.menuRoute = "root"
    host.view = "menu"
  }

  // The answer's quiz, if it has one (see QuizBlock).
  property Item quizItem: null
  // Something to play or answer in it (a quiz, Google's choices): the
  // answer shows whole (the island stretching to it), without Open in
  // Google.
  readonly property bool playable: (!!quizItem && quizItem.visible)
    || blocks.some(function(b) { return b.kind === "choices" })
  // Brings `item` whole into view (its bottom, without losing its top).
  function reveal(item) {
    // (Every block carries a quiz, hidden unless it is one: only a shown
    // one is brought into view.)
    if (!item || !item.visible) return
    var y = item.mapToItem(scroller.contentItem, 0, 0).y
    var to = scroller.contentY
    if (y + item.height > to + scroller.height) to = y + item.height - scroller.height
    if (y < to) to = y
    scroller.glideTo(to)
  }
  // `fresh`: past the saved answer (a new quiz, say: Google makes another).
  function start(q, fresh) {
    searchedAs = ask.account ? ask.account.index : -1
    question = String(q || "").trim()
    clear()
    if ((!question && !(ask.questionImages || []).length) || !provider) return
    session = true
    busy = true
    ask.answerState = "working"
    runner.running = false
    clearFiles()
    launch(fresh)
  }
  // Another quiz, Google's own (its "Create another quiz" on the page the
  // search keeps open for it: never the same one), the answer cleared for
  // it; the page gone (a saved answer), the question asked anew.
  function anotherQuiz() {
    if (!runner.running) { start(question, true); return }
    clear()
    busy = true
    runner.write("another\n")
  }
  // Google's choices answered (each question's picks): marked and sent on
  // its page, kept open for it; its next answer comes in, the answer
  // cleared for it.
  function choose(picks) {
    if (!runner.running) return
    clear()
    busy = true
    runner.write("choose " + JSON.stringify(picks) + "\n")
  }
  // A clean slate for an answer.
  function clear() {
    quizItem = null
    text = ""
    error = ""
    sources = []
    images = []
    blocks = []
    links = []
    searchUrl = ""
    blocked = false
    needsSignin = false
    generating = false
    streaming = false
    googleDone = false
    quickTyping = false
    blockModel.clear()
    typingAt = 0
    generatingLabel = ""
    expandedImage = ""
    previewedFile = null
    // A new search starts fresh: sources and the account menu closed, at the
    // top, carousel at its start, nothing selected.
    selFrom = null
    selTo = null
    selectionMarks = []
    selection = ""
    accountButton.menuOpen = false
    sourcesOpen = false
    scroller.scrollTo(0)
    photoCarousel.reset()
  }
  function launch(fresh) {
    if (provider.cli === "google") {
      searchUrl = "https://www.google.com/search?q=" + encodeURIComponent(question)
      runner.command = ["python3", ask.overviewScript]
        .concat(ask.signedIn && ask.account ? ["--account", String(ask.account.index)] : [])
        .concat(fresh ? ["--fresh"] : [])
        .concat([].concat.apply([], (ask.questionImages || []).map(function(f) { return ["--image", f] })))
        .concat([host.theme.isLight ? "--light" : "--dark", question])
    } else if (provider.cli === "claude") {
      var claudeModel = String(ask.claudeModel || "haiku")
      runner.command = ["claude", "-p",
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
      runner.command = ["sh", "-c", 'command -v agy >/dev/null || { echo "Gemini CLI (agy) not found" >&2; exit 127; }; exec agy -p "$1" --model "$2" --effort "$3" --output-format stream-json --disable-slash-commands < /dev/null',
        "sh", systemPrompt + "\n\nQuestion: " + question, geminiModel, effort]
    } else {
      // Codex adds anything piped to it to the prompt and waits for the
      // pipe to close, so give it an empty stdin.
      var codexModel = String(ask.codexModel || "gpt-5.6-terra")
      runner.command = ["sh", "-c", 'exec codex exec -m "$2" --json --skip-git-repo-check --ephemeral -s read-only "$1" < /dev/null',
        "sh", systemPrompt + "\n\nQuestion: " + question, codexModel]
    }
    runner.running = true
  }

  // One line of JSON from overview.py: the overview's blocks as plain text
  // (headings on their own line, items as bullets, code indented), or why
  // there's none.
  // Google's code colours, kept as they are, except any that would be hard to
  // read on the island's background (a "theme" look can be any colour):
  // that one is moved toward the island's text colour, step by step, only
  // until it reads (WCAG's 3:1 for highlighted text), so it keeps its hue.
  function readable(colour) {
    var theme = host.theme, c = Qt.color(colour)
    for (var k = 0; k < 12 && theme.contrastRatio(c, theme.background) < 3; k++)
      c = Qt.tint(c, theme.withAlpha(theme.text, 0.15))
    return c
  }
  function readableColours(rich) {
    var theme = host.theme
    return String(rich).replace(/color:(#[0-9a-fA-F]{6})/g, function(all, hex) {
      var c = Qt.color(hex)
      for (var k = 0; k < 12 && theme.contrastRatio(c, theme.background) < 3; k++)
        c = Qt.tint(c, theme.withAlpha(theme.text, 0.15))
      return "color:" + c.toString()
    })
  }
  // A code block's language as it's written (see google/languages.js).
  function languageName(lang) { return Languages.name(lang) }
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
  function handleOverview(result) {
    if (result.url) searchUrl = result.url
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
    // A saved answer is written out quickly (it's all there already).
    quickTyping = !!result.cached
    if (result.state === "partial") {
      googleDone = !!result.done
      setBlocks(result.blocks || [])
      sources = (result.sources || []).filter(function(s) { return (s.link || s.href) && (s.site || s.title) })
      images = result.photos || []
      links = result.links || []
      streaming = true
      return
    }
    streaming = false
    if (result.state === "ok") {
      text = plainText(result.blocks)
      setBlocks(result.blocks || [])
      sources = (result.sources || []).filter(function(s) { return (s.link || s.href) && (s.site || s.title) })
      // The carousel's pictures, saved by overview.py.
      images = result.photos || []
      links = result.links || []
    } else if (result.state === "none") {
      text = "No AI Overview for this search."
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
      error = "Showing Google's AI Overview here needs WebKitGTK (webkit2gtk-4.1)."
    } else {
      error = String(result.error || "Couldn't search Google")
    }
    busy = false
  }

  // The blocks, kept in blockModel by changing only what changed (each a
  // row of its JSON): blocks already shown stay as they are (their typing
  // carries on), new ones join at the end.
  ListModel { id: blockModel }
  function setBlocks(list) {
    blocks = list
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
      // Google's search ending without its answer (stopped, or failed):
      // said in the log, for working out why.
      if (answer.google && answer.busy)
        console.warn("[ask] Google's search ended without its answer (exit " + code + "): "
          + String(runnerErr.text || "").trim().split("\n").slice(-3).join(" | "))
      if (answer.busy && !answer.text && !answer.error)
        answer.error = code === 0 ? "No answer came back" : (String(runnerErr.text || "").trim().split("\n").pop() || "Couldn't get an answer")
      answer.busy = false
    }
  }

  Process { id: helper }
  // Google's check (overview.py --verify), for the account and look the
  // search goes as: hidden unless Google asks; let through, it reads the
  // answer itself, in the same page (Google's pass holds for the address it
  // was given at), and the answer comes as a search's does.
  Process {
    id: verifier
    command: ["python3", answer.ask.overviewScript, "--verify"]
      .concat(answer.ask.signedIn && answer.ask.account ? ["--account", String(answer.ask.account.index)] : [])
      .concat([answer.host.theme.isLight ? "--light" : "--dark", answer.question])
    stdout: SplitParser {
      onRead: function(line) {
        var result
        try { result = JSON.parse(line) } catch (e) { return }
        if (result.state === "verified") answer.verified = true
        else if (result.state && result.state !== "closed") answer.handleOverview(result)
      }
    }
    // Not let through (the check closed): Google's check again.
    onExited: {
      answer.handOver(false)
      if (!answer.verified) showBlocked()
      else if (answer.busy && !answer.text && !answer.error) { answer.error = "No answer came back"; answer.busy = false }
      answer.verified = false
    }
  }
  property bool verified: false
  function showBlocked() {
    busy = false
    text = "Google wants to check it's you. Verify once, and the search runs again."
    blocked = true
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
  // Saves a picture (a file the search kept) to the Downloads folder, named
  // by the time, with its type's extension.
  // Copies a picture (a file the search kept) to the clipboard, as an image
  // of its own type.
  function copyImage(file) {
    helper.command = ["sh", "-c", 'wl-copy --type "$(file -b --mime-type "$1")" < "$1"', "sh", file]
    helper.startDetached()
  }
  function saveImage(file) {
    helper.command = ["sh", "-c", 'd=$(xdg-user-dir DOWNLOAD 2>/dev/null); [ -n "$d" ] && [ "$d" != "$HOME" ] || d="$HOME/Downloads"; mkdir -p "$d"; '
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
    helper.command = ["sh", "-c", 'd=$(xdg-user-dir DOWNLOAD 2>/dev/null); [ -n "$d" ] && [ "$d" != "$HOME" ] || d="$HOME/Downloads"; mkdir -p "$d"; '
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
  // The files a search fetched (see overview.py's FILES) go with its
  // answer: when it closes, or another search starts. (LibreOffice's
  // profile, for previews, stays.)
  Process { id: fileSweeper }
  function clearFiles() {
    fileSweeper.command = ["sh", "-c", 'd="${XDG_RUNTIME_DIR:-/tmp}/island-files"; [ -d "$d" ] && find "$d" -mindepth 1 -maxdepth 1 ! -name office-profile -exec rm -rf {} +']
    fileSweeper.startDetached()
  }
  // Searched again as another account; one picked while the account menu
  // is open (the one in use taken off) once it closes, so nothing jumps
  // under it.
  property int searchedAs: -1
  function followAccount() {
    var now = ask.account ? ask.account.index : -1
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
  // window on its own workspace only if Google asks).
  function verify() {
    if (verifier.running) return
    blocked = false
    text = ""
    busy = true
    handOver(true)
    verifier.running = true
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
  readonly property int surfaceWidth: thinking ? 220 : google ? 740 : 580
  readonly property int surfacePadding: thinking ? 0 : 28
  // Google's full answer takes the island's usual corners (0: the default);
  // the dots while it thinks and the AIs' answers keep rounder ones.
  readonly property int surfaceRadius: google && !thinking ? 0 : 44
  HoverHandler { id: hover }

  ColumnLayout {
    id: layout
    anchors.left: parent.left
    anchors.right: parent.right
    spacing: 14


    // Google: the search box stays on top; it takes you back to the
    // launcher (click it, press "/", or just type). The question heads the
    // answer, scrolling with it (see blockList).
    // and beside it the Google account searches go as (see
    // google/AccountButton).
    RowLayout {
      id: answerHeader
      visible: answer.google && !answer.thinking
      Layout.fillWidth: true
      Layout.bottomMargin: 6
      // Reaching into the island's margin on the right, so the search box
      // ends where the question's capsule does (the answer keeps a gutter
      // there); the account's photo sits past it (a wider Sign in reaches
      // no further than a little).
      Layout.rightMargin: -Math.max(0, Math.min(accountButton.width + spacing - answer.gutter, 16))
      // Over the answer below, for the account menu that opens down onto it.
      z: 10
      spacing: 10
      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 36
        radius: 10
        color: againMouse.containsMouse ? answer.host.theme.fill("strong") : answer.host.theme.card
        Text {
          id: againIcon
          anchors.left: parent.left
          anchors.leftMargin: 12
          anchors.verticalCenter: parent.verticalCenter
          text: "󰍉"
          color: answer.host.theme.placeholder
          font.family: answer.host.theme.fontFamily
          font.pixelSize: answer.host.theme.px(15)
        }
        Text {
          anchors.left: againIcon.right
          anchors.leftMargin: 11
          anchors.verticalCenter: parent.verticalCenter
          text: "Search or ask"
          color: answer.host.theme.placeholder
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.px(14)
        }
        // The key that opens it.
        Rectangle {
          anchors.right: parent.right
          anchors.rightMargin: 8
          anchors.verticalCenter: parent.verticalCenter
          width: 22
          height: 22
          radius: 6
          color: "transparent"
          border.width: 1
          border.color: answer.host.theme.fill("stronger")
          Text {
            anchors.centerIn: parent
            text: "/"
            color: answer.host.theme.placeholder
            font.family: answer.host.theme.textFontFamily
            font.pixelSize: answer.host.theme.px(12)
            font.weight: Font.Medium
          }
        }
        MouseArea {
          id: againMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.IBeamCursor
          onClicked: answer.searchAgain("")
        }
      }
      AccountButton { id: accountButton; answer: answerView }
    }

    // Thinking (searching, Google's check, another quiz, a choice sent):
    // three dots pulsing in turn, in Google's colours, each going round all
    // four (blue, red, yellow, green) a step behind the one before, so the
    // three together keep turning through them. Closed, the search goes
    // on in the background (see onActiveChanged).
    Item {
      id: dots
      visible: answer.thinking
      Layout.fillWidth: true
      Layout.preferredHeight: answer.host.clockHeight
      // Google's interface tones, as the island's ring has them (see
      // IslandHalo).
      readonly property var tones: ["#1a73e8", "#d93025", "#f9ab00", "#1e8e3e"]
      // How far round the colours have come: one step a beat.
      property real turn: 0
      NumberAnimation on turn {
        running: answer.thinking && answer.active
        from: 0; to: 4; duration: 4 * 700
        loops: Animation.Infinite
      }
      function colourAt(t) {
        var i = Math.floor(t) % 4, f = t - Math.floor(t)
        // Held on each colour most of the beat, eased into the next.
        f = f < 0.6 ? 0 : (f - 0.6) / 0.4
        f = f * f * (3 - 2 * f)
        return Qt.tint(tones[i], Qt.alpha(tones[(i + 1) % 4], f))
      }
      Row {
        anchors.centerIn: parent
        spacing: 6
        Repeater {
          model: 3
          delegate: Rectangle {
            required property int index
            width: 6
            height: 6
            radius: 3
            color: dots.colourAt((dots.turn + 4 - index) % 4)
            opacity: 0.45
            SequentialAnimation on opacity {
              running: answer.thinking && answer.active
              loops: Animation.Infinite
              PauseAnimation { duration: index * 160 }
              NumberAnimation { to: 1; duration: 320; easing.type: Easing.OutQuad }
              NumberAnimation { to: 0.45; duration: 320; easing.type: Easing.InQuad }
              PauseAnimation { duration: (2 - index) * 160 + 200 }
            }
          }
        }
      }
    }

    // The answer in large type, like Siri; it grows as words stream in.
    Flickable {
      id: scroller
      // Google's long answers: a thin, quiet bar that stays shown (it's for
      // using, not just a hint), clear of the text (see the body's width).
      OverlayScrollbar {
        flickable: scroller; parent: scroller; theme: answer.host.theme
        alwaysShown: answer.google
        // A little air above and below, so it doesn't run into the ends.
        anchors.topMargin: answer.google ? 4 : 0
        anchors.bottomMargin: answer.google ? 4 : 0
        restThickness: answer.google ? 3 : 6
        engagedThickness: answer.google ? 5 : 9
        restAlpha: answer.google ? 0.22 : 0.4
      }
      opacity: answer.thinking ? 0 : 1
      visible: opacity > 0.01
      Behavior on opacity { id: opacityMotion; MotionAnimation { theme: answer.host.theme; pace: towards(opacityMotion.targetValue, answer.thinking ? "exit" : "fade"); curve: "fade" } }
      Layout.fillWidth: true
      readonly property real shownHeight: blockList.visible ? blockList.implicitHeight : body.implicitHeight
      // Google: reaching 14px left of the text, so the carousel's left arrow
      // (half over its edge) isn't cut off; the text is moved back by `inset`.
      readonly property real inset: answer.google ? 14 : 0
      Layout.leftMargin: -inset
      // An answer that's an image Google made shows whole (the image keeps
      // to GeneratedImage's height); one with a quiz shows whole too, the
      // island stretching as it grows (it's played on screen, unscrolled),
      // up to the screen's height; others scroll past 460.
      Layout.preferredHeight: Math.min(shownHeight, answer.madeImage || answer.playable ? Screen.height - 220 : 460)
      contentHeight: shownHeight
      // A mouse drag selects the answer's text rather than moving it (the
      // wheel, a touchpad and touch still scroll).
      acceptedButtons: Qt.NoButton
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      // Along with the sources list opening: its time and curve.
      NumberAnimation {
        id: revealSources
        target: scroller
        property: "contentY"
        duration: sourcesFooter.revealTime
        easing.type: Easing.InOutCubic
        function glideTo(y) { to = y; restart() }
      }
      // Scrolled as Settings' pages are: Qt's own scrolling, latched to the
      // answer (see WheelLatch) so a carousel or a code card passing under
      // the pointer doesn't take the scroll mid-way.
      WheelLatch { flickable: scroller; parent: scroller; handOffAtEnds: true }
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
        var from = keyGlide.running ? keyGlide.to : contentY
        keyGlide.stop()
        keyGlide.to = Math.max(0, Math.min(maxY, from + dy))
        keyGlide.start()
      }
      Text {
        id: body
        visible: !blockList.visible
        x: scroller.inset
        // Google's answers keep a gutter for the scrollbar (always, so the
        // text never rewraps when the bar comes and goes).
        width: scroller.width - scroller.inset - answer.gutter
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
        visible: answer.google && answer.blocks.length > 0 && !answer.error
        x: scroller.inset
        width: scroller.width - scroller.inset - answer.gutter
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
        // The question, as the answer's title (scrolls with it): with the
        // pictures asked about (small, in their own shape; a click shows one
        // large), held in a soft capsule apart from the answer.
        Rectangle {
          id: questionCapsule
          readonly property real pad: answer.host.theme.px(14)
          readonly property bool pictured: answer.google && (answer.ask.questionImages || []).length > 0
          // Google's answers keep their question in it; the AIs', a title.
          readonly property bool capsule: answer.google
          visible: answer.question !== "" || pictured
          width: blockList.width
          height: questionColumn.implicitHeight + (capsule ? 2 * pad : 8)
          radius: answer.host.theme.px(14)
          color: capsule ? answer.host.theme.fill("subtle") : "transparent"
          Column {
            id: questionColumn
            x: questionCapsule.capsule ? questionCapsule.pad : 0
            y: questionCapsule.capsule ? questionCapsule.pad : 0
            width: parent.width - 2 * x
            spacing: answer.host.theme.px(12)
            Text {
              visible: answer.question !== ""
              width: parent.width
              text: answer.question
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              color: answer.host.theme.text
              font.family: answer.host.theme.textFontFamily
              font.pixelSize: answer.host.theme.size.title1
              font.weight: Font.DemiBold
            }
            Flow {
              visible: questionCapsule.pictured
              width: parent.width
              spacing: answer.host.theme.px(6)
              Repeater {
                model: questionCapsule.pictured ? answer.ask.questionImages : []
                delegate: ClippingRectangle {
                  id: asked
                  required property string modelData
                  readonly property real tall: answer.host.theme.px(56)
                  readonly property real shape: askedImage.implicitHeight > 0 ? askedImage.implicitWidth / askedImage.implicitHeight : 1
                  height: tall
                  width: Math.min(questionColumn.width, Math.round(tall * shape))
                  radius: answer.host.theme.px(8)
                  color: answer.host.theme.fill("raised")
                  Image {
                    id: askedImage
                    anchors.fill: parent
                    source: "file://" + asked.modelData
                    fillMode: Image.PreserveAspectCrop
                    sourceSize.height: Math.round(asked.tall * 2)
                    asynchronous: true
                  }
                  MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: answer.expandedImage = asked.modelData
                  }
                }
              }
            }
          }
        }
        // (A little more room under the capsule.)
        Item { visible: questionCapsule.capsule; width: 1; height: answer.host.theme.px(4) }
        PhotoCarousel { id: photoCarousel; answer: answerView }
        QuickLinks { answer: answerView; width: blockList.width }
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
            readonly property Item textEdit: textHolder.visible ? blockText : null
            readonly property bool wholeCopy: kind === "code"
            function plainCopy() { return modelData.text || "" }
            readonly property var cites: modelData.cites || []
            width: blockList.width
            spacing: 6
            // Arriving while Google writes: written out in turn, one block
            // after another, letter by letter at a reading pace (a little
            // quicker when Google gets well ahead), its last letters fading
            // in; a block with no text of its own (a table, cards) fades in
            // when its turn comes.
            readonly property string html: !!modelData.rich && kind !== "code" ? modelData.rich
                .replace(/<b>/g, '<span style="font-weight:600">').replace(/<\/b>/g, "</span>")
                .replace(/<code>/g, '<span style="font-family:monospace">').replace(/<\/code>/g, "</span>")
              : answer.escaped(modelData.text || "")
            required property int index
            readonly property bool written: /^(text|heading|item|quote|math)$/.test(kind)
            readonly property int letters: written ? answer.letterCount(html) : 0
            property real typed: 0
            readonly property bool typing: typed < letters
            // Its turn: the blocks before it written out.
            readonly property bool turn: index <= answer.typingAt
            function passOn() { if (turn && !typing && answer.typingAt === index) answer.typingAt = index + 1 }
            // (Next moment: passing it on changes what decides its turn.)
            onTypingChanged: Qt.callLater(passOn)
            onTurnChanged: Qt.callLater(passOn)
            // Whatever comes while searching (as Google writes, its end, a
            // saved answer) is written out; only a block from before shows
            // whole.
            Component.onCompleted: {
              typed = answer.busy ? 0 : letters
              passOn()
            }
            visible: turn
            opacity: turn ? 1 : 0
            Behavior on opacity { enabled: answer.busy || block.typing; MotionAnimation { theme: answer.host.theme; pace: "standard"; curve: "fade" } }
            FrameAnimation {
              running: block.typing && block.turn && answer.active
              onTriggered: {
                var behind = block.letters - block.typed
                var pace = answer.quickTyping ? Math.min(3000, 600 + behind * 4) : Math.min(600, 120 + behind * 1.2)
                block.typed = Math.min(block.letters, block.typed + pace * Math.min(frameTime, 0.05))
              }
            }
            readonly property string kind: modelData.kind
            // Text, headings, list items (numbered, nested), quotes and code:
            // one line of text, rich (bold, italics) when it has any.
            Item {
              id: textHolder
              visible: block.kind !== "table" && block.kind !== "image" && block.kind !== "code" && block.kind !== "products" && block.kind !== "places" && block.kind !== "map" && block.kind !== "generated" && block.kind !== "making" && block.kind !== "quiz" && block.kind !== "choices" && block.kind !== "file"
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
            CodeCard { answer: answerView; block: parent; width: parent.width }
            TableCard { answer: answerView; block: parent; width: parent.width }
            PlaceCards { answer: answerView; block: parent; width: parent.width }
            MapBlock { answer: answerView; block: parent; width: parent.width }
            ProductShelf { answer: answerView; block: parent; width: parent.width }
            GeneratedImage { answer: answerView; block: parent }
            QuizBlock { answer: answerView; block: parent; width: parent.width }
            ChoiceBlock { answer: answerView; block: parent; width: parent.width }
            FileCard { answer: answerView; block: parent; width: parent.width }
            // A file Google's making (or the island fetching, for its
            // preview): a pill where its card will be.
            GeneratingPill {
              visible: block.kind === "file" && !block.modelData.path && !block.modelData.tooLarge && answer.busy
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
        // Google still at it with the words all written (no mark it's done
        // for a moment): a quiz on its way. Its pill, where it'll be.
        GeneratingPill {
          visible: answer.stillMaking && !(answer.quizItem && answer.quizItem.visible)
          height: visible ? implicitHeight : 0
          answer: answerView
          text: "Generating quiz…"
          running: visible && answer.active
        }
        SourcesFooter {
          id: sourcesFooter
          answer: answerView
          width: blockList.width
          // Opened, the list comes into view: down to its end, but never
          // past the footer's top reaching the answer's (a long list then
          // scrolls on from there, its "sources" button still in view).
          onOpened: Qt.callLater(function() {
            // (Where the list will end, open: it grows meanwhile.)
            var top = sourcesFooter.mapToItem(scroller.contentItem, 0, 0).y
            var end = scroller.contentHeight - sourcesFooter.height + sourcesFooter.openHeight - scroller.height
            revealSources.glideTo(Math.max(scroller.contentY, Math.min(end, top)))
          })
        }
      }
    }

    // Google: the search in the browser (or, for a sign-in or Google's
    // check, its button), on the right.
    RowLayout {
      // Not under an image Google made (it has its own download), a quiz, nor
      // a short note; a sign-in or Google's check keep their button here.
      // As soon as the whole answer's in (its writing out may still be going).
      visible: answer.google && !answer.busy && answer.searchUrl !== "" && !answer.madeImage && !answer.madeFile
        && !answer.playable
        && (!answer.brief || answer.needsSignin || answer.blocked)
      Layout.fillWidth: true
      Item { Layout.fillWidth: true }
      Rectangle {
        scale: openMouse.pressed ? 0.95 : 1
        Behavior on scale { MotionAnimation { theme: answer.host.theme; pace: openMouse.pressed ? "press" : "standard" } }
        implicitWidth: openLabel.implicitWidth + 28
        implicitHeight: 30
        radius: 15
        color: answer.host.theme.fill(openMouse.containsMouse ? "stronger" : "strong")
        Text {
          id: openLabel
          anchors.centerIn: parent
          // "Google" in its logo's colours, letter by letter (as text: at the
          // label's own font and size, whatever the user's).
          readonly property string google: ["#4285f4", "#ea4335", "#fbbc05", "#4285f4", "#34a853", "#ea4335"]
            .map(function(c, i) { return '<span style="color:' + c + '">' + "Google"[i] + "</span>" }).join("")
          text: answer.blocked ? (verifier.running ? "Verifying…" : "Verify")
            : answer.needsSignin ? (answer.ask.accountBusy ? "Signing in…" : "Sign in to " + google) : "Open in " + google
          textFormat: Text.RichText
          color: answer.host.theme.text
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.callout
          font.weight: Font.Medium
        }
        MouseArea {
          id: openMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: answer.blocked ? answer.verify()
            : answer.needsSignin ? answer.ask.signIn() : answer.openUrl(answer.searchUrl)
        }
      }
    }
  }

  // Over a selection, once the drag settles: Copy it, or Search it anew.
  Rectangle {
    id: selectionPill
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
    color: answer.host.theme.solid("raised")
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
    color: answer.host.theme.background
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

  // A file Google made, previewed over everything on the screen (see
  // google/FileViewer).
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
