#!/bin/sh
# A file opened in the user's own app for it, as a preview: the app the
# system recommends for its type, straight away if there's one (with
# several, or none, "ask" is printed: the island has the system's chooser
# ask); its window, once it shows (found by the file's name in its title),
# floated, centred, at a preview's size; and this waits for it to close, so
# the island (stepped aside meanwhile) comes back then.
#
#   outside.sh FILE
f="$1"
name=$(basename "$f")
m=$(xdg-mime query filetype "$f" 2>/dev/null)
n=$(gio mime "$m" 2>/dev/null | sed -n '/^Recommended applications/,$p' | grep -c '\.desktop$')
# (How long its window may take to show, in tenths of a second: longer with
# the chooser, the user choosing.)
tries=150
if [ "$n" = 1 ]; then
  setsid xdg-open "$f" >/dev/null 2>&1 &
else
  echo ask
  tries=900
fi

window() {
  hyprctl clients -j 2>/dev/null | python3 -c '
import json, sys
name = sys.argv[1]
for c in json.load(sys.stdin):
    if name in c.get("title", "") and "portal" not in c.get("class", ""):
        print(c["address"])
        break
' "$name"
}

a=""
i=0
while [ -z "$a" ] && [ "$i" -lt "$tries" ]; do
  a=$(window)
  [ -n "$a" ] || sleep 0.1
  i=$((i + 1))
done
[ -n "$a" ] || exit 0

# A preview's size: most of the screen, at most 1280×860.
size=$(hyprctl monitors -j 2>/dev/null | python3 -c '
import json, sys
m = next((m for m in json.load(sys.stdin) if m.get("focused")), None)
w, h = (m["width"] / m["scale"], m["height"] / m["scale"]) if m else (1920, 1080)
print(int(min(1280, w * 0.7)), int(min(860, h * 0.8)))
')
w=${size% *}
h=${size#* }
hyprctl dispatch "hl.dsp.window.float({ action = \"on\", window = \"address:$a\" })" >/dev/null
hyprctl dispatch "hl.dsp.window.resize({ x = $w, y = $h, relative = false, window = \"address:$a\" })" >/dev/null
hyprctl dispatch "hl.dsp.window.center({ window = \"address:$a\" })" >/dev/null

# Till it's closed, or shows the file no more (an office suite, its
# document closed, keeps its window for its start screen).
while [ "$(window)" = "$a" ]; do
  sleep 0.5
done
