import QtQuick
import Qt.labs.folderlistmodel
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import "addons"
import "components"
import "services"
import "views"
import "components/Squircle.js" as Squircle
// Omarchy's own OSD payload model, so what the island shows matches it.
import "file:///usr/share/omarchy/shell/plugins/osd/OsdModel.js" as OsdModel

Item {
  id: root
  property var shell: null
  property var manifest: null
  property var pluginRegistry: null
  property var barWidgetRegistry: null
  property var barConfig: ({})
  // Pictures pasted into the search (files, 10 at most), for the question
  // asked with them (see SearchField's takesImages, Ask).
  property var searchImages: []
  property string omarchyPath: ""

  // The resting island's pills, highest first: a screen recording, an
  // addon's ongoing activity (see addonPill), a download or system update,
  // then the media playing. None shows while the companion needs setting up.
  readonly property bool resting: view === "rest" && !setup.needsSetup
  readonly property bool recordingPill: resting && settings.screenRecordingActivity && recorder.active
  readonly property bool restingFree: resting && !recordingPill && !addons.ongoing
  readonly property bool downloadDone: restingFree
    && (downloads.finishedName !== "" || packages.finishedTitle !== "")
  readonly property bool downloadActive: restingFree && (downloads.active || packages.active) && !downloadDone
  readonly property bool downloadPill: downloadDone || downloadActive
  readonly property bool mediaPill: restingFree && !downloadPill && nowPlaying.playing && settings.mediaPill
  // The live-activity pills' height, and the resting clock's.
  // The gap between the screen's top edge and the island; none with the notch,
  // which hangs from the edge.
  readonly property real islandTop: settings.notch ? 0 : islandSettings.topGap
  readonly property real pillHeight: settings.notch ? 40 : 44
  readonly property real clockHeight: clockStacked ? (settings.notch ? 40 : 42) : (settings.notch ? 36 : 40)

  readonly property var nowPlaying: nowPlayingData
  NowPlaying { id: nowPlayingData; shell: root.shell; theme: root.theme }
  readonly property var recorder: screenRecorder
  ScreenRecorder { id: screenRecorder }
  readonly property var downloads: downloadTracker
  DownloadTracker { id: downloadTracker; enabled: root.settings.downloads }
  readonly property var packages: packageTracker
  PackageUpdateTracker { id: packageTracker; enabled: root.settings.systemUpdates }
  Process { id: downloadOpener }
  function openDownloads() {
    if (!downloads.active && downloads.finishedName === "") {
      packages.dismissFinished()
      return
    }
    var path = downloadDone ? downloads.finishedPath : downloads.folder
    downloads.dismissFinished()
    downloadOpener.command = ["sh", "-c", '[ -e "$1" ] && exec xdg-open "$1"; exec xdg-open "$(dirname "$1")"', "sh", path]
    downloadOpener.startDetached()
  }

  readonly property real volume: Pipewire.defaultAudioSink && Pipewire.defaultAudioSink.audio
    ? Pipewire.defaultAudioSink.audio.volume : -1
  // How far the volume can go: 150% with overdrive allowed in Settings,
  // otherwise the usual 100%.
  readonly property real volumeMax: settings.volumeBoost ? 1.5 : 1
  readonly property bool muted: !!(Pipewire.defaultAudioSink && Pipewire.defaultAudioSink.audio
    && Pipewire.defaultAudioSink.audio.muted)

  // While overdrive is on, the volume keys are bound to the island (see
  // companion/bindings.sh `volume`) and land here, so they follow the same
  // 150% ceiling and 100% detent as the slider and wheel. With it off they
  // stay on Omarchy's own binding.
  readonly property bool volumeKeys: !!settings.volumeBoost
  onVolumeKeysChanged: syncVolumeKeys()
  property bool volumeKeysStale: false
  Process {
    id: volumeKeySync
    onExited: if (root.volumeKeysStale) root.syncVolumeKeys()
  }
  function syncVolumeKeys() {
    if (volumeKeySync.running) { volumeKeysStale = true; return }
    volumeKeysStale = false
    volumeKeySync.command = ["bash", companionSetup.companionDir + "/bindings.sh", "volume", volumeKeys ? "on" : "off"]
    volumeKeySync.running = true
  }

  property double lastMuteKey: 0
  function stepVolume(action) {
    var sink = Pipewire.defaultAudioSink
    if (!sink || !sink.audio) return ""
    var audio = sink.audio
    var target
    if (action === "mute-toggle") {
      // Some keyboards bounce the mute key; the stock script ignores a second
      // toggle within 250ms too.
      var now = Date.now()
      if (now - lastMuteKey < 250) return String(Math.round(audio.volume * 100))
      lastMuteKey = now
      var nowMuted = !audio.muted
      audio.muted = nowMuted
      keyVolumeOsd(audio.volume, nowMuted, false)
      return String(Math.round(audio.volume * 100))
    }
    var up
    var amount
    if (action === "raise") { up = true; amount = 0.05 }
    else if (action === "lower") { up = false; amount = 0.05 }
    else {
      // The precise keys' "+1" / "-1" (see media.lua), one percent each.
      var precise = /^([+-])([0-9]+)$/.exec(String(action))
      if (!precise) return ""
      up = precise[1] === "+"
      amount = Number(precise[2]) / 100
    }
    var before = audio.volume
    var wasMuted = audio.muted
    var next = before + (up ? amount : -amount)
    // Crossing 100% lands on it, so one more press moves on.
    if (volumeMax > 1 && ((before < 1 && next > 1) || (before > 1 && next < 1)))
      next = 1
    // Raising stops at the setting's ceiling; lowering always comes back
    // down, even from a volume a previous overdrive setting left behind.
    target = up ? Math.min(volumeMax, next)
      : Math.max(0, Math.min(Math.max(volumeMax, before), next))
    audio.muted = false
    audio.volume = target
    // At the ceiling (or floor) nothing changes, so the sink watcher stays
    // quiet; show the HUD anyway so the key doesn't look dead. Compared with
    // the target, as PipeWire may not have applied the new volume yet.
    keyVolumeOsd(target, false, !wasMuted && Math.abs(target - before) < 0.001)
    return String(Math.round(target * 100))
  }
  // Feedback for a volume key. With the volume HUD on, the sink watcher shows
  // a change and only an unchanged level needs a nudge; with it off, the key
  // gets the OSD pill Omarchy's script would have sent.
  // `muted` is passed in, as PipeWire may not have applied it yet either.
  function keyVolumeOsd(level, muted, unchanged) {
    if (settings.volumeHud) {
      if (unchanged) showFeedback("", 1800, "volume")
      return
    }
    var percent = Math.round(level * 100)
    var silent = muted || percent === 0
    showOsd(JSON.stringify({ icon: silent ? "volume-muted" : "volume-high", value: String(percent), max: "100" }))
  }

  readonly property string wantedOutput: String(barConfig.output || "DP-1")
  // The configured output is connected, so the island stays on it; otherwise
  // it follows the focused monitor.
  readonly property bool outputPinned: {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++)
      if (screens[i].name === wantedOutput) return true
    return false
  }
  readonly property string outputName: {
    if (outputPinned) return wantedOutput
    var screens = Quickshell.screens
    var focused = Hyprland.focusedMonitor
    if (focused && focused.name) return String(focused.name)
    return screens.length ? String(screens[0].name) : ""
  }
  readonly property string home: Quickshell.env("HOME")

  readonly property var theme: themeData
  Theme { id: themeData; settings: root.settings; home: root.home }
  HyprlandGlass { id: hyprlandGlass; active: root.theme.isLiquidGlass }
  readonly property QtObject settings: islandSettings.values
  // The file behind them, and whether it read.
  readonly property var settingsStore: islandSettings
  IslandSettings { id: islandSettings; home: root.home }

  readonly property var clockDate: clock.date
  // The resting pill's text in the chosen Settings → Clock Format (one of
  // clockFormats), following the 24-hour and AM/PM switches.
  readonly property var clockFormats: [
    "time", "stackedDay", "stackedDate", "stackedFull",
    "day", "date", "short", "weekday", "full", "numeric"
  ]
  function isStackedClock(format) {
    return format === "stackedDay" || format === "stackedDate" || format === "stackedFull"
  }
  readonly property bool clockStacked: isStackedClock(settings.clockFormat)
  function formatClockTime(date) {
    var en = Qt.locale("en_US")
    return settings.clock24h ? en.toString(date, "HH:mm")
      : settings.clockAmPm ? en.toString(date, "h:mm AP")
      : en.toString(date, "h:mm AP").replace(/\s*[AP]M$/i, "")
  }
  function formatClockSub(date, format) {
    var en = Qt.locale("en_US")
    switch (format) {
    case "stackedDay": return en.toString(date, "dddd")
    case "stackedDate": return en.toString(date, "d MMM")
    case "stackedFull": return en.toString(date, "ddd d MMM")
    default: return ""
    }
  }
  readonly property string clockTimeText: formatClockTime(clockDate)
  readonly property string clockSubText: formatClockSub(clockDate, settings.clockFormat)
  readonly property string clockWidestText: clockTimeText.length > clockSubText.length ? clockTimeText : clockSubText
  readonly property string clockText: formatClock(clockDate, settings.clockFormat)
  function formatClock(date, format) {
    var en = Qt.locale("en_US")
    var time = formatClockTime(date)
    switch (format) {
    case "stackedDay":
    case "stackedDate":
    case "stackedFull":
      return time + "\n" + formatClockSub(date, format)
    case "day": return en.toString(date, "ddd") + " " + time
    case "date": return en.toString(date, "d MMM") + " " + time
    case "short": return en.toString(date, "ddd d MMM") + " " + time
    case "weekday": return en.toString(date, "dddd") + " " + time
    case "full": return en.toString(date, "ddd d MMM yyyy") + " " + time
    case "numeric": return en.toString(date, "dd/MM/yyyy") + " " + time
    default: return time
    }
  }
  property string view: "rest"
  // Settings opens on settingsPage (and, on Addons, with settingsAddon's
  // options out) the next time it's shown; both are cleared once taken.
  property string settingsPage: ""
  property string settingsAddon: ""
  function openSettings(page, addonId) {
    settingsPage = page || ""
    settingsAddon = addonId || ""
    view = "settings"
  }
  readonly property bool notificationPill: view === "feedback" && feedbackKind === "notification"
  readonly property bool volumePill: view === "feedback" && feedbackKind === "volume"
  readonly property bool osdPill: view === "feedback" && feedbackKind === "osd"
  readonly property bool clipboardPill: view === "feedback" && feedbackKind === "clipboard"
  readonly property bool activityPill: view === "feedback" && feedbackKind === "activity"
  readonly property bool workspacesPill: view === "feedback" && feedbackKind === "workspaces"
  // The addon whose pill is on the island, if any (see addons/Addon.qml):
  // the one shown for a moment, or at rest an ongoing one's.
  readonly property var addonPill: view === "feedback" ? addons.pillFor(feedbackKind)
    : resting && !recordingPill ? addons.ongoing : null

  // ---------- Workspace switches ----------

  // Omarchy's bar's workspaces: 1–5 always, and any other up to 10 that
  // exists, for the hover capsules (see HoverCapsules). The switch
  // indicator (WorkspacePill) has its own fixed 1–10.
  readonly property var workspaceIds: {
    var ids = [1, 2, 3, 4, 5]
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id > 0 && id <= 10 && ids.indexOf(id) === -1) ids.push(id)
    }
    return ids.sort(function(a, b) { return a - b })
  }
  readonly property int focusedWorkspaceId: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1
  onFocusedWorkspaceIdChanged: {
    if (activities.ready && settings.workspaceHud && focusedWorkspaceId > 0 && focusedWorkspaceId <= 10) showFeedback("", 1200, "workspaces")
  }

  // ---------- Device live activities: battery, Bluetooth ----------

  readonly property var activities: deviceActivities
  DeviceActivities {
    id: deviceActivities
    settings: root.settings
    onShow: root.showFeedback("", 3200, "activity")
  }


  // Other plugins' bar widgets; the shell opens them through the three
  // functions below (see services/BarWidgetHost).
  readonly property var barWidgets: barWidgetHost
  BarWidgetHost { id: barWidgetHost; host: root }
  function summonBarWidget(id) {
    if (!barWidgetHost.widget(id)) return false
    view = "rest"
    return barWidgetHost.summon(id)
  }
  function hideBarWidget(id) { return barWidgetHost.hide(id) }
  function isBarWidgetOpen(id) { return barWidgetHost.isOpen(id) }

  readonly property var addons: addonHost
  Addons { id: addonHost; host: root; settings: root.settings }

  readonly property var keyboard: keyboardLayout
  KeyboardLayout { id: keyboardLayout }

  readonly property var clipboard: clipboardWatcher
  ClipboardWatcher {
    id: clipboardWatcher
    home: root.home
    settings: root.settings
    onCopied: root.showFeedback("", 2200, "clipboard")
  }

  property bool surfaceContentReady: false
  property string feedback: ""
  property string feedbackKind: ""
  property var surfaceNames: []
  // Once per screen's copy of a view; it stops counting as one when the last
  // copy goes (an addon switched off, a screen unplugged).
  function registerSurface(name) {
    surfaceNames = surfaceNames.concat([name])
  }
  function unregisterSurface(name) {
    var i = surfaceNames.indexOf(name)
    if (i === -1) return
    var next = surfaceNames.slice()
    next.splice(i, 1)
    surfaceNames = next
    if (view === name && next.indexOf(name) === -1) view = "rest"
  }
  readonly property bool surfaceOpen: surfaceNames.indexOf(view) !== -1
  property bool initialized: false
  readonly property bool barHidden: barOffFlag.count > 0
  FolderListModel {
    id: barOffFlag
    folder: "file://" + root.home + "/.local/state/omarchy/toggles"
    nameFilters: ["bar-off"]
    showDirs: false
    showHidden: true
  }

  // Auto-hide. The screensaver and fullscreen come live from Wayland and
  // Quickshell's own tracking; the window list and its floating state live in
  // Hyprland's client list, which Quickshell refetches on request. So while
  // Hide on Tiling or Hide with Windows is on, a burst of window events asks
  // for it once.
  readonly property bool screensaverActive: ToplevelManager.toplevels.values
    .some(function(t) { return t.appId === "org.omarchy.screensaver" })
  readonly property bool watchesToplevels: settings.autoHideTiling || settings.autoHideMultipleWindows
  onWatchesToplevelsChanged: if (watchesToplevels) tilingRefreshTimer.restart()
  Connections {
    target: Hyprland
    enabled: root.watchesToplevels
    function onRawEvent(event) {
      var n = String((event && event.name) || "")
      if (["changefloatingmode", "openwindow", "closewindow", "movewindowv2"].indexOf(n) >= 0)
        tilingRefreshTimer.restart()
    }
  }
  Timer {
    id: tilingRefreshTimer
    interval: 60
    onTriggered: Hyprland.refreshToplevels()
  }

  function surfaceOpenFor(v) { return surfaceNames.indexOf(v) !== -1 }

  // Going straight from one view to another, the new one starts halfway
  // through the old one's fade, so there's no empty moment (see Surface).
  property string previousView: "rest"
  property bool switchingSurface: false

  onViewChanged: {
    if (view === "rest" && updateAnnouncePending) Qt.callLater(announceUpdate)
    // Closed: pictures pasted into the search go (an asked question took
    // its own already).
    if (view === "rest") searchImages = []
    surfaceContentReady = false
    switchingSurface = surfaceOpenFor(previousView) && surfaceOpenFor(view)
    previousView = view
    if (switchingSurface) surfaceSwitchEndTimer.restart()
    else surfaceSwitchEndTimer.stop()
    if (surfaceOpenFor(view)) surfaceRevealTimer.restart()
    else surfaceRevealTimer.stop()
  }

  SystemClock { id: clock; precision: SystemClock.Minutes }
  PwObjectTracker { objects: [Pipewire.defaultAudioSink] }

  function showFeedback(message, duration, kind) {
    if (surfaceOpen) return
    if (feedbackKind === "notification" && kind !== "notification" && feedbackTimer.running) return
    feedback = String(message || "")
    feedbackKind = String(kind || "system")
    view = "feedback"
    feedbackTimer.interval = duration || 2800
    feedbackTimer.restart()
  }

  // The HUD shows when the volume or mute state differs from the last one seen
  // on the same output. An output's first reading (at startup, or after
  // switching outputs) is it reporting in, so it's only remembered.
  property var hudSink: null
  property real hudVolume: -1
  property bool hudMuted: false
  function volumeFeedback() {
    var sink = Pipewire.defaultAudioSink
    if (!initialized || !sink || !sink.ready || volume < 0) return
    var changed = hudSink === sink && (volume !== hudVolume || muted !== hudMuted)
    hudSink = sink
    hudVolume = volume
    hudMuted = muted
    if (changed && settings.volumeHud) showFeedback("", 1800, "volume")
  }
  readonly property bool sinkReady: !!(Pipewire.defaultAudioSink && Pipewire.defaultAudioSink.ready)
  onVolumeChanged: volumeFeedback()
  onMutedChanged: volumeFeedback()
  onSinkReadyChanged: volumeFeedback()
  Component.onCompleted: {
    initialized = true
    if (watchesToplevels) tilingRefreshTimer.restart()
    syncVolumeKeys()
  }

  // The media service handles the media keys and summons the stock OSD, which
  // is off, so the island watches every player instead: the one that paused,
  // resumed or changed track is the one shown, whichever the service calls
  // active. The pill waits a beat so a skip (title and state changing
  // together) shows once, and a player that is closing (stopping, then
  // vanishing) shows nothing.
  Instantiator {
    model: Mpris.players
    delegate: Connections {
      required property var modelData
      target: modelData
      function onIsPlayingChanged() { root.mediaFeedback(modelData) }
      function onTrackTitleChanged() { root.mediaFeedback(modelData) }
    }
  }
  function mediaFeedback(player) {
    if (!initialized || !settings.playbackOsd) return
    mediaFeedbackTimer.player = player
    mediaFeedbackTimer.restart()
  }
  Timer {
    id: mediaFeedbackTimer
    interval: 250
    property var player: null
    onTriggered: {
      var players = Mpris.players ? Mpris.players.values : []
      if (!player || players.indexOf(player) < 0 || !root.settings.playbackOsd) return
      var title = String(player.trackTitle || "")
      if (title === "") return
      var artist = String(player.trackArtist || "")
      root.showOsd(JSON.stringify({
        icon: player.isPlaying ? "media-play" : "media-pause",
        message: title + (artist ? " - " + artist : ""),
        duration: "1500"
      }))
    }
  }

  // ---------- Omarchy OSD ----------
  //
  // Payloads from the `osd` IPC target (omarchy-osd and Omarchy's scripts)
  // and from the backlight watch, shown in the island's own pill. Volume and
  // mute payloads are skipped while the sink watcher above covers them.
  property string osdIcon: ""
  property string osdMessage: ""
  property bool osdProgress: false
  property real osdValue: 0
  property real osdMaxValue: 100
  function showOsd(payloadJson) {
    var p
    try { p = JSON.parse(String(payloadJson || "{}")) } catch (e) { return }
    var state = OsdModel.stateForShow(p.icon || "", p.message || "",
      p.value === undefined ? "" : String(p.value),
      p.max === undefined ? "100" : String(p.max),
      p.progressText || "",
      p.duration === undefined ? "" : String(p.duration))
    if (settings.volumeHud && /^(volume|mute)/.test(state.iconKey)) return
    if (!settings.brightnessHud && /^(brightness|display)$/.test(state.iconKey)) return
    osdIcon = state.icon
    osdMessage = state.message
    osdProgress = state.hasProgress
    osdValue = state.value
    osdMaxValue = state.maxValue
    showFeedback("", state.duration > 0 ? state.duration : 1200, "osd")
  }

  readonly property var setup: companionSetup
  CompanionSetup {
    id: companionSetup
    home: root.home
    onFailureBanner: function(row) { root.showBanner(row, 10000) }
  }

  readonly property var updater: islandUpdater
  IslandUpdater {
    id: islandUpdater
    pluginDir: root.setup.pluginDir
    onAvailable: root.announceUpdate()
    onFailed: function(row) { root.showBanner(row, 15000) }
  }
  OsdBridge { id: osdBridge; host: root }
  // The banner waits until nothing else is on the island.
  property bool updateAnnouncePending: false
  function announceUpdate() {
    if (surfaceOpen || view === "feedback") { updateAnnouncePending = true; return }
    updateAnnouncePending = false
    showBanner(updater.bannerRow("A new version is ready. Click to update."), 10000)
  }
  function updateIsland() {
    if (updater.status === "updating") return
    showBanner(updater.bannerRow("Updating Island…"), 120000)
    updater.update()
  }

  Timer {
    id: feedbackTimer
    repeat: false
    // The kind is cleared before the view goes back to rest: going to rest can
    // show what was waiting behind this feedback (an agent's notice), and that
    // sets a kind of its own, which clearing afterwards would wipe, leaving an
    // empty island open until something else changes the view.
    onTriggered: {
      root.feedbackKind = ""
      if (root.view === "feedback") root.view = "rest"
    }
  }

  Timer {
    id: surfaceRevealTimer
    interval: root.switchingSurface ? Math.round(root.theme.motionDuration("exit") / 2) : root.theme.contentRevealDelay
    repeat: false
    onTriggered: root.surfaceContentReady = true
  }
  // Once the new view has settled the switch is over, so the view resizing
  // itself afterwards moves as usual.
  Timer {
    id: surfaceSwitchEndTimer
    interval: Math.round(root.theme.motionDuration("exit") / 2) + root.theme.motionDuration("morph")
    repeat: false
    onTriggered: root.switchingSurface = false
  }

  readonly property var notifications: notificationClient
  NotificationClient {
    id: notificationClient
    home: root.home
    historyVisible: root.view === "controls" || root.view === "notifications"
    stacked: root.settings.stackNotifications
    hideClaude: root.addons.isEnabled("agents") && root.addons.option("agents", "live") !== false
    // Keeps the pill in step when the notification is dismissed elsewhere.
    onDismissedElsewhere: if (root.notificationPill) root.dismissFeedback()
    onArrived: function(row) {
      root.playNotificationSound()
      // One with buttons stays long enough to press one; 0 seconds keeps it
      // up until it's dismissed (a day, the longest a timer here runs).
      var seconds = Number(root.settings.bannerSeconds)
      var duration = seconds > 0 ? seconds * 1000 : 86400000
      if (!root.surfaceOpen) root.showFeedback(String(row.summary || row.app || "Notification"),
        Math.max(duration, root.settings.notificationButtons && (row.actions || []).length > 0 ? 8000 : 0), "notification")
    }
  }
  // The sound picked in Settings → Notifications, from the freedesktop theme.
  function playNotificationSound(name) {
    var sound = String(name || root.settings.notificationSound || "none")
    if (sound === "none" || !/^[a-z0-9-]+$/.test(sound)) return
    Quickshell.execDetached(["pw-play", "/usr/share/sounds/freedesktop/stereo/" + sound + ".oga"])
  }
  // The island's own banners (setup, updates) in the notification pill.
  function showBanner(row, duration) {
    notifications.last = row
    showFeedback("", duration, "notification")
  }

  function dismissFeedback() {
    feedbackTimer.stop()
    feedbackKind = ""
    view = "rest"
  }

  property string menuRoute: "root"

  // A tray app whose own menu the tray view opens straight to (see
  // TrayList), set by a right click on it in the hover capsules.
  property var trayMenuFor: null
  readonly property string hoverMode: settings.hoverStyle || "none"

  // Held where it is (a view waiting on something outside the island: Ask's
  // file chooser): no keybinding or command moves it meanwhile.
  property bool viewHeld: false
  // A command run where the user sees it (an install: sudo asks for the
  // password there): the island's terminal, Omarchy's floating one (its
  // logo, then Done or Failed); without it, the user's default terminal,
  // kept open at the end till Enter.
  function runInTerminal(command) {
    Quickshell.execDetached(["sh", "-c",
      'if command -v omarchy-launch-floating-terminal-with-presentation >/dev/null; then '
      + 'exec omarchy-launch-floating-terminal-with-presentation "$1"; fi; '
      + 'exec xdg-terminal-exec -e bash -c "$1; echo; read -rp \\"Press Enter to close\\""', "sh", command])
  }
  function toggleView(name) {
    if (viewHeld) return view
    view = view === name ? "rest" : name
    return view
  }

  IpcHandler {
    target: "guilhermerisu.island"
    function show(name: string): string {
      // A view that isn't there (a disabled addon's) leaves the island alone.
      if (!root.surfaceOpenFor(name) || root.viewHeld) return root.view
      if (name === "menu") root.menuRoute = "root"
      return root.toggleView(name)
    }
    function openMenu(route: string): string {
      if (root.viewHeld) return root.view
      root.menuRoute = String(route || "root")
      root.view = "menu"
      return root.view
    }
    // An addon's pane in Settings (System Stats, Agents, Displays); again, while it's
    // showing, closes Settings (see SettingsView).
    function addonSettings(id: string): string {
      if (root.viewHeld) return root.view
      var addon = root.addons.root(id)
      var pages = addon ? addon.settingsPages || [] : []
      if (!pages.length) return root.view
      // Already open: SettingsView takes the page itself (or closes).
      if (root.view === "settings") root.settingsPage = pages[0].title
      else root.openSettings(pages[0].title)
      return root.view
    }
    // Settings at one of its panes, by name ("Appearance", "Notifications").
    function settings(page: string): string {
      if (root.viewHeld) return root.view
      if (root.view === "settings") root.settingsPage = page
      else root.openSettings(page)
      return root.view
    }
    function toggle(): string { return root.toggleView("controls") }
    // The volume keys: the island's own step, so overdrive and the 100%
    // detent apply (see companion/bindings.sh).
    function volume(action: string): string { return root.stepVolume(action) }
    function themes(): string { return root.toggleView("themes") }
    function wallpapers(): string { return root.toggleView("wallpapers") }
    function apps(): string { return root.toggleView("apps") }
    function power(): string { return root.toggleView("power") }
    // Ask AI's, while that addon is enabled (see addons/ask): its answer
    // shown, sent to the background, or Google's hub (see AskAddon's
    // toggleAnswer).
    function answer(): string {
      var ask = root.addons.root("ask")
      if (ask && !root.viewHeld) ask.toggleAnswer()
      return root.view
    }
    function ask(question: string): string {
      var ask = root.addons.root("ask")
      if (ask && !root.viewHeld) ask.ask(question)
      return root.view
    }
    // From services/update.sh, when the update couldn't go ahead.
    function updateFailed(reason: string): string {
      root.updater.fail(reason)
      return "shown"
    }
    function companionStatus(): string { return root.setup.status }
    function installCompanion(): string {
      root.setup.install()
      return "installing"
    }
    function showHistory(): string {
      if (root.viewHeld) return root.view
      root.view = "controls"
      return root.view
    }
    function close(): string {
      if (root.viewHeld) return root.view
      root.view = "rest"
      return "rest"
    }
  }

  // An open view closes on a click outside the island (see outsideArea),
  // armed a moment after it opens so the click that opened it can't count.
  property bool outsideClickArmed: false
  readonly property bool closesOnOutsideClick: surfaceOpen && outsideClickArmed
  Timer {
    interval: 120
    running: root.surfaceOpen && !root.outsideClickArmed
    onTriggered: root.outsideClickArmed = true
  }
  onSurfaceOpenChanged: if (!surfaceOpen) outsideClickArmed = false
  Variants {
    model: Quickshell.screens
    delegate: Component { Scope {
      id: perScreen
      required property var modelData
      PanelWindow {
        id: window
        // Hidden by a right-click on this screen's island (see EdgeClick),
        // until a right-click on its top edge brings it back.
        property bool manuallyHidden: false
        Connections {
          target: root.settings
          function onHideOnRightClickChanged() {
            if (!root.settings.hideOnRightClick) window.manuallyHidden = false
          }
        }
        screen: perScreen.modelData
        visible: perScreen.modelData.name === root.outputName
        color: "transparent"
        surfaceFormat.opaque: false
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        WlrLayershell.namespace: "omarchy-island"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: island.activeSurface && island.activeSurface.wantsKeyboard
          ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        readonly property var monitor: Hyprland.monitorFor(screen)
        readonly property var activeWorkspace: (monitor && monitor.activeWorkspace) ? monitor.activeWorkspace : Hyprland.focusedWorkspace

        readonly property bool hasFullscreen: {
          var ws = activeWorkspace
          if (!ws) return false
          if (ws.hasFullscreen) return true
          var tl = ws.toplevels.values
          for (var i = 0; i < tl.length; i++)
            if (tl[i].wayland && tl[i].wayland.fullscreen) return true
          return false
        }
        readonly property bool hasScreensaver: root.screensaverActive

        readonly property bool hasTiled: {
          var ws = activeWorkspace
          var tl = ws ? ws.toplevels.values : []
          for (var i = 0; i < tl.length; i++) {
            var ipc = tl[i].lastIpcObject
            if (ipc && ipc.mapped !== false && !ipc.hidden && !ipc.floating) return true
          }
          return false
        }

        // More than one window on this workspace: the island steps aside so
        // the windows keep the top edge, and slides back when the workspace is
        // down to one window (or none).
        readonly property int workspaceWindowCount: {
          var ws = activeWorkspace
          var tl = ws ? ws.toplevels.values : []
          var count = 0
          for (var i = 0; i < tl.length; i++) {
            var ipc = tl[i].lastIpcObject
            if (ipc && ipc.mapped !== false && !ipc.hidden) count++
          }
          return count
        }
        readonly property bool hasMultipleWindows: workspaceWindowCount > 1

        readonly property bool autoHideCondition: (
          (root.settings.autoHideFullscreen && hasFullscreen) ||
          hasScreensaver ||
          (root.settings.autoHideTiling && hasTiled) ||
          (root.settings.autoHideMultipleWindows && hasMultipleWindows)
        )

        property bool edgeRevealed: false
        Timer {
          id: edgeLeaveTimer
          interval: 400
          onTriggered: window.edgeRevealed = false
        }
        // A revealed island stays while the pointer is on the edge strip, the
        // island, or a capsule beside it (they reach past the strip).
        readonly property bool revealHeld: revealHover.hovered || islandPointerHover.hovered
          || (hoverCapsules && hoverCapsules.shown && hoverCapsules.hovered)
        onRevealHeldChanged: {
          if (revealHeld) edgeLeaveTimer.stop()
          else if (window.edgeRevealed) edgeLeaveTimer.restart()
        }

        readonly property bool isEffectivelyHidden: (root.barHidden || autoHideCondition)
          && (root.view === "rest" || hasScreensaver)

        // Hover at the top edge can bring a hidden island back, unless a
        // right-click hid it: then a right-click on the edge does.
        readonly property bool revealArmed: isEffectivelyHidden && !hasScreensaver && !window.manuallyHidden

        readonly property bool manuallyHiddenAtRest: window.manuallyHidden && root.view === "rest"
        readonly property bool edgeClickAllowed: visible && root.settings.hideOnRightClick
          && !hasScreensaver && root.view === "rest"
        readonly property bool clickRevealArmed: edgeClickAllowed && window.manuallyHidden

        readonly property bool islandHidden: manuallyHiddenAtRest || (isEffectivelyHidden
          && !(revealArmed && edgeRevealed))

        // A right-click hides the island, or, on the strip of the top edge
        // it leaves, brings it back (to where auto-hide leaves it).
        component EdgeClick: MouseArea {
          required property bool revealing
          anchors.fill: parent
          z: 10
          acceptedButtons: Qt.RightButton
          onClicked: {
            if (revealing && window.isEffectivelyHidden) {
              window.edgeRevealed = true
              edgeLeaveTimer.restart()
            }
            if (!revealing) {
              island.glanceActive = false
              island.capsulesActive = false
              capsulesEnterTimer.stop()
            }
            window.manuallyHidden = !revealing
          }
        }

        // Only the island takes input, except while a view is open (one that
        // closes on a click outside, see Surface): then the whole screen
        // does, so outsideArea can close it. While the island can
        // auto-hide, revealStrip takes hover input at the edge to slide it back.
        readonly property bool outsideCloses: root.closesOnOutsideClick
          && !(island.activeSurface && !island.activeSurface.closesOnOutsideClick)
        mask: Region {
          item: window.outsideCloses ? outsideArea : window.islandHidden ? null : island
          regions: [
            Region { item: window.clickRevealArmed ? clickRevealStrip : null },
            Region { item: window.revealArmed ? revealStrip : null },
            Region { item: satellitePill && satellitePill.shown ? satellitePill : null },
            Region { item: hoverCapsules && hoverCapsules.shown ? hoverCapsules.leftGroup : null },
            Region { item: hoverCapsules && hoverCapsules.shown ? hoverCapsules.rightGroup : null }
          ]
        }
        MouseArea {
          id: outsideArea
          anchors.fill: parent
          enabled: window.outsideCloses
          acceptedButtons: Qt.AllButtons
          // Clicks on the island's blank space fall through to here too.
          onPressed: function(mouse) {
            if (!island.contains(mapToItem(island, mouse.x, mouse.y))) root.view = "rest"
          }
        }

        Item {
          id: clickRevealStrip
          anchors.top: parent.top
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(100, Math.min(280, island.targetWidth))
          height: 6
          visible: window.clickRevealArmed
          EdgeClick { revealing: true; enabled: window.clickRevealArmed }
        }

        Item {
          id: revealStrip
          // Under the capsules (z -1), which it overlaps once revealed, so
          // it doesn't take their hover.
          z: -2
          anchors.top: parent.top
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(island.width + 80, 260)
          // Once revealed it reaches down past the island, so the gap above
          // the floating pill still counts as hovering and doesn't hide it.
          height: !window.revealArmed ? 0
            : window.edgeRevealed ? root.islandTop + island.height : 4
          visible: height > 0

          HoverHandler {
            id: revealHover
            onHoveredChanged: if (hovered) window.edgeRevealed = true
          }
        }

        // While a view is open the island floats over the windows: a soft,
        // wide shadow for depth plus a tight, darker one where it meets them
        // (the resting pill stays flat, like hardware).
        // The tight one is the squircle itself, blurred: a rounded-rect
        // shadow would peek out where the squircle's corners ease in.
        Item {
          x: island.x
          y: island.y + 2
          width: island.width
          height: island.height
          scale: island.scale
          transformOrigin: island.transformOrigin
          opacity: root.surfaceOpen ? 1 : 0
          visible: opacity > 0.01
          Behavior on opacity { id: opacityMotion; MotionAnimation { theme: root.theme; pace: towards(opacityMotion.targetValue, root.surfaceOpen ? "morph" : "exit"); curve: "fade" } }
          layer.enabled: visible
          layer.effect: MultiEffect { blurEnabled: true; blurMax: 8; blur: 1 }
          Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
              strokeWidth: -1
              fillColor: root.theme.isLiquidGlass ? Qt.rgba(0, 0, 0, 0.10) : Qt.rgba(0, 0, 0, 0.4)
              PathSvg { path: island.outline }
            }
          }
        }
        IslandShadow {
          shape: island
          offset.y: 14
          blur: 48
          spread: -4
          color: root.theme.isLiquidGlass ? Qt.rgba(0, 0, 0, 0.11) : Qt.rgba(0, 0, 0, 0.6)
        }

        // Hovering the resting island splits the bar's items into capsules
        // beside it (see HoverCapsules).
        HoverCapsules {
          id: hoverCapsules
          host: root
          island: island
          shown: (root.hoverMode === "capsules") && island.capsulesShown && !window.islandHidden
          anchors.fill: parent
          // Under the island, so the capsules can start tucked beneath it.
          z: -1
        }

        // An addon's work in the background, as a ring round the island
        // (under it: only the rim shows); only on the island at rest (a live
        // activity, a notification), not on an open view.
        IslandHalo {
          theme: root.theme
          shape: island
          phase: root.addons.halo && !root.surfaceOpen ? root.addons.halo.halo : ""
          tones: root.addons.halo ? root.addons.halo.haloTones : []
        }

        NotchEar { shape: island }
        NotchEar { shape: island; mirrored: true }

        Rectangle {
          id: island
          x: (parent.width - width) / 2
          // On a spring like the shape, so hiding and showing again quickly
          // turns around smoothly.
          MotionSpring { id: ySpring; theme: root.theme; pace: "standard"; target: window.islandHidden ? -island.height - 20 : root.islandTop }
          y: ySpring.value
          readonly property Item activeSurface: views.surfaceFor(root.view)
          readonly property Item activePill: pills.active
          readonly property bool glanceHovered: clockHover.hovered || islandPointerHover.hovered || (satellitePill && satellitePill.isHovered)
          property bool glanceActive: false
          readonly property bool hasGlanceItems: glanceBar ? glanceBar.hasItems : false
          Timer {
            id: glanceLeaveTimer
            interval: 180
            onTriggered: island.glanceActive = false
          }
          onGlanceHoveredChanged: {
            if (glanceHovered) {
              glanceLeaveTimer.stop()
              if (root.hoverMode === "expand" && island.hasGlanceItems && root.restingFree && !root.downloadPill && !island.hasNonMediaActivePill) island.glanceActive = true
            } else {
              glanceLeaveTimer.restart()
            }
          }

          readonly property bool capsulesHovered: clockHover.hovered || islandPointerHover.hovered || (hoverCapsules && hoverCapsules.hovered)
          property bool capsulesActive: false
          Timer {
            id: capsulesLeaveTimer
            interval: 180
            onTriggered: island.capsulesActive = false
          }
          // A moment's pause before showing, like macOS's hover reveals, so
          // passing over the island doesn't flash the capsules.
          Timer {
            id: capsulesEnterTimer
            interval: root.theme.scaled(80)
            onTriggered: if (root.hoverMode === "capsules" && root.resting) island.capsulesActive = true
          }
          onCapsulesHoveredChanged: {
            if (capsulesHovered) {
              capsulesLeaveTimer.stop()
              if (!island.capsulesActive) capsulesEnterTimer.restart()
            } else {
              capsulesEnterTimer.stop()
              capsulesLeaveTimer.restart()
            }
          }

          Connections {
            target: root
            function onViewChanged() {
              if (root.view !== "rest" && !(root.volumePill && island.capsulesActive)) {
                island.glanceActive = false
                island.capsulesActive = false
                glanceLeaveTimer.stop()
                capsulesLeaveTimer.stop()
                capsulesEnterTimer.stop()
              }
            }
          }
          readonly property bool hasNonMediaActivePill: pills.active !== null && pills.active !== mediaPillItem
          readonly property bool isGlanceExpanded: island.glanceActive && (root.hoverMode === "expand") && island.hasGlanceItems && root.restingFree && !root.downloadPill && !island.hasNonMediaActivePill
          readonly property bool capsulesShown: island.capsulesActive && (root.hoverMode === "capsules") && (root.resting || root.volumePill)
          // How much wider than a bare time the chosen clock format is; the
          // resting pill and the pills that keep the clock in the middle grow by it.
          readonly property real clockExtra: Math.max(0, Math.ceil(clockLabel.advanceWidth || clockMetrics.advanceWidth) + 56 - 100)
          readonly property real baseGlanceWidth: root.settings.notch ? 420 : 440
          readonly property real glanceWidth: glanceBar && glanceBar.neededWidth > 0
            ? Math.min(baseGlanceWidth + clockExtra, Math.max(180, glanceBar.neededWidth))
            : baseGlanceWidth + clockExtra
          readonly property real targetWidth: activeSurface ? activeSurface.islandWidth
            : island.isGlanceExpanded ? island.glanceWidth
            : activePill ? activePill.pillWidth + (activePill.keepsClock ? clockExtra : 0)
            : root.view === "feedback" ? 280
            : root.setup.needsSetup ? (root.setup.warning.length > 24 ? 320 : 250)
            : 100 + clockExtra
          readonly property real targetHeight: activeSurface ? activeSurface.islandHeight
            : island.isGlanceExpanded ? (root.mediaPill ? root.pillHeight : root.clockHeight)
            : activePill ? activePill.pillHeight
            : root.view === "rest" ? root.clockHeight : 52
          readonly property real targetRadius: activeSurface && activeSurface.cornerRadius > 0 ? activeSurface.cornerRadius
            : activePill && activePill.pillRadius > 0 ? activePill.pillRadius
            : root.surfaceOpen ? 30 : 38
          // The shape's size and corners for this frame, from the springs
          // all at once (see morphDriver), so the outlines are built once a
          // frame rather than once for each spring that moved.
          property var morph: ({ width: 0, height: 0, radius: 0 })
          readonly property var frame: {
            var h = Math.max(28, morph.height)
            var r = Math.min(h / 2, root.settings.notch && !root.surfaceOpen ? Math.min(morph.radius, 16) : morph.radius)
            return { width: Math.max(40, morph.width), height: h, radius: r, top: root.settings.notch ? 0 : r }
          }
          radius: frame.radius
          topLeftRadius: frame.top
          topRightRadius: frame.top
          readonly property bool lifted: root.view === "rest" && clockHover.hovered && !root.settings.notch && !island.isGlanceExpanded && !island.capsulesShown
          // Lifts a touch under the pointer and squishes while pressed, then
          // springs back past its size on release, like the iPhone's island.
          // The springs run in hundredths, as they settle to a tenth of a unit.
          readonly property bool squished: !root.settings.notch && (islandTap.pressed || squishHold.running)
          Timer { id: squishHold; interval: root.theme.motionDuration("press") }
          MotionSpring { id: liftSpring; theme: root.theme; pace: "quick"; target: island.lifted ? 100 : 0 }
          MotionSpring {
            id: pressSpring
            theme: root.theme
            pace: island.squished ? "press" : "standard"
            bounce: island.squished ? 0 : 0.35
            target: island.squished ? 100 : 0
          }
          scale: root.settings.notch ? 1.0 : (1 + liftSpring.value * 0.00018 - pressSpring.value * 0.0003)
          // With the notch the island hangs from the top edge, so it scales from there.
          transformOrigin: root.settings.notch ? Item.Top : Item.Center
          HoverHandler { id: clockHover; enabled: root.view === "rest" }
          HoverHandler { id: islandPointerHover }
          // The black itself is the squircle below; the Rectangle only keeps
          // the radius and clipping the pills and views rely on.
          color: "transparent"
          clip: true
          readonly property string outline: Squircle.path(frame.width, frame.height,
            ({ topLeft: frame.top, topRight: frame.top, bottomLeft: frame.radius, bottomRight: frame.radius }), 0.6)
          // The same outline inset half a pixel, so a 1px edge stroke lands
          // inside the shape. Only built while the edge shows, so a resting
          // pill's morphs redraw one outline, not two.
          readonly property string edgeOutline: !islandEdge.visible ? ""
            : root.settings.notch ? Squircle.notchPath(frame.width - 1, frame.height - 1, Math.max(0, frame.radius - 0.5), 10, 0.6)
            : Squircle.path(frame.width - 1, frame.height - 1, ({
                topLeft: Math.max(0, frame.top - 0.5), topRight: Math.max(0, frame.top - 0.5),
                bottomLeft: Math.max(0, frame.radius - 0.5), bottomRight: Math.max(0, frame.radius - 0.5) }), 0.6)
          Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
              strokeWidth: -1
              fillColor: root.theme.surfaceBackground
              Behavior on fillColor { MotionColorAnimation { theme: root.theme } }
              PathSvg { path: island.outline }
            }
          }
          LiquidGlassOverlay {
            anchors.fill: parent
            theme: root.theme
            topRadius: island.frame.top
            bottomRadius: island.frame.radius
          }
          // Width, height and corners ride springs, so a change of mind
          // mid-morph keeps its momentum. Growing, the width leads and the
          // height follows a beat later, each swinging a touch past its size
          // as the Dynamic Island does; shrinking, the height goes first. A
          // pill shrinking back (an activity ending) dips a little under its
          // size before it settles, a shrug; closing a view lands flat.
          // Going from one view to a smaller one is a way back, as quick as a close.
          readonly property bool shrinkingToView: root.switchingSurface && (targetHeight < heightSpring.value - 1 || targetWidth < widthSpring.value - 1)
          readonly property string morphPace: root.surfaceOpen && !shrinkingToView ? "morph" : "collapse"
          MotionSpring { id: widthSpring; theme: root.theme; pace: island.morphPace; driven: true }
          MotionSpring { id: heightSpring; theme: root.theme; pace: island.morphPace; driven: true }
          MotionSpring { id: radiusSpring; theme: root.theme; pace: island.morphPace; driven: true; target: island.targetRadius }
          // Steps the three together and hands the shape over once a frame.
          FrameAnimation {
            id: morphDriver
            running: !widthSpring.settled || !heightSpring.settled || !radiusSpring.settled
            onTriggered: {
              if (!widthSpring.settled) widthSpring.step(frameTime)
              if (!heightSpring.settled) heightSpring.step(frameTime)
              if (!radiusSpring.settled) radiusSpring.step(frameTime)
              island.commitMorph()
            }
          }
          function commitMorph() {
            morph = { width: widthSpring.value, height: heightSpring.value, radius: radiusSpring.value }
          }
          Timer { id: widthLag; interval: root.theme.morphLag; onTriggered: widthSpring.target = island.targetWidth }
          Timer { id: heightLag; interval: root.theme.morphLag; onTriggered: heightSpring.target = island.targetHeight }
          // A view settles its height over a few frames as it lays out; a
          // lag already counting keeps counting and lands on the latest
          // size, so the height still trails the width by one beat.
          readonly property bool shrugs: !root.surfaceOpen && heightSpring.value <= 120
          onTargetWidthChanged: {
            widthSpring.bounce = targetWidth > widthSpring.value && !root.switchingSurface ? root.theme.morphBounce : shrugs ? root.theme.shrugBounce : 0
            if (targetWidth < widthSpring.value) { if (!widthLag.running) widthLag.start(); return }
            widthLag.stop()
            widthSpring.target = targetWidth
          }
          onTargetHeightChanged: {
            // (A calm view, open, changing its own height: a lighter swing.)
            var calm = activeSurface && activeSurface.calm && root.surfaceOpen && heightSpring.value > 120
            heightSpring.bounce = targetHeight > heightSpring.value && !root.switchingSurface ? (calm ? root.theme.morphBounce / 4 : root.theme.morphBounce) : shrugs ? root.theme.shrugBounce : 0
            if (targetHeight > heightSpring.value) { if (!heightLag.running) heightLag.start(); return }
            heightLag.stop()
            heightSpring.target = targetHeight
          }
          Component.onCompleted: {
            widthSpring.target = widthSpring.value = targetWidth
            heightSpring.target = heightSpring.value = targetHeight
            radiusSpring.value = radiusSpring.target
            widthSpring.settled = heightSpring.settled = radiusSpring.settled = true
            commitMorph()
          }
          width: frame.width
          height: frame.height

          EdgeClick {
            revealing: false
            enabled: window.edgeClickAllowed && !window.islandHidden
          }

          MouseArea {
            id: islandTap
            anchors.fill: parent
            enabled: root.view === "rest" || root.view === "feedback"
            onPressed: squishHold.restart()
            onClicked: function(mouse) {
              feedbackTimer.stop()
              // Something in the background ringing the island: shown by a
              // click on the clock (in place of the control center), the
              // clock alone or in a live activity's middle; the rest of a
              // live activity keeps its own click. (Setup, still to do,
              // keeps its pill's click first.)
              if (root.view === "rest" && root.setup.needsSetup && !island.activePill) root.setup.pillClicked()
              else if (root.addons.halo && root.view === "rest" && island.onClock(mouse)) root.addons.halo.haloClicked()
              else if (island.activePill) island.activePill.clicked(mouse)
              else root.view = "controls"
            }
          }

          // The live activities (see IslandPill); at most one is shown at a time.
          Item {
            id: pills
            anchors.fill: parent
            readonly property Item active: {
              for (var i = 0; i < children.length; i++) if (children[i].shown) return children[i]
              return null
            }
            NotificationPill { host: root; shape: island; anchors.fill: parent }
            VolumeSlider { host: root; anchors.fill: parent }
            OsdPill { host: root; anchors.fill: parent }
            ClipboardPill { host: root; anchors.fill: parent }
            DevicePill { host: root; anchors.fill: parent }
            WorkspacePill { host: root; anchors.fill: parent }
            AddonPills { host: root; anchors.fill: parent }
            RecordingPill { host: root; anchors.fill: parent }
            MediaPill { id: mediaPillItem; host: root; shape: island; anchors.fill: parent }
            DownloadPill { host: root; anchors.fill: parent }
          }

          GlanceBar {
            id: glanceBar
            host: root
            shown: island.isGlanceExpanded
            clockWidth: Math.max(clockLabel.width, clockLabel.advanceWidth || clockMetrics.advanceWidth)
            anchors.fill: parent
          }

          IslandLabel { id: clockLabel; host: root; pill: island.activePill; anchors.centerIn: parent }
          // Whether a click (in the island) is on the clock: the island
          // showing it (alone, or in a live activity's middle), within a
          // little of it.
          function onClock(mouse) {
            if (!island.activePill) return true
            if (!island.activePill.keepsClock) return false
            if (!clockLabel.visible || clockLabel.opacity < 0.5) return false
            var p = clockLabel.mapFromItem(island, mouse.x, mouse.y)
            return p.x >= -12 && p.x <= clockLabel.width + 12
          }
          TextMetrics { id: clockMetrics; font: clockLabel.font; text: root.clockStacked ? root.clockWidestText : root.clockText }

          Views { id: views; host: root; anchors.fill: parent }
        }
        // A faint light edge around the open island (and banners like
        // notifications), so the fill still reads against a matching
        // wallpaper; fainter on the resting pill while it's lifted.
        Item {
          id: islandEdge
          x: island.x
          y: island.y
          width: island.width
          height: island.height
          scale: island.scale
          transformOrigin: island.transformOrigin
          readonly property bool prominent: root.surfaceOpen || root.view === "feedback"
          readonly property bool raised: island.lifted || island.isGlanceExpanded
          // With Outline on, a brighter edge on the resting pill too, so it
          // doesn't vanish against a black wallpaper. Open and lifted, the
          // edge stays the chrome's hairline, so banners don't read brighter
          // than an expanded island.
          readonly property bool restingEdge: !prominent && !raised && root.settings.restingOutline
          readonly property real baseOpacity: prominent ? 1 : raised ? (root.theme.isLight ? 0.8 : 0.6) : restingEdge ? 0.75 : root.theme.isLight ? 0.65 : 0
          // Liquid Glass renders its own single razor-sharp optical rim; hide the
          // vector stroke completely so the island never shows a double border.
          opacity: root.theme.isLiquidGlass ? 0 : baseOpacity
          visible: opacity > 0.01
          Behavior on opacity { id: opacityMotion2; MotionAnimation { theme: root.theme; pace: towards(opacityMotion2.targetValue, islandEdge.prominent || islandEdge.raised ? "morph" : "exit"); curve: "fade" } }
          Shape {
            anchors.fill: parent
            anchors.margins: 0.5
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
              strokeWidth: 1
              strokeColor: islandEdge.restingEdge ? root.theme.outlineColor : root.theme.hairline
              Behavior on strokeColor { MotionColorAnimation { theme: root.theme } }
              fillColor: "transparent"
              PathSvg { path: island.edgeOutline }
            }
          }
        }

        MediaSatellitePill {
          id: satellitePill
          host: root
          shape: island
          hasMediaInGlance: glanceBar ? (glanceBar.left1Kind === "media" || glanceBar.left2Kind === "media"
            || glanceBar.right1Kind === "media" || glanceBar.right2Kind === "media") : false
        }
      }

      // The strip Hyprland keeps free for the resting island, so tiled windows
      // start under it. Fixed, so views opening and the morph never move the
      // windows; it goes while the island is hidden for good (bar off, or an
      // auto-hide), not with edgeRevealed or an open view. A window of its own
      // because the island's is full-screen with no exclusive zone. An island
      // that follows the focused monitor reserves on all of them, or every
      // change of focus would re-tile two monitors.
      PanelWindow {
        screen: window.screen
        visible: (window.visible || !root.outputPinned) && root.settings.reserveSpace && !root.barHidden && !window.autoHideCondition && !window.manuallyHidden
        color: "transparent"
        anchors { top: true; left: true; right: true }
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: root.islandTop + root.clockHeight
        implicitHeight: exclusiveZone
        // Nothing to click: the island's own window is above it.
        mask: Region {}
        WlrLayershell.namespace: "omarchy-island-reserve"
        WlrLayershell.layer: WlrLayer.Top
      }
    } }
  }

  // A shadow under the island, there while a view is open.
  component IslandShadow: RectangularShadow {
    required property Item shape
    x: shape.x
    y: shape.y
    width: shape.width
    height: shape.height
    radius: shape.radius
    opacity: root.surfaceOpen ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { id: opacityMotion3; MotionAnimation { theme: root.theme; pace: towards(opacityMotion3.targetValue, root.surfaceOpen ? "morph" : "exit"); curve: "fade" } }
  }

  // With the notch, a concave corner either side of the island where it
  // meets the top edge; `mirrored` is the right one.
  component NotchEar: Shape {
    id: ear
    required property Item shape
    property bool mirrored: false
    readonly property real r: 10
    visible: root.settings.notch && shape.y > -r
    x: mirrored ? shape.x + shape.width - 0.5 : shape.x - r
    y: shape.y
    width: r + 0.5
    height: r
    property real edgeOpacity: (root.surfaceOpen || root.view === "feedback") ? 1 : (shape.lifted || shape.isGlanceExpanded) ? 0.8 : root.theme.isLight ? 0.65 : 0
    Behavior on edgeOpacity { id: edgeOpacityMotion; MotionAnimation { theme: root.theme; pace: towards(edgeOpacityMotion.targetValue, root.surfaceOpen || root.view === "feedback" || shape.isGlanceExpanded ? "morph" : "exit"); curve: "fade" } }
    // Drawn as the island is, so the two edges antialias alike where they meet.
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      strokeWidth: -1
      fillColor: root.theme.surfaceBackground
      Behavior on fillColor { MotionColorAnimation { theme: root.theme } }
      PathSvg {
        readonly property real r: ear.r
        path: ear.mirrored
          ? "M 0 0 L 0 " + r + " L 0.5 " + r + " A " + r + " " + r + " 0 0 1 " + (r + 0.5) + " 0 Z"
          : "M " + (r + 0.5) + " 0 L " + (r + 0.5) + " " + r + " L " + r + " " + r + " A " + r + " " + r + " 0 0 0 0 0 Z"
      }
    }
    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      opacity: ear.edgeOpacity
      visible: opacity > 0.01
      ShapePath {
        strokeWidth: 1
        strokeColor: root.theme.hairline
        fillColor: "transparent"
        PathSvg {
          readonly property real r: ear.r
          path: ear.mirrored
            ? "M 0.5 " + r + " A " + r + " " + r + " 0 0 1 " + (r + 0.5) + " 0"
            : "M " + r + " " + r + " A " + r + " " + r + " 0 0 0 0 0"
        }
      }
    }
  }
}
