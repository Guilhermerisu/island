import QtQuick
import Quickshell.Io

// The picture in the clipboard (Ctrl+V), saved to a file of its own under
// $XDG_RUNTIME_DIR/island-images: `paste()`, then `pasted(path)` once it's
// there (nothing when the clipboard holds no picture). Those over an hour
// old go first: the folder is in memory, and nothing else clears it before
// a reboot.
Process {
  id: clipboard
  signal pasted(string path)
  function paste() { if (!running) running = true }
  command: ["sh", "-c", 'd="${XDG_RUNTIME_DIR:-/tmp}/island-images"; mkdir -p "$d"; find "$d" -type f -mmin +60 -delete; '
    + 't=$(wl-paste --list-types 2>/dev/null | grep -m1 "^image/"); [ -n "$t" ] || exit 1; '
    + 'f="$d/$(date +%s%N).${t#image/}"; wl-paste -n -t "$t" > "$f" && [ -s "$f" ] && echo "$f"']
  stdout: StdioCollector {
    onStreamFinished: {
      var path = String(text || "").trim()
      if (path) clipboard.pasted(path)
    }
  }
}
