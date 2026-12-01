<p align="center">
  <img src="assets/readme/hero.webp" alt="Island, the Dynamic Island for Omarchy: music on the island and the full player, a download, Claude Code at work, screen recording, headphones connecting, a timer, a meeting in 10 minutes, a notification, a finished system update, the weather and calendar addons, Control Center and editing it, and the Settings, Displays, and Agents pages" width="100%">
</p>

<p align="center">
  <a href="https://github.com/Guilhermerisu/island/stargazers"><img src="https://img.shields.io/github/stars/Guilhermerisu/island?style=flat-square&color=3a8a72" alt="GitHub stars"></a>
  <a href="https://github.com/Guilhermerisu/island/commits"><img src="https://img.shields.io/github/last-commit/Guilhermerisu/island?style=flat-square&color=3a8a72" alt="Last commit"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/Guilhermerisu/island?style=flat-square&color=3a8a72" alt="License"></a>
</p>

<a id="install"></a>
<h2 align="center">Install</h2>

```sh
omarchy plugin add https://github.com/Guilhermerisu/island.git
omarchy bar use guilhermerisu.island
```

<br>

<a id="features"></a>
<h2 align="center">Features</h2>

<p align="center">
  <img src="assets/readme/activities.webp" alt="Live activities: the resting island with music, a download and a system update in progress, Claude Code at work, screen recording, Bluetooth headphones, an upcoming event, a call, a timer, volume, workspaces, low battery, notifications from an app and from Claude Code, copied text, Wi-Fi, charging, and a finished download and update" width="100%">
</p>

<br>

<p align="center">
  <img src="assets/readme/control.webp" alt="Control Center with quick controls, sound, and notifications, and the Island settings pane" width="100%">
</p>

<br>

<p align="center">
  <img src="assets/readme/menus.webp" alt="Every menu: app launcher, Omarchy menu, theme and wallpaper switchers, clipboard history, and emoji picker" width="100%">
</p>

<br>

<p align="center">
  <img src="assets/readme/addons.webp" alt="Addons: Claude Code at work on the island, collapsed and expanded, a Teams call, weather with an hourly forecast, a question asked from the launcher and the AI's answer in the island, a timer, a calendar with the day's events, and the Addons, Agents, Displays, and System Stats settings pages" width="100%">
</p>

<br>

<a id="faq"></a>

<h2 align="center">FAQ</h2>

<details>
<summary><b>Can I jump back to the Claude Code or Codex session?</b></summary>
<br>

Yes. While the Agents pill shows Claude Code or Codex waiting on you or a
finished turn, click it to focus the session's window. This works when Island
can match the session to a single Hyprland window (for Codex, through the
process that has the session's transcript open), so it may not work for
sessions inside a terminal multiplexer.
</details>

<details>
<summary><b>Which mascot does the agents pill show?</b></summary>
<br>

Claude Code's is Clawd, with the animations Anthropic made for him: standing
and now and then having a thought, working at his laptop, waving when he
waits on you, dancing when a turn is done. Island paints them from the sprites
inside the Claude desktop app, if it is installed. Codex's is the pet picked
in Codex or the ChatGPT desktop app (`~/.codex/pets/<id>/` for a custom one),
from the sheet that app ships. Nothing is downloaded or bundled, and a small
built-in Clawd stands in when the apps are not there.
</details>

<details>
<summary><b>Does Island tell me when an agent is done?</b></summary>
<br>

Yes. When a Claude Code or Codex turn finishes, or starts waiting on your
answer, the agents pill grows into a notice of it, with the agent's mascot
acting it out, and a check drawing itself in or a "?" that beats. A finished
turn shows for a moment; a question stays until you answer it. It comes up
while the island is hidden too (in fullscreen, or hidden with a right-click),
and skips turns whose window you're already in. Click it to jump to the
agent's window. It comes with the Agents addon's **Live Activity**.
</details>

<details>
<summary><b>How does Ask answer with Google?</b></summary>
<br>

By default, Ask AI answers with Google's AI Mode: the answer is read from
Google's page in a hidden web view (WebKitGTK, `webkit2gtk-4.1` and
`python-gobject`; Settings → Addons → Ask AI installs them when they are
missing) and drawn in the island, as a conversation you can go on with. No
API key and no login are needed; sign in to a Google account from the
answer's menu to make images and keep your conversations. Press
<kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>A</kbd> to start one, or ask from
the launcher. Claude, Codex and Gemini stay under "Ask with".
</details>

<details>
<summary><b>Do my other Omarchy plugins still work?</b></summary>
<br>

Plugins that add their own panel, overlay, or menu keep working. Open the
Plugins view (Settings → Keybinds, or the Plugins addon) to enable one and open
it.

Plugins that add a **bar widget** can't be drawn in the island, but they still
open: Island keeps the third-party widgets of your `shell.json` bar layout alive
off screen, and their panel opens under the island, from the Plugins view or
from `omarchy-shell shell toggle <plugin-id>` bound to a key.
</details>

<details>
<summary><b>Can I turn off a live activity I don't want?</b></summary>
<br>

Yes. Each one has its own switch in Settings → Live Activities: Now Playing,
Play & Pause, Workspace Indicator, Downloads, Screen Recording, System Updates,
Bluetooth Devices, Network, Battery, Volume, Brightness, and Clipboard.
</details>

<details>
<summary><b>How do notifications work?</b></summary>
<br>

Island runs Omarchy's own notification service (Omarchy 4.5 or later), through
a small companion plugin that takes its toasts off the screen and hands what it
shows to the island. Notifications from the same app are stacked, and unfold in
the Control Center (the × of a folded stack clears all of it); the buttons an
app offers (Open, Edit…) are on the banner and in the Control Center. Do Not
Disturb, history and the keybindings are Omarchy's own (`omarchy-shell notifications …`). If Omarchy's service can't be
loaded, the companion says why in `omarchy-shell`'s log and falls back to plain
banners.
</details>

<details>
<summary><b>Can I change the keyboard shortcuts?</b></summary>
<br>

Yes. Open Settings → Keybinds, pick a shortcut, and press the new keys. An
addon's shortcuts are set in its options on the Addons page.
Click **×** beside an assigned shortcut to clear it. If Island took over an
Omarchy shortcut, clearing it restores the original binding.
</details>

<details>
<summary><b>How does Island update?</b></summary>
<br>

Island checks GitHub shortly after the shell starts and then every six hours.
When a new version is out, the island shows **Island Update: A new version is
ready. Click to update.** Click it, and Island updates and restarts the shell.
This needs the plugin to be a git checkout, which `omarchy plugin add` gives
you. If the update can't go ahead (files you edited in the plugin folder, your
own commits, no connection), the island says why and what to do, and clicking
the message tries again.
</details>

<details>
<summary><b>Can I hide the island?</b></summary>
<br>

Yes. Right-click the island to hide it, even when no window is fullscreen. A
right-click on the thin strip at the top edge, where it was, brings it back.
Notifications and other views that open over the island still show for a
moment. Turn it off in Settings → General → Hide → **Right-click to hide**.
</details>

<details>
<summary><b>Can it look like a MacBook notch?</b></summary>
<br>

Yes. Turn on **Notch Style** in Settings → General to attach the island to the
top edge of the screen.
</details>

<details>
<summary><b>How do I uninstall it?</b></summary>
<br>

```sh
bash ~/.config/omarchy/plugins/guilhermerisu.island/companion/uninstall.sh
```

It switches back to the stock bar, removes the notification companion
(Omarchy's own notifications come back), undoes the `shell.json` and Omarchy
menu changes the setup made, deletes `island-bindings.lua`, removes Island, and
restarts the shell.
</details>

<br>

<p align="center"><sub>Released under the <a href="LICENSE">MIT license</a>.</sub></p>
