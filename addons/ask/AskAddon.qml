import QtQuick
import Quickshell
import Quickshell.Io
import ".."
import "google/tones.js" as Tones

// Ask: text typed in the launcher is searched on Google, and the search's AI
// Overview shown in the island (the default; see search/overview.py), or sent
// to Claude, Codex, or Gemini through the command-line tool you're signed in
// to (the Ask row, see launcherRow), answered Siri-style (see AnswerView).
Addon {
  id: askAddon
  views: [{ name: "answer", component: answerView }]
  launcherHint: "ask"

  Component {
    id: answerView
    AnswerView { host: askAddon.host; ask: askAddon; active: askAddon.host.view === "answer" }
  }

  readonly property var providers: ({
    // The coloured G, on no tile.
    google: { name: "Google", cli: "google", glyph: "", icon: Qt.resolvedUrl("../../assets/google-g.svg"), tile: "transparent", ink: "#4285f4" },
    claude: { name: "Claude", cli: "claude", glyph: "", tile: "#d97757", ink: "#ffffff" },
    codex: { name: "Codex", cli: "codex", glyph: "", tile: "#f2f2f2", ink: "#000000" },
    gemini: { name: "Gemini", cli: "agy", glyph: "✦", tile: "#1a73e8", ink: "#ffffff" }
  })
  // Google's answers are read in WebKitGTK (see search/overview.py). Without
  // it, Ask switches to Claude for good (kept even if WebKit turns up later:
  // only installing it from the settings switches back), and the settings
  // offer to install it (see installWebkit).
  property bool webkitReady: true
  Process {
    id: webkitCheck
    running: true
    command: ["python3", "-c", "import gi; gi.require_version('WebKit2', '4.1'); from gi.repository import WebKit2"]
    onExited: function(code) {
      askAddon.webkitReady = code === 0
      if (!askAddon.webkitReady && askAddon.chosen === askAddon.providers.google)
        askAddon.host.addons.setOption("ask", "with", "claude")
      // Installed from the settings: back to Google.
      if (askAddon.webkitReady && askAddon.installing) {
        askAddon.installing = false
        askAddon.host.addons.setOption("ask", "with", "google")
      }
    }
  }
  // "Install WebKit": its packages installed in a terminal the user sees
  // (sudo asks for the password there; see the host's runInTerminal), the
  // island closed out of its way; checked for every few seconds meanwhile,
  // for 15 minutes at most.
  property bool installing: false
  // Looked for again (an answer found it gone: see AnswerView's needsWebkit).
  function recheckWebkit() { if (!webkitCheck.running) webkitCheck.running = true }
  function installWebkit() {
    if (installing) return
    installing = true
    installStarted = Date.now()
    host.runInTerminal("if command -v omarchy-pkg-add >/dev/null; then omarchy-pkg-add webkit2gtk-4.1 python-gobject; "
      + "else sudo pacman -S --needed webkit2gtk-4.1 python-gobject; fi")
    host.view = "rest"
  }
  property real installStarted: 0
  Timer {
    running: askAddon.installing
    interval: 3000
    repeat: true
    onTriggered: {
      if (Date.now() - askAddon.installStarted > 15 * 60000) askAddon.installing = false
      else askAddon.recheckWebkit()
    }
  }
  readonly property var chosen: providers[addon.option("with")] || providers.google
  readonly property var provider: chosen === providers.google && !webkitReady ? providers.claude : chosen
  // Reads a search's AI Overview off Google in a hidden web view.
  readonly property string overviewScript: String(Qt.resolvedUrl("search/overview.py")).replace(/^file:\/\//, "")
  // Opens a link in the default browser: its open window, or the first empty workspace.
  readonly property string openScript: String(Qt.resolvedUrl("search/open.py")).replace(/^file:\/\//, "")
  readonly property string geminiModel: addon.option("geminiModel") || "gemini-3.8-flash-low"
  readonly property string claudeModel: addon.option("claudeModel") || "haiku"
  readonly property string codexModel: addon.option("codexModel") || "gpt-5.6-terra"

  // Google accounts signed in to the island's search profile (see
  // search/overview.py --accounts): [{ index, name, email, photo }], read
  // from the accounts.json the script keeps. The one searches go as is
  // picked in the answer's account menu (its index, Google's authuser).
  readonly property string profileDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/island/search-webkit"
  property var accounts: []
  // Accounts with a session (Google also lists ones it remembers whose
  // session ended: shown to sign in again).
  readonly property var signedInAccounts: accounts.filter(function(a) { return a.signedIn !== false })
  readonly property bool signedIn: signedInAccounts.length > 0
  // Kept by its email (Google renumbers its accounts as they sign in and
  // out: an index would come to mean another one); a number, as earlier
  // versions kept it, still read as its index.
  readonly property var account: {
    var picked = String(addon.option("googleAccount") || "")
    var byEmail = signedInAccounts.filter(function(a) { return a.email === picked })[0]
    var byIndex = /^\d+$/.test(picked) ? signedInAccounts.filter(function(a) { return a.index === Number(picked) })[0] : null
    return byEmail || byIndex || signedInAccounts[0] || null
  }
  FileView {
    path: askAddon.profileDir + "/accounts.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { askAddon.accounts = JSON.parse(text()).accounts || [] } catch (e) { askAddon.accounts = [] }
    }
    onLoadFailed: askAddon.accounts = []
  }
  // Signing in (the first account, or one more), out (all), or refreshing the
  // list: one at a time; each rewrites accounts.json.
  Process {
    id: accountJob
    stdout: StdioCollector { id: accountOutput; waitForEnd: true }
    // Its callback gets what the script printed.
    onExited: if (askAddon.afterAccountJob) { var then = askAddon.afterAccountJob; askAddon.afterAccountJob = null; then(String(accountOutput.text || "")) }
  }
  property var afterAccountJob: null
  readonly property bool accountBusy: accountJob.running
  function runAccountJob(args, then) {
    if (accountJob.running) return
    afterAccountJob = then || null
    accountJob.command = ["python3", overviewScript].concat(args)
    accountJob.running = true
  }
  // Google's window opens on its own workspace, so the island steps out of
  // the way; once signed in, the answer comes back, searched again.
  function signIn() {
    host.view = "rest"
    runAccountJob(signedIn ? ["--add-account"] : ["--signin", question || "google"], reopenSignedIn)
  }
  // A remembered account whose session ended: its sign-in, its email in.
  function signInAs(email) {
    host.view = "rest"
    runAccountJob(["--add-account", email], reopenSignedIn)
  }
  // The answer to the last question, searched anew.
  function reopen() { if (question) search() }
  // A sign-in's end: signed in (not just a window closed), the answer
  // searched again.
  function reopenSignedIn(out) { if (/"signed-in"/.test(out)) reopen() }
  // Google signs out only all accounts at once.
  function signOut() { host.addons.setOption("ask", "googleAccount", ""); runAccountJob(["--signout"]) }
  function switchAccount(email) { host.addons.setOption("ask", "googleAccount", email) }
  // One account off the island, at once (several in a row are taken in
  // turn); signing in to it again brings it back. See overview.py --remove.
  function removeAccount(email) {
    accounts = accounts.filter(function(a) { return a.email !== email })
    removals = removals.concat([email])
    if (!removeJob.running) removeNext()
  }
  property var removals: []
  function removeNext() {
    if (!removals.length) return
    removeJob.command = ["python3", overviewScript, "--remove", removals[0]]
    removals = removals.slice(1)
    removeJob.running = true
  }
  Process { id: removeJob; onExited: askAddon.removeNext() }

  // The settings: "Install WebKit", without it (the accounts are the
  // answer's: see google/AccountButton).
  function optionShown(key) { return key === "webkit" ? !webkitReady : true }
  function buttonLabel(key) { return key === "webkit" ? (installing ? "Installing…" : "Install WebKit") : "" }
  function buttonPressed(key) { if (key === "webkit") installWebkit() }
  // Google picked in "Ask with": applied only once WebKit's there.
  function optionBlocked(key, value) { return key === "with" && value === "google" && !webkitReady ? "Install WebKit first" : "" }

  property string question: ""
  // The pictures asked about with it (pasted into the search; Google only).
  property var questionImages: []
  function ask(text) {
    text = String(text || "").trim()
    // (Pictures alone are a question too.)
    if (!text && !(host.searchImages || []).length) return
    question = text
    questionImages = (host.searchImages || []).slice()
    host.searchImages = []
    search()
  }

  // The answer opens as it's asked, the dots up while it comes (see
  // AnswerView). Closed while it's coming (Esc, a click outside), it goes
  // to the background: the island back at rest, ringed in Google's colours
  // (see Addon's `halo`, IslandHalo), the answer waiting there, coming or
  // in, to be opened (a click on the clock, or the island's `answer`
  // keybinding), for `keptFor` at most. Closed once it's in, it goes; sent
  // there by the keybinding, it stays, in or not.
  signal searchRequested()
  // The `answer` keybinding, the answer open: to the background (see
  // Island.qml).
  signal backgroundRequested()
  // Google's hub (see AnswerView's hub): the `answer` keybinding with
  // nothing under way.
  signal hubRequested()
  // Asking Google (the hub, pictures, conversations are its own).
  readonly property bool google: provider && provider.cli === "google"
  // Pictures pasted into the launcher's search go with the question: only
  // to Google (see SearchField's takesImages).
  readonly property bool takesPictures: google
  function openHub() {
    hubRequested()
    host.view = "answer"
  }
  // The `answer` keybinding (see Island.qml): the answer shown, to the
  // background (never closed by it: the hub, empty, just closes); one in
  // the background, shown; none, Google's hub (a conversation to start).
  function toggleAnswer() {
    if (host.view === "answer") backgroundRequested()
    else if (answerState) host.view = "answer"
    else if (google) openHub()
  }
  // The answer's state (set by AnswerView): "working", "done", or "" (none).
  property string answerState: ""
  halo: host.view === "answer" ? "" : answerState
  haloTones: Tones.google
  function haloClicked() { host.view = "answer" }
  readonly property int keptFor: 30 * 60 * 1000
  function search() {
    searchRequested()
    host.view = "answer"
  }

  // The Ask row: first when the text reads like a question.
  function launcherRow(text) {
    var pictures = (host.searchImages || []).length
    if (!text && !pictures) return null
    return {
      glyph: provider.glyph, icon: provider.icon || "", tile: provider.tile, ink: provider.ink,
      label: "Ask " + provider.name,
      detail: [text ? "“" + text + "”" : "", pictures ? pictures + (pictures > 1 ? " pictures" : " picture") : ""]
        .filter(function(part) { return part }).join("  ·  "),
      // First when it reads as a question, or with pictures pasted in.
      first: looksLikeQuestion(text) || pictures > 0,
      run: function() { askAddon.ask(text) }
    }
  }
  function looksLikeQuestion(text) {
    if (/\?$/.test(text)) return true
    var words = text.split(/\s+/)
    return words.length >= 3
      && /^(who|what|when|where|why|how|which|whose|can|could|should|would|is|are|was|were|do|does|did|will|explain|write|tell|give|summari[sz]e|translate|define|compare|help)$/i.test(words[0])
  }
}
