import QtQuick
import Quickshell
import Quickshell.Io
import ".."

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
  // offer to install it.
  property bool webkitReady: true
  Process {
    running: true
    command: ["python3", "-c", "import gi; gi.require_version('WebKit2', '4.1'); from gi.repository import WebKit2"]
    onExited: function(code) {
      askAddon.webkitReady = code === 0
      if (!askAddon.webkitReady && askAddon.chosen === askAddon.providers.google)
        askAddon.host.addons.setOption("ask", "with", "claude")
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
  readonly property var account: {
    var picked = Number(addon.option("googleAccount") || 0)
    return signedInAccounts.filter(function(a) { return a.index === picked })[0] || signedInAccounts[0] || null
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
    runAccountJob(signedIn ? ["--add-account"] : ["--signin", question || "google"], function(out) {
      // Signed in (not just a window closed): the answer, searched again.
      if (/"signed-in"/.test(out)) askAddon.reopen()
    })
  }
  // A remembered account whose session ended: its sign-in, its email in.
  function signInAs(email) {
    host.view = "rest"
    runAccountJob(["--add-account", email], function(out) { if (/"signed-in"/.test(out)) askAddon.reopen() })
  }
  // The answer to the last question, searched anew.
  function reopen() { if (question) search() }
  // Google signs out only all accounts at once.
  function signOut() { host.addons.setOption("ask", "googleAccount", 0); runAccountJob(["--signout"]) }
  function switchAccount(index) { host.addons.setOption("ask", "googleAccount", index) }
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

  // The settings: "Google account", a menu of the accounts (as the answer's),
  // with WebKit there; "Install WebKit" without it (not wired up yet).
  function optionShown(key) { return key === "webkit" ? !webkitReady : key === "account" ? webkitReady : true }
  function buttonLabel(key) { return key === "webkit" ? "Install WebKit" : "" }
  function optionChoices(key) {
    if (key !== "account") return null
    if (!signedIn) return [{ label: accountBusy ? "Signing in…" : "Sign in", value: "signin" }]
    return accounts.map(function(a) {
      return { label: a.email + (a.signedIn === false ? " (signed out)" : ""), value: a.index }
    }).concat([{ label: "Add account", value: "add" }, { label: "Sign out of all accounts", value: "out" }])
  }
  function optionValue(key) { return key === "account" ? (account ? account.index : "signin") : undefined }
  function optionPicked(key, value) {
    if (key !== "account") return false
    if (value === "signin" || value === "add") signIn()
    else if (value === "out") signOut()
    else {
      var a = accounts.filter(function(x) { return x.index === value })[0]
      if (a && a.signedIn === false) signInAs(a.email)
      else switchAccount(value)
    }
    return true
  }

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
  readonly property bool hasHub: provider && provider.cli === "google"
  // Pictures pasted into the launcher's search go with the question: only
  // to Google (see SearchField's takesImages).
  readonly property bool takesPictures: provider && provider.cli === "google"
  function openHub() {
    hubRequested()
    host.view = "answer"
  }
  // The answer's state (set by AnswerView): "working", "done", or "" (none).
  property string answerState: ""
  halo: host.view === "answer" ? "" : answerState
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
