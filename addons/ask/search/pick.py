#!/usr/bin/env python3
"""Files to attach to a question to Google, picked in the system's own file
chooser (through its portal): pictures, and the files AI Mode makes
itself (see overview.py's files: PDFs, documents, sheets, slides, text).

  pick.py [N]   N at most (10 by default); prints their paths as a JSON
                list, empty if none was picked. Files over FILE_MAX are
                left out (they're sent whole: see overview.py's attached).
"""
import json
import os
import sys

import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk  # noqa: E402

KINDS = ["png", "jpg", "jpeg", "webp", "gif", "heic", "heif",
         "pdf", "doc", "docx", "odt", "rtf", "xls", "xlsx", "ods", "csv", "tsv", "ppt", "pptx", "odp", "md", "txt"]
# (overview.py's ATTACH_MAX.)
FILE_MAX = 20 << 20


def main(argv):
    most = int(argv[1]) if len(argv) > 1 and argv[1].isdigit() else 10
    chooser = Gtk.FileChooserNative.new("Island - Attach files", None, Gtk.FileChooserAction.OPEN, "Attach", "Cancel")
    chooser.set_select_multiple(True)
    either = Gtk.FileFilter()
    either.set_name("Pictures and documents")
    for kind in KINDS:
        either.add_pattern("*." + kind)
        either.add_pattern("*." + kind.upper())
    chooser.add_filter(either)
    picked = []
    if chooser.run() == Gtk.ResponseType.ACCEPT:
        picked = [path for path in chooser.get_filenames()
                  if path and os.path.isfile(path) and os.path.getsize(path) <= FILE_MAX][:most]
    print(json.dumps(picked), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
