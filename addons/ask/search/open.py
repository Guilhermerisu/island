"""Open a link from the island in the user's default browser, where it's
easy to find:

  - the browser already has a window: that window (and its workspace) comes
    to the front, and the link opens in it, as a new tab;
  - it doesn't: the first empty workspace, counting up from 1, comes up and
    the browser opens there.

  open.py <url>
"""

import configparser
import json
import os
import shutil
import subprocess
import sys


def run(*cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=5).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def hypr(lua):
    run("hyprctl", "dispatch", lua)


def default_entry():
    for cmd in (["omarchy-cmd-default-browser"], ["xdg-settings", "get", "default-web-browser"]):
        if shutil.which(cmd[0]):
            out = run(*cmd).strip()
            if out:
                return out.splitlines()[0]
    return ""


def browser_class(entry):
    """The window class of the browser a desktop entry starts: its
    StartupWMClass, else the program's name."""
    home = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    dirs = [home] + (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    for d in dirs:
        path = os.path.join(d, "applications", entry)
        if not os.path.isfile(path):
            continue
        parser = configparser.RawConfigParser(strict=False, interpolation=None)
        try:
            parser.read(path, encoding="utf-8")
            info = dict(parser["Desktop Entry"])
        except (configparser.Error, KeyError, UnicodeDecodeError):
            return ""
        wm = info.get("startupwmclass", "")
        if wm:
            return wm
        program = (info.get("exec") or "").split()
        return os.path.basename(program[0]) if program else ""
    return ""


def main(argv):
    url = argv[1] if len(argv) > 1 else ""
    if not url.startswith(("http://", "https://")):
        return 1
    launch = ["omarchy-launch-browser", url] if shutil.which("omarchy-launch-browser") else ["xdg-open", url]

    if shutil.which("hyprctl"):
        try:
            clients = json.loads(run("hyprctl", "clients", "-j") or "[]")
            spaces = json.loads(run("hyprctl", "workspaces", "-j") or "[]")
        except ValueError:
            clients, spaces = [], []
        wanted = browser_class(default_entry()).lower()
        # The browser's most recently used window on a regular workspace.
        windows = sorted((c for c in clients if wanted and c.get("class", "").lower() == wanted
                          and c.get("workspace", {}).get("id", 0) > 0), key=lambda c: c.get("focusHistoryID", 1 << 30))
        if windows:
            hypr('hl.dsp.focus({ window = "address:%s" })' % windows[0]["address"])
        else:
            used = {w["id"] for w in spaces if w.get("id", 0) > 0 and w.get("windows", 0) > 0}
            empty = next(i for i in range(1, 1000) if i not in used)
            hypr('hl.dsp.focus({ workspace = "%d" })' % empty)

    subprocess.Popen(launch, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
