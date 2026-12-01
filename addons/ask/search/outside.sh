#!/bin/sh
# A file opened in the user's own app for it, as a preview: the app the
# system recommends for its type, straight away if there's one (with
# several, or none, "ask" is printed: the island has the system's chooser
# ask); its window, once it shows (a window that wasn't there before, found
# by the file's name in its title), floated, centred, at a preview's size;
# and this waits for it to close, so the island (stepped aside meanwhile)
# comes back then.
#
#   outside.sh FILE
f="$1"
name=$(basename "$f")
m=$(xdg-mime query filetype "$f" 2>/dev/null)
n=$(gio mime "$m" 2>/dev/null | sed -n '/^Recommended applications/,$p' | grep -c '\.desktop$')

# The windows already open: never taken for the file's (another window can
# hold its name in its title, a browser tab, say).
before=$(hyprctl clients -j 2>/dev/null | python3 -c '
import json, sys
print(" ".join(c["address"] for c in json.load(sys.stdin)))
' 2>/dev/null)

# How long its window may take to show, in tenths of a second, with nothing
# else happening; while the system's chooser is open (the user choosing),
# the wait goes on, and a few seconds more once it closes.
tries=150
if [ "$n" = 1 ]; then
  setsid xdg-open "$f" >/dev/null 2>&1 &
else
  echo ask
fi

# The file's window ("window"), or the chooser's ("chooser"), among the new
# ones, else nothing.
look() {
  hyprctl clients -j 2>/dev/null | python3 -c '
import json, sys
name, before = sys.argv[1], set(sys.argv[2].split())
new = [c for c in json.load(sys.stdin) if c["address"] not in before]
for c in new:
    if name in c.get("title", "") and "portal" not in c.get("class", ""):
        print("window", c["address"])
        sys.exit()
if any("portal" in c.get("class", "") for c in new):
    print("chooser")
' "$name" "$before"
}

a=""
i=0
while [ -z "$a" ] && [ "$i" -lt "$tries" ]; do
  found=$(look)
  case "$found" in
    window*) a=${found#window } ;;
    chooser) i=$((tries - 50)) ;;   # (once it closes: 5 seconds more)
    *) sleep 0.1; i=$((i + 1)) ;;
  esac
  [ "$found" = chooser ] && sleep 0.1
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
still() {
  hyprctl clients -j 2>/dev/null | python3 -c '
import json, sys
name, a = sys.argv[1], sys.argv[2]
sys.exit(0 if any(c["address"] == a and name in c.get("title", "") for c in json.load(sys.stdin)) else 1)
' "$name" "$a"
}
while still; do
  sleep 0.5
done
