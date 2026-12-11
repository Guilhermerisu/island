import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Manages Hyprland's compositor backdrop blur for the Island layer surface
// (`omarchy-island`) while Liquid Glass is enabled.
//
// Only touches Hyprland when Liquid Glass is active. Probes the user's own
// `decoration:blur:enabled` lazily once so disabling Liquid Glass cleanly
// removes our layer rule and restores the user's original blur switch.
//
// Deliberately does NOT tear down on Component.onDestruction so a plugin
// hot-reload or shell restart cannot race and disable the new instance's rule.
Item {
  id: hyprGlass
  property bool active: false
  // Alpha threshold for Hyprland's blur mask: glass fills stay >= 0.16 while
  // drop shadows stay <= 0.11 in glass mode, preventing blur halo bleed.
  property real ignoreAlpha: 0.12

  property bool _probed: false
  property bool _systemBlurEnabled: true
  property bool _overrodeGlobalBlur: false
  property bool _ruleInstalled: false

  onActiveChanged: sync()
  onIgnoreAlphaChanged: if (active) applyRule()
  Component.onCompleted: if (active) applyDelay.restart()

  // Re-apply after Hyprland config reloads (e.g. Omarchy theme switches) which
  // reset runtime Lua layer rules.
  Connections {
    target: Hyprland
    enabled: hyprGlass.active
    function onRawEvent(event) {
      if (event && String(event.name || "") === "configreloaded")
        applyDelay.restart()
    }
  }

  Timer {
    id: applyDelay
    interval: 150
    onTriggered: if (hyprGlass.active) hyprGlass.sync()
  }

  function sync() {
    if (active) {
      applyRule()
      ensureGlobalBlur()
    } else {
      teardown()
    }
  }

  function applyRule() {
    var alpha = Math.max(0.05, Math.min(0.95, Number(ignoreAlpha) || 0.12)).toFixed(2)
    var lua = "if _G.omarchy_island_glass_rule then _G.omarchy_island_glass_rule:set_enabled(false) end "
      + "_G.omarchy_island_glass_rule = hl.layer_rule({ "
      + "match = { namespace = \"^omarchy-island$\" }, "
      + "blur = true, blur_popups = true, ignore_alpha = " + alpha + " })"
    Quickshell.execDetached(["hyprctl", "eval", lua])
    _ruleInstalled = true
  }

  function ensureGlobalBlur() {
    if (!_probed) {
      if (!blurProbe.running) blurProbe.running = true
      return
    }
    if (!_systemBlurEnabled && !_overrodeGlobalBlur) {
      Quickshell.execDetached(["hyprctl", "eval",
        "hl.config({ decoration = { blur = { enabled = true } } })"])
      _overrodeGlobalBlur = true
    }
  }

  function teardown() {
    if (_ruleInstalled) {
      Quickshell.execDetached(["hyprctl", "eval",
        "if _G.omarchy_island_glass_rule then _G.omarchy_island_glass_rule:set_enabled(false); _G.omarchy_island_glass_rule = nil end"])
      _ruleInstalled = false
    }
    if (_overrodeGlobalBlur) {
      Quickshell.execDetached(["hyprctl", "eval",
        "hl.config({ decoration = { blur = { enabled = " + (_systemBlurEnabled ? "true" : "false") + " } } })"])
      _overrodeGlobalBlur = false
    }
  }

  Process {
    id: blurProbe
    running: false
    command: ["hyprctl", "getoption", "decoration:blur:enabled", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        var on = true
        var parsed = null
        try {
          parsed = JSON.parse(this.text)
          if (typeof parsed.bool === "boolean") on = parsed.bool
        } catch (e) {
          console.warn("island: failed to probe decoration:blur:enabled:", e)
        }
        hyprGlass._systemBlurEnabled = on
        hyprGlass._probed = true
        if (hyprGlass.active) hyprGlass.ensureGlobalBlur()
      }
    }
  }
}
