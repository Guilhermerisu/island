import QtQuick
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
    google: { name: "Google", cli: "google", glyph: "", tile: "#ffffff", ink: "#4285f4" },
    claude: { name: "Claude", cli: "claude", glyph: "", tile: "#d97757", ink: "#ffffff" },
    codex: { name: "Codex", cli: "codex", glyph: "", tile: "#f2f2f2", ink: "#000000" },
    gemini: { name: "Gemini", cli: "agy", glyph: "✦", tile: "#1a73e8", ink: "#ffffff" }
  })
  readonly property var provider: providers[addon.option("with")] || providers.google
  // Reads a search's AI Overview off Google in a hidden web view.
  readonly property string overviewScript: String(Qt.resolvedUrl("search/overview.py")).replace(/^file:\/\//, "")
  // Opens a link in the default browser: its open window, or the first empty workspace.
  readonly property string openScript: String(Qt.resolvedUrl("search/open.py")).replace(/^file:\/\//, "")
  readonly property string geminiModel: addon.option("geminiModel") || "gemini-3.8-flash-low"
  readonly property string claudeModel: addon.option("claudeModel") || "haiku"
  readonly property string codexModel: addon.option("codexModel") || "gpt-5.6-terra"

  property string question: ""
  function ask(text) {
    text = String(text || "").trim()
    if (!text) return
    question = text
    host.view = "answer"
  }

  // The Ask row: first when the text reads like a question.
  function launcherRow(text) {
    return {
      glyph: provider.glyph, tile: provider.tile, ink: provider.ink,
      label: "Ask " + provider.name, detail: "“" + text + "”",
      first: looksLikeQuestion(text),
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
