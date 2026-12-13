import QtQuick
import Quickshell.Io

// The audio modes of connected Bluetooth devices, through pactl (PipeWire's
// pulse server): which cards are Bluetooth, whether each can play in high
// quality (A2DP) and as a headset (HFP/HSP), and which it's in. Some
// headphones come back in headset mode, mono and muffled, with no call going
// on; set() puts them back. Read while `active`, every couple of seconds,
// since nothing else reports a profile change.
Item {
  id: audio
  property bool active: false

  // Address -> { card, hifi, headset, mode, codec }: the card's name, the
  // profile used for each mode ("" when the device has none), the mode it's
  // in ("hifi" | "headset" | "off" | "other"), and the codec it plays with.
  property var cards: ({})
  // Address -> the mode just asked for, shown until pactl reports it.
  property var wanted: ({})

  function modeOf(profile) {
    if (/^a2dp-sink/.test(profile)) return "hifi"
    if (/^headset-head-unit/.test(profile)) return "headset"
    if (profile === "off") return "off"
    return "other"
  }
  // The best profile of a mode: the available one PipeWire ranks highest,
  // which is the best codec both ends speak.
  function bestOf(profiles, mode) {
    var best = "", rank = -1
    for (var name in profiles) {
      var p = profiles[name]
      if (modeOf(name) !== mode || p.available === false) continue
      if (p.priority > rank) { best = name; rank = p.priority }
    }
    return best
  }
  function parse(text) {
    var list
    try { list = JSON.parse(text) } catch (e) { return }
    var next = {}
    for (var i = 0; i < list.length; i++) {
      var c = list[i]
      if (!/^bluez_card\./.test(c.name || "")) continue
      var props = c.properties || {}
      var address = String(props["api.bluez5.address"] || c.name.slice(11).replace(/_/g, ":")).toUpperCase()
      var profiles = c.profiles || {}
      var active = String(c.active_profile || "")
      var desc = profiles[active] ? String(profiles[active].description || "") : ""
      var codec = desc.match(/codec ([^)]+)\)/)
      next[address] = {
        card: c.name,
        hifi: bestOf(profiles, "hifi"),
        headset: bestOf(profiles, "headset"),
        mode: modeOf(active),
        codec: codec ? codec[1] : ""
      }
    }
    // Drop a wish pactl has caught up with.
    var still = {}
    for (var a in wanted) if (next[a] && next[a].mode !== wanted[a]) still[a] = wanted[a]
    wanted = still
    cards = next
  }

  // The device's modes, or null when it has no audio or only one mode.
  function forAddress(address) {
    var c = cards[String(address).toUpperCase()]
    if (!c || !c.hifi || !c.headset) return null
    var w = wanted[String(address).toUpperCase()]
    return { mode: w || c.mode, codec: w && w !== c.mode ? "" : c.codec, switching: !!w }
  }
  function set(address, mode) {
    var key = String(address).toUpperCase()
    var c = cards[key]
    if (!c) return
    var profile = mode === "hifi" ? c.hifi : mode === "headset" ? c.headset : ""
    if (!profile || c.mode === mode) return
    var w = {}
    for (var k in wanted) w[k] = wanted[k]
    w[key] = mode
    wanted = w
    setter.command = ["pactl", "set-card-profile", c.card, profile]
    setter.running = true
    wantedTimeout.restart()
  }
  function refresh() { if (!reader.running) reader.running = true }

  Process {
    id: reader
    command: ["pactl", "-f", "json", "list", "cards"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: audio.parse(text) }
  }
  Process {
    id: setter
    onExited: audio.refresh()
  }
  Timer {
    interval: 2000
    repeat: true
    triggeredOnStart: true
    running: audio.active
    onTriggered: audio.refresh()
  }
  // A switch that never took (the device refused it): show what it's in.
  Timer { id: wantedTimeout; interval: 6000; onTriggered: audio.wanted = ({}) }
}
