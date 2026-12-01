#!/bin/bash
# Island's keybindings file, ~/.config/hypr/island-bindings.lua, loaded by one
# line in hyprland.lua right after the user's own bindings.
#
#   bindings.sh init               write the file if it's missing, taking the
#                                  keys the user already uses for each action
#   bindings.sh list               id, label, keys, command, and addon of every island action
#   bindings.sh bound              every live binding: keys, description, command
#   bindings.sh set <id> <keys> [name]
#                                  bind an action ("" clears it). A plugin's
#                                  id is "plugin:<plugin id>", and its name
#                                  is kept with the keys.
#   bindings.sh addons <ids>       the enabled addons, comma-separated: the
#                                  others' bindings are kept but switched off
#   bindings.sh volume on|off      send the volume keys through the island (for
#                                  volume above 100%), or leave them to Omarchy
#   bindings.sh reset              forget every change and match the keys again
#   bindings.sh remove [--dry-run] delete the file and its loader line
set -euo pipefail

file="$HOME/.config/hypr/island-bindings.lua"
hyprland="$HOME/.config/hypr/hyprland.lua"
loader='require("default.hypr.require_optional").module("hypr.island-bindings")'
prefix="omarchy-shell guilhermerisu.island"

# id|label|island command|Omarchy default keys|stock commands that do the same|addon
# Omarchy 4.5 binds most of these as Lua globals (hl.dsp.global("omarchy:…")),
# older releases as omarchy-menu commands: both forms are listed.
# An action that opens an addon's view is only bound while the addon is
# enabled (see `addons`).
catalog=(
  'menu|Omarchy Menu|show menu|SUPER + SPACE|omarchy-menu toggle;omarchy-menu toggle root;omarchy-menu;hl.dsp.global("omarchy:menu.root")'
  'apps|App Launcher|apps|SUPER + ALT + SPACE|omarchy-menu toggle apps;omarchy-shell omarchy.dock apps'
  'keybinds|Keybindings|show keybinds|SUPER + K|omarchy-menu-keybindings;omarchy-menu toggle learn.keybindings'
  'emoji|Emoji|show emoji|SUPER + CTRL + E|omarchy-shell shell toggle omarchy.emojis;omarchy-menu toggle trigger.emoji;hl.dsp.global("omarchy:panel.omarchy.emojis")'
  'clipboard|Clipboard|show clipboard|SUPER + CTRL + V|omarchy-shell shell toggle omarchy.clipboard;hl.dsp.global("omarchy:panel.omarchy.clipboard")'
  'themes|Themes|themes|SUPER + SHIFT + CTRL + SPACE|omarchy-menu toggle theme;omarchy-menu toggle style.theme;hl.dsp.global("omarchy:menu.theme")'
  'wallpapers|Wallpapers|wallpapers|SUPER + CTRL + SPACE|omarchy-menu toggle background;omarchy-menu toggle style.background;hl.dsp.global("omarchy:menu.background")'
  'power|Power Menu|power|SUPER + ESCAPE|omarchy-menu toggle system;hl.dsp.global("omarchy:menu.system")'
  'controls|Control Center|toggle||'
  'player|Now Playing|show player||'
  'settings|Island Settings|show settings||'
  'plugins|Plugins|show plugins|||plugins'
  'tray|System Tray|show tray|||tray'
  'weather|Weather|show weather|||weather'
  'calendar|Calendar|show calendar|||calendar'
  'timer|Timer|show timer|||timer'
  'stats|System Stats|addonSettings stats|||stats'
  'agents|Agents|addonSettings agents|||agents'
  'answer|Ask Answer|answer|SUPER + SHIFT + A||ask'
  'displays|Displays|addonSettings displays|||displays'
)

field() { local IFS='|'; local parts=($1); printf '%s' "${parts[$2]:-}"; }

# "super + ctrl + e", "SUPER CTRL + E" → "SUPER + CTRL + E"
normalize() {
  local words=() mods=() key="" w
  read -ra words <<<"${1//+/ }"
  for w in "${words[@]}"; do
    w=${w^^}
    case "$w" in
      CONTROL) w=CTRL ;;
      META | WIN | LOGO | MOD4) w=SUPER ;;
    esac
    case "$w" in SUPER | SHIFT | CTRL | ALT) mods+=("$w") ;; *) key=$w ;; esac
  done
  [[ -n $key ]] || return 0
  local out="" m
  for m in SUPER SHIFT CTRL ALT; do
    [[ " ${mods[*]} " == *" $m "* ]] && out+="$m + "
  done
  printf '%s%s' "$out" "$key"
}

# Every live binding as "keys<TAB>description<TAB>command", from Omarchy's own
# keybinding list. A list that can't be read counts as empty, so setup falls
# back to Omarchy's default keys instead of failing.
records() {
  bash -c 'set -- --print; source "$(command -v omarchy-menu-keybindings)" >/dev/null; output_binding_records' 2>/dev/null |
    while IFS=$'\t' read -r label _ arg; do
      [[ $label == *"→"* ]] || continue
      local keys=${label%%→*} description=${label#*→}
      keys=$(normalize "$keys")
      description=$(sed 's/^[[:space:]]*//; s/[[:space:]]*$//' <<<"$description")
      [[ -n $keys ]] && printf '%s\t%s\t%s\n' "$keys" "$description" "$arg"
    done || true
}

# The file's current keys, as "command<TAB>keys", switched off or not.
current() {
  [[ -f $file ]] || return 0
  sed -nE 's/^(-- off: )?island\("([^"]*)", "[^"]*", "([^"]*)"\)$/\3\t\2/p' "$file"
}

# The island syncs the addons and the volume keys on every start, often at
# the same moment: one at a time, or the second write loses the first's change.
lock="${XDG_RUNTIME_DIR:-/tmp}/island-bindings.lock"
exec 9>"$lock"
flock 9

# The enabled addons, as the file last recorded them.
enabled_addons=""
[[ -f $file ]] && enabled_addons=$(sed -n 's/^-- addons: //p' "$file" | head -n 1)
# Whether the volume keys go through the island; off leaves Omarchy's own.
volume_keys=off
[[ -f $file ]] && grep -qxF -- "-- volume: on" "$file" && volume_keys=on

# Set once setup has matched the file against Omarchy's current shortcuts. An
# older file keeps lacking it (the island rewrites the file on every start, so
# only setup may add it), which is how check.sh knows to ask for setup.
format_line="-- format: 2"
matched=false
if [[ -f $file ]] && grep -qxF -- "$format_line" "$file"; then matched=true; fi
addon_enabled() {
  [[ -z $1 || ",$enabled_addons," == *",$1,"* ]]
}

declare -A keys_for
# Plugins' shortcuts, to open or close one through the shell, by plugin id.
declare -A plugin_keys plugin_names
load_current() {
  local command keys spec
  while IFS=$'\t' read -r command keys; do
    for spec in "${catalog[@]}"; do
      if [[ $(field "$spec" 2) == "$command" ]]; then keys_for[$(field "$spec" 0)]=$keys; fi
    done
  done < <(current)
  local id name
  while IFS=$'\t' read -r id keys name; do
    plugin_keys[$id]=$keys
    plugin_names[$id]=$name
  done < <([[ -f $file ]] && sed -nE 's/^plugin\("([^"]*)", "([^"]*)", "([^"]*)"\)$/\3\t\1\t\2/p' "$file" || true)
}

# Leaves the file alone when nothing in it would change.
write_file() {
  local tmp spec id
  mkdir -p "$(dirname "$file")"
  tmp=$(mktemp "$file.XXXXXX")
  {
    echo "-- Island keybindings, written by Island's setup. Change them in Island's"
    echo "-- Settings → Keybinds; removing one gives the key back to Omarchy."
    echo "local function island(keys, description, command)"
    echo "  hl.unbind(keys)"
    echo "  o.bind(keys, description, \"$prefix \" .. command)"
    echo "end"
    if [[ $volume_keys == on ]]; then
      echo "local function volume(keys, description, action)"
      echo "  hl.unbind(keys)"
      echo "  o.bind(keys, description,"
      echo "    \"$prefix volume \" .. action .. \" || omarchy-audio-output-volume \" .. action,"
      echo "    { locked = true, repeating = action ~= \"mute-toggle\" })"
      echo "end"
    fi
    if [[ -n ${plugin_keys[*]+x} ]]; then
      echo "local function plugin(keys, description, id)"
      echo "  hl.unbind(keys)"
      echo "  o.bind(keys, description, \"omarchy-shell shell toggle \" .. id .. \" '{}'\")"
      echo "end"
    fi
    echo
    if $matched; then echo "$format_line"; fi
    echo "-- addons: $enabled_addons"
    echo "-- volume: $volume_keys"
    for spec in "${catalog[@]}"; do
      id=$(field "$spec" 0)
      [[ -n ${keys_for[$id]:-} ]] || continue
      addon_enabled "$(field "$spec" 5)" || printf -- '-- off: '
      printf 'island("%s", "%s", "%s")\n' "${keys_for[$id]}" "$(field "$spec" 1)" "$(field "$spec" 2)"
    done
    for id in "${!plugin_keys[@]}"; do
      printf 'plugin("%s", "%s", "%s")\n' "${plugin_keys[$id]}" "${plugin_names[$id]}" "$id"
    done
    if [[ $volume_keys == on ]]; then
      echo
      echo "-- Volume above 100% is on in Settings: the volume and mute keys go through"
      echo "-- the island, so they reach 150%; a missing island falls back to Omarchy's script."
      echo 'volume("XF86AudioRaiseVolume", "Volume up", "raise")'
      echo 'volume("XF86AudioLowerVolume", "Volume down", "lower")'
      echo 'volume("XF86AudioMute", "Mute", "mute-toggle")'
      echo 'volume("ALT + XF86AudioRaiseVolume", "Volume up precise", "+1")'
      echo 'volume("ALT + XF86AudioLowerVolume", "Volume down precise", "-1")'
    fi
    echo
    echo "-- While Settings records a shortcut, the island switches to this submap so"
    echo "-- the keys reach it instead of running their bindings. Its one bind leaves it."
    echo 'hl.define_submap("island-record", function()'
    echo '  hl.bind("SUPER + SHIFT + CTRL + ALT + ESCAPE", hl.dsp.submap("reset"))'
    echo 'end)'
  } >"$tmp"
  if [[ -f $file ]] && cmp -s "$tmp" "$file"; then rm -f "$tmp"; else mv "$tmp" "$file"; fi
}

add_loader() {
  [[ -f $hyprland ]] || return 0
  grep -qF "$loader" "$hyprland" && return 0
  cp "$hyprland" "$hyprland.bak.$(date +%s)"
  local tmp
  tmp=$(mktemp "$hyprland.XXXXXX")
  awk -v loader="$loader" '
    { print }
    !done && /^[[:space:]]*require\("hypr\.bindings"\)/ { print loader; done = 1 }
    END { if (!done) print loader }' "$hyprland" >"$tmp"
  mv "$tmp" "$hyprland"
}

reload() { hyprctl reload >/dev/null 2>&1 || true; }

# Keys of a stock command that's bound right now, from `records` in $1.
stock_keys() {
  awk -F '\t' -v own="$3" -v stock="$2" '
    BEGIN { n = split(stock, list, ";"); for (i = 1; i <= n; i++) match_[list[i]] = 1; if (own != "") match_[own] = 1 }
    $1 !~ /XF86/ && ($3 in match_) { print $1; exit }' <<<"$1"
}

# An existing file from before `format_line`: its choices stay, and actions it
# has no keys for take over the stock shortcut still bound to them (a file
# written under Omarchy 4.5 by an older matcher missed most of them).
match_old_file() {
  load_current
  local live spec id stock
  live=$(records)
  for spec in "${catalog[@]}"; do
    id=$(field "$spec" 0)
    stock=$(field "$spec" 4)
    if [[ -z ${keys_for[$id]:-} && -n $stock ]]; then keys_for[$id]=$(stock_keys "$live" "$stock" ""); fi
  done
  matched=true
  write_file
  reload
}

cmd_init() {
  if [[ -f $file ]]; then
    if ! $matched; then match_old_file; fi
    add_loader
    return 0
  fi
  matched=true
  local live spec id command keys stock default
  live=$(records)
  for spec in "${catalog[@]}"; do
    id=$(field "$spec" 0)
    command="$prefix $(field "$spec" 2)"
    stock=$(field "$spec" 4)
    keys=$(stock_keys "$live" "$stock" "$command")
    if [[ -z $keys ]]; then
      default=$(field "$spec" 3)
      if [[ -n $default ]] && ! grep -qxF "$default" < <(cut -f1 <<<"$live"); then keys=$default; fi
    fi
    keys_for[$id]=$keys
  done
  write_file
  add_loader
  reload
}

cmd_list() {
  load_current
  local spec id
  for spec in "${catalog[@]}"; do
    id=$(field "$spec" 0)
    printf '%s\t%s\t%s\t%s\t%s\n' "$id" "$(field "$spec" 1)" "${keys_for[$id]:-}" "$prefix $(field "$spec" 2)" "$(field "$spec" 5)"
  done
  for id in "${!plugin_keys[@]}"; do
    printf 'plugin:%s\t%s\t%s\t%s\t@plugin\n' "$id" "${plugin_names[$id]}" "${plugin_keys[$id]}" "omarchy-shell shell toggle $id '{}'"
  done
}

known_id() {
  local spec
  [[ $1 =~ ^plugin:[A-Za-z0-9._-]+$ ]] && return 0
  for spec in "${catalog[@]}"; do [[ $(field "$spec" 0) == "$1" ]] && return 0; done
  echo "bindings.sh: unknown action: $1" >&2
  exit 1
}

cmd_set() {
  local id=$1 keys spec other
  known_id "$id"
  keys=$(normalize "${2:-}")
  if [[ -n $keys && ! $keys =~ ^[A-Z0-9_+\ :]+$ ]]; then
    echo "bindings.sh: invalid keys: $2" >&2
    exit 1
  fi
  load_current
  for spec in "${catalog[@]}"; do
    other=$(field "$spec" 0)
    if [[ -n $keys && $other != "$id" && ${keys_for[$other]:-} == "$keys" ]]; then keys_for[$other]=""; fi
  done
  for other in "${!plugin_keys[@]}"; do
    if [[ -n $keys && plugin:$other != "$id" && ${plugin_keys[$other]} == "$keys" ]]; then unset "plugin_keys[$other]"; fi
  done
  if [[ $id == plugin:* ]]; then
    local name=${3:-${id#plugin:}}
    name=${name//[\"\\]/}
    if [[ -n $keys ]]; then
      plugin_keys[${id#plugin:}]=$keys
      plugin_names[${id#plugin:}]=$name
    else
      unset "plugin_keys[${id#plugin:}]"
    fi
  else
    keys_for[$id]=$keys
  fi
  write_file
  add_loader
  reload
}

# Reloads Hyprland only when a binding changed, so the island can call this on
# every start.
cmd_addons() {
  local wanted before
  wanted=$(tr ',' '\n' <<<"${1:-}" | sed '/^$/d' | sort -u | paste -sd, -)
  [[ -f $file ]] || return 0
  before=$(grep -v '^-- addons: ' "$file")
  enabled_addons=$wanted
  load_current
  write_file
  [[ $(grep -v '^-- addons: ' "$file") == "$before" ]] || reload
}

# Like `addons`: reloads Hyprland only when the volume keys changed hands.
cmd_volume() {
  local before
  [[ $1 == on || $1 == off ]] || { echo "Usage: bindings.sh volume on|off" >&2; exit 1; }
  [[ -f $file ]] || return 0
  before=$(cat "$file")
  volume_keys=$1
  load_current
  write_file
  [[ $(cat "$file") == "$before" ]] || reload
}

cmd_reset() {
  rm -f "$file"
  matched=false
  reload
  cmd_init
}

cmd_remove() {
  local dry=false
  [[ ${1:-} == "--dry-run" ]] && dry=true
  if $dry; then
    [[ -f $file ]] && echo "    would remove $file"
    [[ -f $hyprland ]] && grep -qF "$loader" "$hyprland" && echo "    would remove its loader line from $hyprland"
    return 0
  fi
  rm -f "$file"
  if [[ -f $hyprland ]] && grep -qF "$loader" "$hyprland"; then
    cp "$hyprland" "$hyprland.bak.$(date +%s)"
    local tmp
    tmp=$(mktemp "$hyprland.XXXXXX")
    grep -vxF "$loader" "$hyprland" >"$tmp" || true
    mv "$tmp" "$hyprland"
  fi
  reload
}

case "${1:-}" in
  init) cmd_init ;;
  list) cmd_list ;;
  bound) records ;;
  set) (( $# >= 2 )) || { echo "Usage: bindings.sh set <id> <keys> [name]" >&2; exit 1; }; cmd_set "$2" "${3:-}" "${4:-}" ;;
  addons) cmd_addons "${2:-}" ;;
  volume) cmd_volume "${2:-}" ;;
  reset) cmd_reset ;;
  remove) cmd_remove "${2:-}" ;;
  *) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
