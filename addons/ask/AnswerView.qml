import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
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
// Antigravity's `agy -p`), answered Siri-style: a compact pill with glowing
// dots while it thinks, then the answer in large type as it arrives. Esc
// closes (and stops a pending answer).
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
  // Google making an image: its card, with Google's line ("Generating image
  // with …") while it waits.
  property bool generating: false
  property string generatingLabel: ""
  // An image shown large, over the answer (a file path), or "".
  property string expandedImage: ""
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

  onActiveChanged: {
    if (active) {
      start(ask.question)
      Qt.callLater(function() { answer.forceActiveFocus() })
    } else {
      runner.running = false
    }
  }
  // Esc closes a large image first, then the answer.
  Keys.onEscapePressed: { if (expandedImage) expandedImage = ""; else host.view = "rest" }
  // Google's answer keeps a search box on top: clicking it, "/", or typing
  // (its first letter, carried over) goes back to the menu's search.
  Keys.onPressed: function(event) {
    if (!google || thinking) return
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

  function start(q) {
    searchedAs = ask.account ? ask.account.index : -1
    question = String(q || "").trim()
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
    generatingLabel = ""
    expandedImage = ""
    // A new search starts fresh: sources and the account menu closed, at the
    // top, carousel at its start.
    accountButton.menuOpen = false
    sourcesOpen = false
    scroller.contentY = 0
    photoCarousel.reset()
    if (!question || !provider) return
    busy = true
    runner.running = false
    if (provider.cli === "google") {
      searchUrl = "https://www.google.com/search?q=" + encodeURIComponent(question)
      runner.command = ["python3", ask.overviewScript]
        .concat(ask.signedIn && ask.account ? ["--account", String(ask.account.index)] : [])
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
  // A citation's icon: the source card's for the same site (fetched sharp,
  // see overview.py), else the chip's own.
  function citeIconFor(cite) {
    if (!cite) return ""
    var site = String(cite.name || "").split(" \u00b7 ")[0].toLowerCase()
    for (var i = 0; i < sources.length; i++)
      if (String(sources[i].site || sources[i].title || "").toLowerCase() === site && sources[i].icon) return sources[i].icon
    return cite.icon || ""
  }
  // The blocks as plain text (for Copy): items as bullets, code indented.
  function plainText(list) {
    return (list || []).map(function(b) {
      if (b.kind === "item") return "    ".repeat(b.level || 0) + (b.marker || "•") + " " + b.text
      if (b.kind === "places") return (b.items || []).map(function(p) { return [p.name, p.rating ? "\u2605 " + p.rating : "", p.category, p.info, p.phoneLabel].filter(function(x) { return x }).join(" \u00b7 ") }).join("\n")
      if (b.kind === "products") return (b.items || []).map(function(p) { return p.title + (p.price ? " — " + p.price : "") + (p.store ? " (" + p.store + ")" : "") }).join("\n")
      if (b.kind === "code") return b.text.split("\n").map(function(l) { return "    " + l }).join("\n")
      return b.text
    }).join("\n\n")
  }
  function handleOverview(result) {
    if (result.url) searchUrl = result.url
    if (result.state === "generating") {
      generating = true
      generatingLabel = result.label || ""
      return
    }
    generating = false
    if (result.state === "ok") {
      text = plainText(result.blocks)
      blocks = result.blocks || []
      sources = (result.sources || []).filter(function(s) { return (s.link || s.href) && (s.site || s.title) })
      // The carousel's pictures, saved by overview.py.
      images = result.photos || []
      links = result.links || []
    } else if (result.state === "none") {
      text = "No AI Overview for this search."
    } else if (result.state === "signin") {
      // Google's own words, in the user's language; the island's if it has none.
      text = result.message || "Creating images needs a Google account. Sign in once, and this runs again."
      needsSignin = true
    } else if (result.state === "blocked") {
      text = "Google wants to check it's you. Verify once, and the search runs again."
      blocked = true
    } else if (result.state === "missing") {
      error = "Showing Google's AI Overview here needs WebKitGTK (webkit2gtk-4.1)."
    } else {
      error = String(result.error || "Couldn't search Google")
    }
    busy = false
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
    stdout: SplitParser { onRead: function(line) { answer.handle(line) } }
    stderr: StdioCollector { id: runnerErr; waitForEnd: true }
    onExited: function(code) {
      if (answer.busy && !answer.text && !answer.error)
        answer.error = code === 0 ? "No answer came back" : (String(runnerErr.text || "").trim().split("\n").pop() || "Couldn't get an answer")
      answer.busy = false
    }
  }

  Process { id: helper }
  // Google's check, in a window of the island's own web view (overview.py
  // --verify); answered, the search runs again.
  Process {
    id: verifier
    command: ["python3", answer.ask.overviewScript, "--verify", answer.question]
    stdout: SplitParser {
      onRead: function(line) {
        var result
        try { result = JSON.parse(line) } catch (e) { return }
        if (result.state === "verified") answer.ask.reopen()
      }
    }
  }
  // Saves a picture (a file the search kept) to the Downloads folder, named
  // by the time, with its type's extension.
  function saveImage(file) {
    helper.command = ["sh", "-c", 'd=$(xdg-user-dir DOWNLOAD 2>/dev/null); [ -n "$d" ] && [ "$d" != "$HOME" ] || d="$HOME/Downloads"; mkdir -p "$d"; '
      + 'case $(file -b --mime-type "$1") in image/png) e=png;; image/webp) e=webp;; *) e=jpg;; esac; '
      + 'cp "$1" "$d/google-image-$(date +%Y%m%d-%H%M%S).$e"', "sh", file]
    helper.startDetached()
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
  // Google's check opens in a window on its own workspace: the island steps
  // out of the way meanwhile (see verifier).
  function verify() {
    if (verifier.running) return
    verifier.running = true
    host.view = "rest"
  }
  function copy() { copyText(text) }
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

  readonly property bool thinking: busy && !text && !error && !generating
  // A compact pill while it thinks, then wide enough for the answer. Google's
  // search keeps the island's resting height while it loads, only wider.
  readonly property bool searching: google && thinking
  readonly property int surfaceWidth: searching ? 220 : thinking ? 280 : google ? 720 : 580
  readonly property int surfacePadding: searching ? 0 : thinking ? 14 : 28
  // Google's full answer takes the island's usual corners (0: the default);
  // the compact pill and the AIs' answers keep Siri's rounder ones.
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

    // Google making an image: its line, and a card the image's shape with a
    // glow drifting round its edges (as on Google's page).
    Column {
      visible: answer.google && answer.generating
      Layout.fillWidth: true
      spacing: 10
      Text {
        id: makingLine
        text: answer.generatingLabel || "Generating image…"
        color: answer.host.theme.secondary
        font.family: answer.host.theme.textFontFamily
        font.pixelSize: answer.host.theme.size.title3
        SequentialAnimation on opacity {
          running: answer.generating && answer.active
          loops: Animation.Infinite
          NumberAnimation { from: 1; to: 0.45; duration: 900; easing.type: Easing.InOutSine }
          NumberAnimation { from: 0.45; to: 1; duration: 900; easing.type: Easing.InOutSine }
        }
      }
      ClippingRectangle {
        id: makingCard
        width: parent.width
        height: Math.round(width * 9 / 16)
        radius: 16
        color: answer.host.theme.fill("subtle")
        // A soft colour wash circling behind a slightly smaller card, so only
        // a glowing rim shows.
        Rectangle {
          id: wash
          width: parent.width * 1.6
          height: width
          anchors.centerIn: parent
          rotation: 0
          gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.35; color: Qt.rgba(0.26, 0.52, 0.96, 0.55) }
            GradientStop { position: 0.55; color: Qt.rgba(0.20, 0.66, 0.33, 0.55) }
            GradientStop { position: 0.8; color: "transparent" }
          }
          NumberAnimation on rotation {
            running: answer.generating && answer.active
            from: 0; to: 360; duration: 4000; loops: Animation.Infinite
          }
        }
        Rectangle {
          anchors.fill: parent
          anchors.margins: 3
          radius: 14
          color: answer.host.theme.background
          opacity: 0.92
        }
      }
    }

    // Room for the dots (drawn over the layout, below) while it thinks.
    Item {
      visible: answer.thinking && !answer.searching
      Layout.preferredWidth: dots.implicitWidth
      Layout.preferredHeight: dots.implicitHeight
      Layout.leftMargin: 2
    }

    // Searching Google: three dots in the theme's text colour (white on a
    // dark theme), pulsing in turn,
    // at the island's resting height.
    Item {
      visible: answer.searching
      Layout.fillWidth: true
      Layout.preferredHeight: answer.host.clockHeight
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
            color: answer.host.theme.text
            opacity: 0.3
            SequentialAnimation on opacity {
              running: answer.searching && answer.active
              loops: Animation.Infinite
              PauseAnimation { duration: index * 160 }
              NumberAnimation { to: 1; duration: 320; easing.type: Easing.OutQuad }
              NumberAnimation { to: 0.3; duration: 320; easing.type: Easing.InQuad }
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
      Layout.preferredHeight: Math.min(shownHeight, 460)
      contentHeight: shownHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      NumberAnimation { id: revealSources; target: scroller; property: "contentY"; duration: 320; easing.type: Easing.OutCubic }
      // Scrolling, the same for every input: a touchpad (pixel deltas)
      // follows the fingers one to one, with no inertia of Qt's on top; a
      // mouse wheel steps ~3 lines a notch, gliding, its notches adding up.
      // Always inside the answer's bounds, on whole pixels. (A touchscreen
      // still drags the Flickable itself.)
      pixelAligned: true
      flickDeceleration: 4000
      maximumFlickVelocity: 3000
      readonly property real maxY: Math.max(0, contentHeight - height)
      function scrollTo(y) { contentY = Math.round(Math.max(0, Math.min(maxY, y))) }
      NumberAnimation { id: wheelGlide; target: scroller; property: "contentY"; duration: 140; easing.type: Easing.OutCubic }
      WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function(event) {
          revealSources.stop()
          scroller.cancelFlick()
          if (event.pixelDelta.y !== 0) {
            wheelGlide.stop()
            scroller.scrollTo(scroller.contentY - event.pixelDelta.y)
          } else if (event.angleDelta.y !== 0) {
            var from = wheelGlide.running ? wheelGlide.to : scroller.contentY
            wheelGlide.stop()
            wheelGlide.to = Math.round(Math.max(0, Math.min(scroller.maxY, from - event.angleDelta.y / 120 * 72)))
            wheelGlide.start()
          }
          event.accepted = true
        }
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

      // Google: block by block, like the search page: headings, paragraphs,
      // bullets and code, each followed by a chip for its sources ("Wikipedia
      // +2"), which opens the first of them.
      Column {
        id: blockList
        visible: answer.google && answer.blocks.length > 0 && !answer.error
        x: scroller.inset
        width: scroller.width - scroller.inset - answer.gutter
        spacing: 12
        // The question, as the answer's title (scrolls with it).
        Text {
          visible: answer.question !== ""
          width: blockList.width
          bottomPadding: 8
          text: answer.question
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          color: answer.host.theme.text
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.title1
          font.weight: Font.DemiBold
        }
        PhotoCarousel { id: photoCarousel; answer: answerView }
        QuickLinks { answer: answerView; width: blockList.width }
        Repeater {
          model: answer.blocks
          delegate: Column {
            id: block
            required property var modelData
            readonly property var cites: modelData.cites || []
            width: blockList.width
            spacing: 6
            readonly property string kind: modelData.kind
            // Text, headings, list items (numbered, nested), quotes and code:
            // one line of text, rich (bold, italics) when it has any.
            Item {
              visible: block.kind !== "table" && block.kind !== "image" && block.kind !== "code" && block.kind !== "products" && block.kind !== "places" && block.kind !== "map" && block.kind !== "generated"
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
              Text {
                id: blockText
                readonly property bool item: block.kind === "item"
                readonly property string marker: item ? (block.modelData.marker || "•") + "  " : ""
                readonly property bool rich: !!block.modelData.rich && block.kind !== "code"
                width: parent.width
                // Bold as semibold (a full bold glares on the island), inline
                // code in monospace.
                text: rich ? marker + block.modelData.rich
                    .replace(/<b>/g, '<span style="font-weight:600">').replace(/<\/b>/g, "</span>")
                    .replace(/<code>/g, '<span style="font-family:monospace">').replace(/<\/code>/g, "</span>")
                  : marker + block.modelData.text
                textFormat: rich ? Text.RichText : Text.PlainText
                wrapMode: block.kind === "code" ? Text.WrapAnywhere : Text.Wrap
                color: answer.host.theme.text
                leftPadding: block.kind === "code" ? 14 : block.kind === "quote" ? 14 : item ? (block.modelData.level || 0) * 20 : 0
                rightPadding: block.kind === "code" ? 14 : 0
                // Headings get room above them, apart from what came before. A
                // formula on its own is centred, larger, in a serif face (as on
                // Google's page).
                topPadding: block.kind === "heading" ? 10 : block.kind === "math" ? 6 : 0
                bottomPadding: block.kind === "math" ? 6 : 0
                horizontalAlignment: block.kind === "math" ? Text.AlignHCenter : Text.AlignLeft
                font.family: block.kind === "math" ? "serif" : answer.host.theme.textFontFamily
                font.pixelSize: block.kind === "heading" || block.kind === "math" ? answer.host.theme.size.title2
                  : answer.host.theme.size.title3
                font.weight: block.kind === "heading" ? Font.DemiBold : Font.Normal
                font.italic: block.kind === "quote"
                lineHeight: 1.2
              }
            }
            CodeCard { answer: answerView; block: parent; width: parent.width }
            TableCard { answer: answerView; block: parent; width: parent.width }
            PlaceCards { answer: answerView; block: parent; width: parent.width }
            MapBlock { answer: answerView; block: parent; width: parent.width }
            ProductShelf { answer: answerView; block: parent; width: parent.width }
            GeneratedImage { answer: answerView; block: parent }
            // A picture inside the answer (a chart, a diagram), at the
            // column's width at most, with rounded corners.
            Item {
              visible: block.kind === "image" && !!block.modelData.src
              width: parent.width
              height: visible ? Math.min(280, picture.implicitHeight > 0 ? picture.implicitHeight * Math.min(1, width / picture.implicitWidth) : 180) : 0
              Image {
                id: picture
                anchors.fill: parent
                source: block.modelData.src ? "file://" + block.modelData.src : ""
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                asynchronous: true
                smooth: true
                sourceSize.width: Math.round(block.width * 2)
              }
            }
            Rectangle {
              visible: block.cites.length > 0
              width: Math.min(citeLabel.implicitWidth + 18 + (citeIcon.visible ? 19 : 0), block.width)
              height: 22
              radius: 11
              color: answer.host.theme.fill(citeMouse.containsMouse ? "strong" : "subtle")
              ClippingRectangle {
                id: citeIcon
                readonly property string icon: block.cites.length ? answer.citeIconFor(block.cites[0]) : ""
                visible: icon !== ""
                x: 5
                anchors.verticalCenter: parent.verticalCenter
                width: visible ? 14 : 0
                height: 14
                radius: 7
                color: answer.host.theme.solid("raised")
                Image {
                  anchors.fill: parent
                  source: citeIcon.icon ? "file://" + citeIcon.icon : ""
                  fillMode: Image.PreserveAspectCrop
                  sourceSize.width: 64
                  sourceSize.height: 64
                  smooth: true
                  mipmap: true
                }
              }
              Text {
                id: citeLabel
                anchors.left: citeIcon.visible ? citeIcon.right : parent.left
                anchors.leftMargin: citeIcon.visible ? 5 : 9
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
        SourcesFooter {
          answer: answerView
          width: blockList.width
          onOpened: Qt.callLater(function() {
            revealSources.to = Math.max(0, scroller.contentHeight - scroller.height)
            revealSources.restart()
          })
        }
      }
    }

    // Google: the answer's pictures, then Copy and the search in the
    // browser (its sources are the chips under each block).
    RowLayout {
      visible: answer.google && !answer.busy && answer.searchUrl !== ""
      Layout.fillWidth: true
      Rectangle {
        visible: answer.text !== "" && !answer.needsSignin && !answer.blocked
        scale: googleCopyMouse.pressed ? 0.95 : 1
        Behavior on scale { MotionAnimation { theme: answer.host.theme; pace: googleCopyMouse.pressed ? "press" : "standard" } }
        implicitWidth: googleCopyLabel.implicitWidth + 28
        implicitHeight: 30
        radius: 15
        color: answer.host.theme.fill(googleCopyMouse.containsMouse ? "stronger" : "raised")
        Text {
          id: googleCopyLabel
          anchors.centerIn: parent
          text: "Copy"
          color: answer.host.theme.text
          font.family: answer.host.theme.textFontFamily
          font.pixelSize: answer.host.theme.size.callout
          font.weight: Font.Medium
        }
        MouseArea {
          id: googleCopyMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: answer.copy()
        }
      }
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
          text: answer.blocked ? (verifier.running ? "Verifying…" : "Verify")
            : answer.needsSignin ? (answer.ask.accountBusy ? "Signing in…" : "Sign in to Google") : "Open in Google"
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

  // Thinking: Siri's glowing dots in a compact pill. Over the layout rather
  // than in it, so they fade out on top of the first words instead of pushing
  // them down; they keep spinning until they're gone.
  SiriDots {
    id: dots
    x: 2
    width: implicitWidth
    height: implicitHeight
    opacity: answer.thinking && !answer.searching ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { id: opacityMotion2; MotionAnimation { theme: answer.host.theme; pace: towards(opacityMotion2.targetValue, answer.thinking ? "fade" : "exit"); curve: "fade" } }
    running: visible && answer.active
  }

  // Copy: out of the way until you hover, floating over the bottom corner so
  // it doesn't take space from the answer.
  Rectangle {
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.bottomMargin: -4
    // Google's answer has its own Copy, beside Open in Google.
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

  // An image shown large, over the answer: as big as fits, its download
  // button, and a close button (or Esc, or a click outside it).
  Rectangle {
    visible: answer.expandedImage !== ""
    anchors.fill: parent
    anchors.margins: -answer.surfacePadding + 6
    z: 50
    radius: 24
    color: Qt.rgba(0, 0, 0, 0.88)
    MouseArea { anchors.fill: parent; onClicked: answer.expandedImage = "" }
    Image {
      id: large
      anchors.fill: parent
      anchors.margins: 18
      source: answer.expandedImage ? "file://" + answer.expandedImage : ""
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
      mipmap: true
      MouseArea { anchors.centerIn: parent; width: large.paintedWidth; height: large.paintedHeight }
    }
    Row {
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: 12
      spacing: 8
      DownloadButton { answer: answerView; file: answer.expandedImage }
      Rectangle {
        width: 34
        height: 34
        radius: 17
        color: answer.host.theme.solid(closeMouse.containsMouse ? "stronger" : "raised")
        Text {
          anchors.centerIn: parent
          text: "󰅖"
          color: answer.host.theme.text
          font.family: answer.host.theme.fontFamily
          font.pixelSize: answer.host.theme.px(17)
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        MouseArea {
          id: closeMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: answer.expandedImage = ""
        }
      }
    }
  }
}
