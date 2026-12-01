"""Google's AI answer for a search (AI Mode), read off the page in a hidden web view.

The answer only exists on the rendered page (Google builds it with
JavaScript), so the search is loaded in WebKitGTK, the web engine
(webkit2gtk-4.1, installed from Ask's settings when it's missing), drawn offscreen: no window ever opens, and no
browser is driven by automation. overview.js reads the answer off the page;
the same search is one click away in the user's own browser, at "url".
Every page goes out by one address (see one_address_proxy).

  overview.py [--account N] [--image FILE…] [--light|--dark] "question"
      prints the result as one line of JSON:
      {state, blocks, sources, links, photos, url}
      As one of the profile's accounts (its index, Google's authuser), in
      the island's look; --image (up to 10)
      asks about pictures along with the words. While Google writes, lines {"state": "partial", …}
      come first: the answer so far, its pictures "pending" where they'll
      be. While Google makes an image, a line {"state": "generating",
      "blocks"}: just a "making" block, where the image will be (with
      "thinking": true while Google says it's thinking longer).
      state: "ok", "none" (no AI answer for this search), "blocked" (Google
      asked for a captcha), "signin" (this needs a Google account, as making
      images does: Google's words in "message"), "missing" (WebKitGTK isn't
      installed), "offline" (no internet connection), "unreadable" (Google
      answered, but its page has changed beyond what this reads), "error"
  overview.py --signin "question"
      Google's account chooser, in a window, for the island's profile (searches stay
      signed out until someone signs in here); prints {"state": "signed-in"}
      once back on the search
  overview.py --accounts
      the Google accounts signed in to the island's profile, as
      {"accounts": [{index, name, email, photo}]} (also kept in
      accounts.json there, for the island to show)
  overview.py --add-account [email]
      Google's account chooser, in a window, for one more account (a click
      brings back one taken off the island); with an email, that one is
      the one to bring back
  overview.py --remove email
      takes one account off the island (Google signs out only all at once;
      signing in to it again brings it back)
  overview.py --signout
      signs every account out of the island's profile
  overview.py --verify [--account N] [--light|--dark] "question"
      Google's check: hidden unless Google asks it (then in a window for
      the user to answer); let through, prints {"state": "verified"}, then
      the answer, as a search does
"""

import base64
import fcntl
import hashlib
import json
import os
import re
import shutil
import signal
import sys
import threading
import time
import urllib.parse
import uuid
import urllib.request
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
TIMEOUT = 30
TIMEOUT_MAKING = 120
TIMEOUT_THINKING = 60
BROWSER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

# Nothing Google answers is kept: asked again, it's searched again. Only an
# answer's pictures are, while it's open (see turn_folder), an answer's at
# most ENTRY_MAX.
RUNTIME = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
ENTRY_MAX = 3 << 20
PICTURE_MAX = 900 << 10
ICON_MAX = 64 << 10
MADE_MAX = 2800 << 10                # an image Google made, at full size
PHOTOS = 10


def emit(result):
    print(json.dumps(result, ensure_ascii=False), flush=True)


def account_of(value):
    """An account as the island names it: its email (Google's authuser
    takes it as is, and it stays the same account however Google numbers
    them), or an index (authuser's number); None otherwise."""
    value = (value or "").strip()
    return value if value.isdigit() or "@" in value else None


def search_url(query, ai=False, account=None):
    params = {"q": query, "udm": "50"} if ai else {"q": query}
    if account:
        params["authuser"] = str(account)
    return "https://www.google.com/search?" + urllib.parse.urlencode(params)


def profile_dir():
    return os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "island", "search-webkit")


def fetch(src, limit):
    """A picture's bytes (a data: URI or https), or None: too small (a 1x1
    placeholder, under 60 bytes), over `limit`, or not there in time."""
    if not src:
        return None
    try:
        if src.startswith("data:image/"):
            data = base64.b64decode(src.split(",", 1)[1])
        elif src.startswith("https://"):
            # Google's favicon service serves any size: 64px, sharp on the island.
            if "/faviconV2?" in src:
                src = re.sub(r"([?&])size=\d+", r"\1size=64", src) if re.search(r"[?&]size=\d+", src) else src + "&size=64"
            req = urllib.request.Request(src, headers={"User-Agent": BROWSER_AGENT})
            with urllib.request.urlopen(req, timeout=4) as r:
                data = r.read(limit + 1)
        else:
            return None
    # Whatever goes wrong with one picture (a download cut short among them:
    # http.client's IncompleteRead), only that one is missing.
    except Exception:  # noqa: BLE001
        return None
    return data if 60 <= len(data) <= limit else None


def site_icon(source):
    """A site's icon at 64px (Google's favicon service), by its domain (see
    site_domain); "" without one."""
    domain = site_domain(source)
    return "https://www.google.com/s2/favicons?domain=%s&sz=64" % urllib.parse.quote(domain) if domain else ""


def site_domain(source):
    """A source's domain, when the extraction has it (its link, or a name
    that is one), else ""."""
    for u in (source.get("link"), source.get("site")):
        host = urllib.parse.urlparse(u if "://" in (u or "") else "https://" + (u or "")).hostname or ""
        if "." in host and " " not in host and "google." not in host:
            return host[4:] if host.startswith("www.") else host
    return ""


PICTURE_KEYS = ("src", "img", "icon", "original", "crest", "scene")

# Waits for the carousel's photos: every tile set out holding one, or none
# new for ~1s once some are in; ~4s at most (see await_photos).
PHOTOS_SCRIPT = """
const tiles = Math.max(document.querySelectorAll("[data-is-server-presized-tile]").length, document.querySelectorAll("[data-im]").length);
const loaded = () => [...document.querySelectorAll("[data-im] img")].filter(i => i.naturalWidth >= 120).length;
let seen = loaded(), quiet = 0;
for (let t = 0; t < 40 && seen < tiles && !(seen > 0 && quiet >= 10); t++) {
  await new Promise(r => setTimeout(r, 100));
  const now = loaded();
  quiet = now === seen ? quiet + 1 : 0;
  seen = now;
}
return seen;
"""

# The answer's map, put together from its tiles (see sharpen_map): a JPEG's
# data: URI, or "" (no map, or its tiles not all in within ~2.5s: a tile
# still loading has no picture yet, so the map must be covered whole).
MAP_SCRIPT = """
const region = document.querySelector('[data-artifact-type="map"]');
if (!region) return "";
region.scrollIntoView({block: "center"});
const tiles = () => [...region.querySelectorAll("img")]
  .filter(i => /^blob:/.test(i.currentSrc || i.src || "") && i.complete && i.naturalWidth > 0 && i.getBoundingClientRect().width > 0);
// Every point of the map, its last row and column too (the edges a step
// can pass over), on some tile.
const steps = (from, to) => { const out = []; for (let v = from + 2; v < to - 2; v += 24) out.push(v); out.push(to - 2); return out; };
const covered = () => {
  const f = region.getBoundingClientRect(), boxes = tiles().map(i => i.getBoundingClientRect());
  for (const x of steps(f.left, f.right))
    for (const y of steps(f.top, f.bottom))
      if (!boxes.some(b => x >= b.left && x <= b.right && y >= b.top && y <= b.bottom)) return false;
  return boxes.length > 0;
};
for (let t = 0; t < 25 && !covered(); t++)
  await new Promise(r => setTimeout(r, 100));
if (!covered()) return "";
const shown = tiles();
// The map's frame, rounded in to whole pixels (a fraction left over draws
// as an empty line at its edge).
const f = region.getBoundingClientRect();
const frame = { x: Math.ceil(f.left), y: Math.ceil(f.top), width: Math.floor(f.right) - Math.ceil(f.left), height: Math.floor(f.bottom) - Math.ceil(f.top) };
const scale = Math.max(...shown.map(i => i.naturalWidth / i.getBoundingClientRect().width));
const canvas = document.createElement("canvas");
canvas.width = Math.round(frame.width * scale);
canvas.height = Math.round(frame.height * scale);
const g = canvas.getContext("2d");
for (const i of shown) {
  const b = i.getBoundingClientRect();
  g.drawImage(i, (b.x - frame.x) * scale, (b.y - frame.y) * scale, b.width * scale, b.height * scale);
}
try { return canvas.toDataURL("image/jpeg", 0.92); } catch (e) { return ""; }
"""


def pending(result):
    """The answer so far, for the island to show while Google writes: its
    pictures not fetched yet, each marked "pending" where it will be (so the
    island keeps its place, at its size), the carousel's as many as it will
    have."""
    def mark_pictures(value):
        if isinstance(value, dict):
            return {k: ("pending" if v else "") if k in PICTURE_KEYS and isinstance(v, str) else mark_pictures(v)
                    for k, v in value.items()}
        if isinstance(value, list):
            return [mark_pictures(v) for v in value]
        return value
    # (Google's mark that it's done goes along: not yet, with the words all
    # written, it's still making something, a quiz say.)
    partial = mark_pictures({k: v for k, v in result.items() if k not in ("images", "imageSlots", "loaded", "length", "generating", "threads")})
    partial["photos"] = ["pending"] * min(max(len(result.get("images") or []), result.get("imageSlots") or 0), PHOTOS)
    partial["links"] = partial.get("links") or []
    partial["state"] = "partial"
    return partial


def drop_unsaved(result):
    """The answer with every picture that isn't a saved file emptied (and the
    carousel's left out)."""
    def walk(value):
        if isinstance(value, dict):
            return {k: (v if v.startswith("/") else "") if k in PICTURE_KEYS and isinstance(v, str) else walk(v)
                    for k, v in value.items()}
        if isinstance(value, list):
            return [walk(v) for v in value]
        return value
    result = walk(result)
    result["photos"] = [p for p in result.get("photos") or [] if isinstance(p, str) and p.startswith("/")]
    result.pop("images", None)
    return result


def save_answer(result, folder):
    """Save the answer's pictures (into result, as file paths) in `folder`,
    its turn's own (see turn_folder)."""
    entry = folder
    os.makedirs(entry, mode=0o700, exist_ok=True)
    used = [0]

    def keep(src, data):
        """Write a picture into the answer's folder, if it fits under
        ENTRY_MAX and in the conversation's room (see make_room); its path,
        or ""."""
        if not data or used[0] + len(data) > ENTRY_MAX or not make_room(len(data), turn_of(entry)):
            return ""
        name = os.path.join(entry, hashlib.sha1(src.encode()).hexdigest()[:16])
        if not os.path.exists(name):
            with open(name, "wb") as f:
                f.write(data)
            used[0] += len(data)
        return name

    # Every picture the answer has, fetched side by side first (a dozen
    # one after another took most of a second).
    wanted = [(src, PICTURE_MAX) for src in result.get("images", [])[:PHOTOS]]
    for block in result.get("blocks", []):
        if block.get("kind") in ("map", "image"):
            wanted.append((block.get("src"), PICTURE_MAX))
        elif block.get("kind") == "video":
            wanted.append((block.get("img"), PICTURE_MAX))
        elif block.get("kind") == "table":
            wanted += [(src, ICON_MAX) for row in block.get("icons") or [] for src in row]
        elif block.get("kind") == "match":
            wanted += [(team.get("crest"), ICON_MAX) for team in block.get("teams") or []]
        elif block.get("kind") == "photos":
            wanted += [(src, PICTURE_MAX) for src in block.get("photos") or []]
        elif block.get("kind") == "site":
            block["icon"] = site_icon({"link": block.get("href"), "site": block.get("url")})
            wanted.append((block["icon"], ICON_MAX))
        elif block.get("kind") == "weather":
            wanted += [(block.get("scene"), PICTURE_MAX), (block.get("icon"), ICON_MAX)]
            wanted += [(row.get("icon"), ICON_MAX) for row in (block.get("hours") or []) + (block.get("days") or [])]
        elif block.get("kind") == "generated":
            wanted += [(block.get("src"), MADE_MAX), (block.get("original"), MADE_MAX)]
        for item in block.get("items", []) if block.get("kind") in ("places", "products") else []:
            wanted.append((item.get("img"), PICTURE_MAX))
            wanted += [(photo.get("src"), PICTURE_MAX) for photo in item.get("photos") or []]
        wanted += [(cite.get("icon"), ICON_MAX) for cite in block.get("cites") or []]
    wanted += [(card.get("icon"), ICON_MAX) for card in result.get("links", [])]
    wanted = list({(src, limit) for src, limit in wanted if src})
    with ThreadPoolExecutor(max_workers=12) as pool:
        fetched = dict(zip(wanted, pool.map(lambda w: fetch(*w), wanted)))

    def got(src, limit=PICTURE_MAX):
        return fetched[(src, limit)] if (src, limit) in fetched else fetch(src, limit)

    def picture(src, limit=PICTURE_MAX):
        return keep(src or "", got(src, limit))

    # The carousel's photos, as the page embeds them.
    result["photos"] = [p for p in (picture(src) for src in result.pop("images", [])[:PHOTOS]) if p]

    # Pictures in the blocks: a map's or a picture's block without its picture
    # is dropped.
    blocks = []
    for block in result.get("blocks", []):
        kind = block.get("kind")
        if kind == "generated":
            # The page's embedded copy, or its linked original when that's
            # bigger (the embedded one is recompressed).
            embedded, original = got(block.get("src"), MADE_MAX), got(block.pop("original", ""), MADE_MAX)
            best = original if original and (not embedded or len(original) > len(embedded)) else embedded
            block["src"] = keep(block.get("src") or "", best) if best else ""
            if not block["src"]:
                continue
        elif kind in ("map", "image"):
            block["src"] = picture(block.get("src"))
            if not block["src"]:
                continue
        elif kind == "places":
            for place in block.get("items", []):
                place["img"] = picture(place.get("img"))
                photos = []
                for photo in place.get("photos") or []:
                    photo["src"] = picture(photo.get("src"))
                    if photo["src"]:
                        photos.append(photo)
                place["photos"] = photos
        elif kind == "products":
            for item in block.get("items", []):
                item["img"] = picture(item.get("img"))
                item.pop("pid", None)
        elif kind == "video":
            block["img"] = picture(block.get("img"))
        elif kind == "photos":
            # A row of pictures in the answer's words: the ones kept, or
            # dropped without any.
            block["photos"] = [p for p in (picture(src) for src in block.get("photos") or []) if p]
            if not block["photos"]:
                continue
        elif kind == "match":
            for team in block.get("teams") or []:
                team["crest"] = picture(team.get("crest"), ICON_MAX)
        elif kind == "site":
            block["icon"] = picture(block.get("icon"), ICON_MAX)
        elif kind == "weather":
            block["scene"] = picture(block.get("scene"))
            block["icon"] = picture(block.get("icon"), ICON_MAX)
            for row in (block.get("hours") or []) + (block.get("days") or []):
                row["icon"] = picture(row.get("icon"), ICON_MAX)
        elif kind == "table" and block.get("icons"):
            block["icons"] = [[picture(src, ICON_MAX) if src else "" for src in row] for row in block["icons"]]
        for cite in block.get("cites") or []:
            cite["icon"] = picture(cite.get("icon"), ICON_MAX)
        blocks.append(block)
    result["blocks"] = blocks

    for card in result.get("links", []):
        card["icon"] = picture(card.get("icon"), ICON_MAX)

    # Source icons: the page embeds some at 24px only, so a source whose
    # domain is known gets its site's icon at 64px from Google's favicon
    # service (side by side); the page's own otherwise.
    sources = result.get("sources", [])

    def sharp_icon(source):
        url = site_icon(source)
        data = fetch(url, ICON_MAX) if url else None
        return (url, data) if data else None

    with ThreadPoolExecutor(max_workers=8) as pool:
        sharp = list(pool.map(sharp_icon, sources))
    for source, found in zip(sources, sharp):
        source["icon"] = keep(*found) if found else picture(source.get("icon"), ICON_MAX)
        source.pop("thumb", None)


# --- Files Google makes --------------------------------------------------------
# A file Google made (a CSV, a PDF, a document) is fetched as soon as the
# page shows it (see fetch_file_early), into a folder of its own, with a
# preview of it (see file_preview): so it's looked at in the island before
# it's saved anywhere, and saving it is a copy. Its link lasts a while
# only. One the island can't show is opened in the user's own app for it.

FILES = os.path.join(RUNTIME, "island-files")
FILE_MAX = 60 << 20                  # past this: no preview, saved from Google's link
FILES_TTL = 60 * 60                  # (the island clears them when the answer closes)
PREVIEW_PAGES = 10
PREVIEW_ROWS = 100
PREVIEW_COLUMNS = 30
PREVIEW_LINES = 400
OFFICE = ("docx", "doc", "odt", "rtf", "xlsx", "xls", "ods", "pptx", "ppt", "odp")


# Each answer of a conversation keeps what it holds (its pictures, the
# files Google made in it) with the files, a folder each (the island clears
# them when the conversation closes). The open conversation's take at most
# CONVERSATION_MAX in all: room is made before anything's written, its
# earliest answers' folders (and files previewed for the island) going
# first, never a later answer's for an earlier one.
CONVERSATION = uuid.uuid4().hex[:12]
CONVERSATION_MAX = 80 << 20
ROOM = threading.Lock()


def folder_size(path):
    total = 0
    for root, _, names in os.walk(path):
        for name in names:
            try:
                total += os.path.getsize(os.path.join(root, name))
            except OSError:
                pass
    return total


def make_room(size, turn):
    """Room for `size` more bytes in the conversation (answer `turn`'s):
    files previewed for the island go first (the oldest first), then the
    answers before `turn` (the earliest first). Whether it fits."""
    with ROOM:
        try:
            names = os.listdir(FILES)
        except OSError:
            return size <= CONVERSATION_MAX
        total = folder_size(FILES)
        if total + size <= CONVERSATION_MAX:
            return True
        previews = sorted((n for n in names if n.startswith("preview-")),
                          key=lambda n: os.path.getmtime(os.path.join(FILES, n)))
        earlier = sorted((int(m.group(1)), n) for n in names
                         for m in [re.match(r"turn-%s-(\d+)$" % CONVERSATION, n)] if m and int(m.group(1)) < turn)
        for name in previews + [n for _, n in earlier]:
            path = os.path.join(FILES, name)
            total -= folder_size(path)
            shutil.rmtree(path, ignore_errors=True)
            if total + size <= CONVERSATION_MAX:
                return True
        return False


def turn_of(folder):
    """The answer a turn's folder is for (see turn_folder)."""
    m = re.search(r"-(\d+)$", folder or "")
    return int(m.group(1)) if m else 0


def turn_folder(turn):
    return os.path.join(FILES, "turn-%s-%d" % (CONVERSATION, turn))


def prune_files():
    """Files from over an hour ago go."""
    try:
        names = os.listdir(FILES)
    except OSError:
        return
    for name in names:
        path = os.path.join(FILES, name)
        try:
            if time.time() - os.path.getmtime(path) > FILES_TTL:
                shutil.rmtree(path, ignore_errors=True)
        except OSError:
            pass


def file_name(header, title, kind):
    """The name the file comes with (its Content-Disposition), or its title
    and type; never a path."""
    name = ""
    m = re.search(r"filename\*=UTF-8''([^;]+)", header or "", re.I)
    if m:
        name = urllib.parse.unquote(m.group(1).strip().strip('"'))
    else:
        m = re.search(r'filename="?([^";]+)"?', header or "", re.I)
        name = m.group(1).strip() if m else ""
    if not name:
        name = (title or "file") + ("." + kind if kind else "")
    name = os.path.basename(name.replace("\\", "/")).strip(". ") or "file"
    return name[:120]


def load_webkit():
    """WebKitGTK, for pages drawn offscreen: (GLib, Gtk, WebKit2). Offscreen
    there's no GL context for WebKit's GPU compositing, so it draws in
    software (it can't start offscreen otherwise). Raises ImportError or
    ValueError when it isn't installed."""
    os.environ.setdefault("WEBKIT_DISABLE_COMPOSITING_MODE", "1")
    os.environ.setdefault("WEBKIT_DISABLE_DMABUF_RENDERER", "1")
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("WebKit2", "4.1")
    from gi.repository import GLib, Gtk, WebKit2
    return GLib, Gtk, WebKit2


def offscreen_view(Gtk, WebKit2, view=None):
    """`view` (a new one in the island's profile when None; one already
    shown elsewhere moves) in an offscreen window a desktop's size: Google
    lays its pages out as on one (its side bar too). (view, window)."""
    window = Gtk.OffscreenWindow()
    window.set_default_size(1200, 900)
    if view is None:
        view = WebKit2.WebView.new_with_context(webkit_context(WebKit2))
    elif view.get_parent():
        view.get_parent().remove(view)
    window.add(view)
    window.show_all()
    return view, window


def run_quiet(argv, timeout):
    """A tool's output, or "" if it fails or takes too long."""
    import subprocess
    try:
        return subprocess.run(argv, capture_output=True, text=True, timeout=timeout).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def pdf_pages(pdf, folder):
    """A PDF's first pages as pictures (poppler's pdftoppm), and how many
    pages it has."""
    if not shutil.which("pdftoppm"):
        return [], 0
    run_quiet(["pdftoppm", "-png", "-r", "150", "-l", str(PREVIEW_PAGES), pdf, os.path.join(folder, "page")], 30)
    pages = sorted(os.path.join(folder, n) for n in os.listdir(folder) if re.match(r"page-\d+\.png$", n))
    m = re.search(r"^Pages:\s+(\d+)", run_quiet(["pdfinfo", pdf], 10), re.M)
    return pages, int(m.group(1)) if m else len(pages)


def table_preview(rows):
    """A table's preview: its first rows, at most PREVIEW_COLUMNS (empty ones at
    the left dropped); a title over it (lone cells in its first rows, as a
    sheet's merged heading) apart."""
    more = len(rows) > PREVIEW_ROWS
    rows = [r[:PREVIEW_COLUMNS] for r in rows[:PREVIEW_ROWS]]
    while rows and all(not (r[:1] or [""])[0].strip() for r in rows):
        rows = [r[1:] for r in rows]
    wide = max((len([x for x in r if x.strip()]) for r in rows), default=0)
    caption = []
    while wide > 1 and len(rows) > 1 and len([x for x in rows[0] if x.strip()]) == 1:
        caption.append(next(x for x in rows.pop(0) if x.strip()).strip())
    if not rows:
        return None
    return {"kind": "table", "rows": rows, "caption": " · ".join(caption), "more": more}


def file_preview(path, kind, folder):
    """What the island shows of the file before it's saved: its first pages
    (a PDF), its first rows (CSV), its first lines (text, Markdown, code),
    or itself (a picture). None for one it doesn't show (an office file)."""
    import csv
    import mimetypes
    mime = mimetypes.guess_type(path)[0] or ""
    if kind == "pdf" or mime == "application/pdf":
        pages, count = pdf_pages(path, folder)
        return {"kind": "pages", "pages": pages, "count": count} if pages else None
    if mime.startswith("image/"):
        return {"kind": "image"}
    # An office file: none (opened in the user's own app for it: the
    # island would show its words without their look).
    if kind in OFFICE:
        return None
    with open(path, "rb") as f:
        head = f.read(256 << 10)
    if b"\0" in head:
        return None
    try:
        text = head.decode("utf-8-sig")
    except UnicodeDecodeError:
        text = head.decode("latin-1")
    if kind in ("csv", "tsv"):
        dialect = "excel-tab" if kind == "tsv" else "excel"
        try:
            dialect = csv.Sniffer().sniff(text[:4096], delimiters=",;\t|")
        except csv.Error:
            pass
        rows = []
        for row in csv.reader(text.splitlines(), dialect):
            if any(c.strip() for c in row):
                rows.append(row)
            if len(rows) > PREVIEW_ROWS:
                break
        if rows:
            return table_preview(rows)
    lines = text.splitlines()
    return {"kind": "markdown" if kind in ("md", "markdown") else "text",
            "text": "\n".join(lines[:PREVIEW_LINES]), "more": len(lines) > PREVIEW_LINES}


def keep_file(block, turn):
    """Fetch a file block's file (into `turn`'s folder: see turn_folder) and
    preview it (into the block: path, name, size, preview). One over
    FILE_MAX, or with no room left in the conversation (see make_room),
    isn't kept: its name and size only, marked tooLarge (the island saves it
    from its link). Left as it was if it can't be fetched (the island then
    offers its link)."""
    href = block.get("href") or ""
    if not href.startswith("https://"):
        return block
    folder = os.path.join(turn, "file-" + hashlib.sha1(href.encode()).hexdigest()[:16])
    kind = (block.get("type") or "").lower()
    try:
        req = urllib.request.Request(href, headers={"User-Agent": BROWSER_AGENT})
        with urllib.request.urlopen(req, timeout=60) as r:
            header = r.headers.get("Content-Disposition", "")
            name = file_name(header, block.get("title"), block.get("type"))
            kind = kind or os.path.splitext(name)[1][1:].lower()
            length = int(r.headers.get("Content-Length") or 0)
            data = r.read(FILE_MAX + 1) if length <= FILE_MAX else b""
    except Exception as e:  # noqa: BLE001
        print("[file] %s" % e, file=sys.stderr, flush=True)
        return block
    if length > FILE_MAX or len(data) > FILE_MAX or (data and not make_room(len(data), turn_of(turn))):
        block.update({"name": name, "size": max(length, len(data)), "type": kind, "tooLarge": True})
        return block
    if not data:
        return block
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder, mode=0o700, exist_ok=True)
    path = os.path.join(folder, name)
    with open(path, "wb") as f:
        f.write(data)
    block.update({"path": path, "name": name, "size": len(data), "type": kind})
    try:
        block["preview"] = file_preview(path, kind, folder)
    except Exception as e:  # noqa: BLE001
        print("[file preview] %s" % e, file=sys.stderr, flush=True)
        block["preview"] = None
    return block


def fetch_file_early(poll, block):
    """Start fetching (and previewing) a file as soon as the page shows it,
    while Google's still writing around it: by the answer's end it's in
    (in the answer's folder, poll's "folder")."""
    href = block.get("href") or ""
    early = poll.setdefault("files", {})
    if not href or href in early:
        return
    os.makedirs(FILES, mode=0o700, exist_ok=True)
    prune_files()
    pool = ThreadPoolExecutor(max_workers=1)
    early[href] = pool.submit(keep_file, dict(block), poll.get("folder") or turn_folder(0))
    pool.shutdown(wait=False)


def keep_files(result, folder, early=None):
    """Every file the answer has (in `folder`, its turn's): the ones fetched
    early (see fetch_file_early) as they came, the rest fetched now, side by
    side."""
    files = [b for b in result.get("blocks") or [] if b.get("kind") == "file"]
    if not files:
        return
    os.makedirs(FILES, mode=0o700, exist_ok=True)
    early = early or {}

    def kept(block):
        job = early.get(block.get("href"))
        try:
            got = job.result(timeout=90) if job else keep_file(dict(block), folder)
        except Exception as e:  # noqa: BLE001
            print("[file] %s" % e, file=sys.stderr, flush=True)
            return
        block.update({k: v for k, v in got.items() if k in ("path", "name", "size", "type", "preview", "tooLarge")})
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(kept, files))


# --- The search ----------------------------------------------------------------

def only_search():
    """One search at a time: a new one stops the one still running (another
    monitor's island, or one left behind), then holds a lock until it ends."""
    pid_file = os.path.join(RUNTIME, "island-search.pid")
    try:
        with open(pid_file) as f:
            old = int(f.read().strip() or 0)
        with open("/proc/%d/cmdline" % old, "rb") as f:
            if old != os.getpid() and b"overview.py" in f.read():
                os.kill(old, signal.SIGTERM)
    except (OSError, ValueError):
        pass
    lock = open(pid_file + ".lock", "w")
    fcntl.flock(lock, fcntl.LOCK_EX)
    with open(pid_file, "w") as f:
        f.write(str(os.getpid()))
    return lock


def one_address_proxy():
    """A proxy in this process, for its web views, that only connects out by
    IPv4 (by IPv6 on a network without it). Google's pass after its check
    holds for the address it was answered from; on a network with both,
    WebKit picks either for each connection, so a search right after could
    go out by the other and be stopped again. HTTPS passes through it
    sealed, as it would any proxy: it only picks the address. Returns its
    port (started once)."""
    if getattr(one_address_proxy, "port", None):
        return one_address_proxy.port
    import select
    import socket
    import threading

    import ipaddress

    def public(ip):
        try:
            return ipaddress.ip_address(ip.split("%")[0]).is_global
        except ValueError:
            return False

    # Only the web's own ports and addresses: anything on this machine can
    # reach the proxy, and it's no way into the machine or its network.
    def connect(host, port):
        if port not in (80, 443):
            return None
        for family in (socket.AF_INET, socket.AF_INET6):
            try:
                info = socket.getaddrinfo(host, port, family, socket.SOCK_STREAM)
            except OSError:
                continue
            for *_, addr in info:
                if not public(addr[0]):
                    continue
                try:
                    return socket.create_connection(addr[:2], timeout=10)
                except OSError:
                    continue
        return None

    def pipe(a, b):
        """Passes bytes both ways until either side closes."""
        socks = [a, b]
        try:
            while True:
                # (Idle that long, it's dead: longer than any answer Google
                # can be quiet through, an image being made.)
                ready, _, _ = select.select(socks, [], [], 600)
                if not ready:
                    return
                for sock in ready:
                    data = sock.recv(65536)
                    if not data:
                        return
                    (b if sock is a else a).sendall(data)
        except OSError:
            return

    def serve(client):
        upstream = None
        try:
            head = b""
            while b"\r\n\r\n" not in head and len(head) < 65536:
                chunk = client.recv(4096)
                if not chunk:
                    return
                head += chunk
            line = head.split(b"\r\n", 1)[0].decode("latin-1")
            method, target = line.split(" ")[:2]
            if method == "CONNECT":
                # HTTPS: a tunnel to host:port, sealed end to end.
                host, _, port = target.rpartition(":")
                upstream = connect(host.strip("[]"), int(port or 443))
                if not upstream:
                    client.sendall(b"HTTP/1.1 502 Bad Gateway\r\n\r\n")
                    return
                client.sendall(b"HTTP/1.1 200 Connection Established\r\n\r\n")
                rest = head.split(b"\r\n\r\n", 1)[1]
                if rest:
                    upstream.sendall(rest)
            else:
                # Plain HTTP: the request passed on as the site would get it.
                where = urllib.parse.urlsplit(target)
                upstream = connect(where.hostname, where.port or 80)
                if not upstream:
                    client.sendall(b"HTTP/1.1 502 Bad Gateway\r\n\r\n")
                    return
                path = (where.path or "/") + ("?" + where.query if where.query else "")
                upstream.sendall(head.replace(target.encode("latin-1"), path.encode("latin-1"), 1))
            upstream.settimeout(None)
            client.settimeout(None)
            pipe(client, upstream)
        except (OSError, ValueError):
            pass
        finally:
            for sock in (client, upstream):
                if sock:
                    try:
                        sock.close()
                    except OSError:
                        pass

    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.bind(("127.0.0.1", 0))
    server.listen(64)

    def accept():
        while True:
            try:
                client, _ = server.accept()
            except OSError:
                return
            threading.Thread(target=serve, args=(client,), daemon=True).start()
    threading.Thread(target=accept, daemon=True).start()
    one_address_proxy.port = server.getsockname()[1]
    return one_address_proxy.port


def system_proxy():
    """Whether the user has a proxy set (the environment's, or the desktop's
    settings): the web views then go through it as WebKit would, not
    one_address_proxy (which connects directly)."""
    if any(os.environ.get(k) for k in ("http_proxy", "https_proxy", "all_proxy", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY")):
        return True
    try:
        from gi.repository import Gio
        schema = Gio.SettingsSchemaSource.get_default().lookup("org.gnome.system.proxy", True)
        return bool(schema) and Gio.Settings.new("org.gnome.system.proxy").get_string("mode") != "none"
    except Exception:  # noqa: BLE001
        return False


def webkit_context(WebKit2):
    """A profile of the island's own that keeps its cookies between searches,
    like any browser coming back to a site (a brand-new visitor every time
    stands out), and keeps the pass Google gives once its check is answered.
    No page cache: nothing grows on disk."""
    profile = profile_dir()
    os.makedirs(profile, mode=0o700, exist_ok=True)
    data = WebKit2.WebsiteDataManager(base_data_directory=profile, base_cache_directory=os.path.join(profile, "cache"))
    data.get_cookie_manager().set_persistent_storage(os.path.join(profile, "cookies.sqlite"), WebKit2.CookiePersistentStorage.SQLITE)
    # Out by one address only (see one_address_proxy), unless the user's
    # own proxy is set: theirs, as any page.
    if not system_proxy():
        data.set_network_proxy_settings(WebKit2.NetworkProxyMode.CUSTOM,
                                        WebKit2.NetworkProxySettings.new("http://127.0.0.1:%d" % one_address_proxy(), None))
    context = WebKit2.WebContext(website_data_manager=data)
    context.set_cache_model(WebKit2.CacheModel.DOCUMENT_VIEWER)
    return context


def to_empty_workspace(GLib):
    """Once this process's window is up, move it to the first empty
    workspace (counting up from 1) and go there with it, as links do."""
    def hypr(*args):
        return run_quiet(["hyprctl", *args], 3)
    tries = [0]

    def look():
        tries[0] += 1
        try:
            clients = json.loads(hypr("clients", "-j") or "[]")
            spaces = json.loads(hypr("workspaces", "-j") or "[]")
        except ValueError:
            return tries[0] < 40
        mine = [c for c in clients if c.get("pid") == os.getpid()]
        if not mine:
            return tries[0] < 40                     # not up yet: look again
        # In use: a workspace with windows besides this one.
        here = mine[0]["workspace"]["id"]
        used = {w["id"] for w in spaces if w.get("id", 0) > 0 and w.get("windows", 0) - (1 if w["id"] == here else 0) > 0}
        empty = next(i for i in range(1, 1000) if i not in used)
        hypr("dispatch", 'hl.dsp.window.move({ workspace = "%d", follow = true, window = "address:%s" })' % (empty, mine[0]["address"]))
        return False
    GLib.timeout_add(100, look)


def verify(query, light=False, account=None):
    """Google's "is this a person?" check. The search opens hidden first:
    let through at once (no check asked), that's it, unseen; on Google's
    check (or nowhere after a while), the same page moves into a window on
    its own workspace, for the user to answer. Let through (a window closed
    on the search counts too), it prints {"state": "verified"}, and that's
    all: the island asks again, on a page of its own, which the pass holds
    for (it holds for the address it was answered from: see
    one_address_proxy)."""
    # Offscreen, as the searches (see main).
    GLib, Gtk, WebKit2 = load_webkit()
    Gtk.Settings.get_default().set_property("gtk-application-prefer-dark-theme", not light)
    view, hidden = offscreen_view(Gtk, WebKit2)
    seen = {"passed": False, "window": None, "retried": False}

    def on_search(view_):
        return urllib.parse.urlparse(view_.get_uri() or "").path == "/search"

    def show():
        """The page, as it is, in a window for the user."""
        if seen["window"] or seen["passed"]:
            return False
        window = Gtk.Window(title="Island — Google verification")
        window.set_default_size(480, 680)
        window.connect("destroy", Gtk.main_quit)
        window.connect("delete-event", on_close)
        hidden.remove(view)
        window.add(view)
        window.show_all()
        to_empty_workspace(GLib)
        seen["window"] = window
        # (The island steps out of its way: see AnswerView's verifier.)
        emit({"state": "checking"})
        return False

    def finish():
        seen["passed"] = True
        # The page is kept (for the answer): out of the window first.
        if seen["window"]:
            seen["window"].remove(view)
            seen["window"].destroy()
        else:
            Gtk.main_quit()

    # On the search, Google can still send the page on to its check a moment
    # later: let through only once it's stayed there a while.
    def stayed():
        if not seen["passed"] and on_search(view):
            finish()
        return False

    # Google's "try again later" with no check to answer: its pass is held
    # for another address (answered before by IPv6, say, now out by IPv4).
    # That pass alone (no account, nothing else) is dropped, and the search
    # tried again: Google then asks its check. Still nothing to answer: the
    # window closes (the island shows its notice again).
    def no_check():
        if seen["retried"]:
            if seen["window"]:
                seen["window"].destroy()
            else:
                Gtk.main_quit()
            return
        seen["retried"] = True
        cookies = view.get_context().get_website_data_manager().get_cookie_manager()

        def got(manager, task):
            try:
                found = manager.get_cookies_finish(task)
            except GLib.Error:
                found = []
            passes = [c for c in found if c.get_name() == "GOOGLE_ABUSE_EXEMPTION"]
            left = [len(passes)]

            def deleted(manager_, task_):
                try:
                    manager_.delete_cookie_finish(task_)
                except GLib.Error:
                    pass
                left[0] -= 1
                if left[0] <= 0:
                    view.load_uri(url)
            for c in passes:
                manager.delete_cookie(c, None, deleted)
            if not passes:
                view.load_uri(url)
        cookies.get_cookies("https://www.google.com/", None, got)

    def on_sorry(view_):
        def checked(view__, task):
            try:
                asks = view__.evaluate_javascript_finish(task).to_boolean()
            except GLib.Error:
                asks = True
            if asks:
                show()
            else:
                no_check()
        view_.evaluate_javascript("!!document.querySelector('form, iframe, .g-recaptcha, #recaptcha')", -1, None, None, None, checked)

    def on_load(view_, event):
        if event != WebKit2.LoadEvent.FINISHED or seen["passed"]:
            return
        path = urllib.parse.urlparse(view_.get_uri() or "").path
        if path == "/search":
            # Back from the check the user answered: through, at once.
            # Hidden (no check asked yet): only once it's stayed a while.
            if seen["window"]:
                finish()
            else:
                GLib.timeout_add(3500, stayed)
        elif path.startswith("/sorry"):
            on_sorry(view_)

    def on_close(window_, event):
        if not seen["passed"] and on_search(view):
            seen["passed"] = True
            window_.remove(view)
        return False

    view.connect("load-changed", on_load)
    url = search_url(query or "google", ai=True, account=account)
    view.load_uri(url)
    GLib.timeout_add_seconds(20, show)
    Gtk.main()
    if not seen["passed"]:
        emit({"state": "closed"})
        return 0
    emit({"state": "verified"})
    return 0


def offscreen_page(url, script, wait=8, arguments=None):
    """Loads a page in the island's profile, offscreen, and returns
    `script`'s string result once it's loaded (or None); with `arguments`
    (strings), `script` is an async function's body, run with them."""
    GLib, Gtk, WebKit2 = load_webkit()
    view, window = offscreen_view(Gtk, WebKit2)
    out = {"value": None}

    def done(view_, task):
        try:
            out["value"] = view_.evaluate_javascript_finish(task).to_string()
        except GLib.Error:
            pass
        Gtk.main_quit()

    def called(view_, task):
        try:
            out["value"] = view_.call_async_javascript_function_finish(task).to_string()
        except GLib.Error:
            pass
        Gtk.main_quit()

    def on_load(view_, event):
        if event != WebKit2.LoadEvent.FINISHED:
            return
        if arguments is None:
            view_.evaluate_javascript(script, -1, None, None, None, done)
        else:
            args = GLib.Variant("a{sv}", {k: GLib.Variant("s", v) for k, v in arguments.items()})
            view_.call_async_javascript_function(script, -1, args, None, None, None, called)

    view.connect("load-changed", on_load)
    view.load_uri(url)
    GLib.timeout_add_seconds(wait, lambda: Gtk.main_quit() or False)
    Gtk.main()
    return out["value"]


def forget_threads(home, first):
    """Conversations deleted on Google (see FORGET_THREAD), one after
    another on one offscreen page: `first`, then each id read from stdin
    till "done" (or its end); {"state": "forgot", "id", "ok"} for each."""
    GLib, Gtk, WebKit2 = load_webkit()
    view, window = offscreen_view(Gtk, WebKit2)
    loaded = {"done": False}

    def on_load(view_, event):
        if event == WebKit2.LoadEvent.FINISHED and not loaded["done"]:
            loaded["done"] = True
            Gtk.main_quit()
    view.connect("load-changed", on_load)
    view.load_uri(home)
    GLib.timeout_add_seconds(30, lambda: loaded["done"] or Gtk.main_quit() or False)
    Gtk.main()
    loaded["done"] = True
    thread = first
    while thread:
        gone = run_js_async(view, FORGET_THREAD, {"id": thread}, GLib, Gtk)
        emit({"state": "forgot", "id": thread, "ok": gone == "deleted"})
        thread = sys.stdin.readline().strip()
        if thread == "done":
            break


def profile_cookies(host):
    """The island profile's cookies for `host`, as a Cookie header (WebKit
    keeps them in a SQLite file, Firefox's layout)."""
    import sqlite3
    path = os.path.join(profile_dir(), "cookies.sqlite")
    try:
        con = sqlite3.connect("file:%s?mode=ro" % path, uri=True)
        rows = con.execute("select name, value, host, expiry from moz_cookies").fetchall()
        con.close()
    except sqlite3.Error:
        return ""
    now = time.time()
    return "; ".join("%s=%s" % (name, value) for name, value, domain, expiry in rows
                     if (domain.lstrip(".") == host or host.endswith("." + domain.lstrip(".")))
                     and (not expiry or expiry > now))


def write_json(path, value):
    """Written whole or not at all: the island watches these files, and a
    half-written one would read as no accounts."""
    tmp = "%s.%d.tmp" % (path, os.getpid())
    with open(tmp, "w") as f:
        json.dump(value, f)
    os.replace(tmp, path)


class accounts_lock:
    """Held while the account files change (a sign-in and a removal can run
    at once: neither undoes the other). Taken again inside, it's the same
    hold."""
    depth = 0
    file = None

    def __enter__(self):
        if accounts_lock.depth == 0:
            os.makedirs(profile_dir(), mode=0o700, exist_ok=True)
            accounts_lock.file = open(os.path.join(profile_dir(), "accounts.lock"), "w")
            fcntl.flock(accounts_lock.file, fcntl.LOCK_EX)
        accounts_lock.depth += 1
        return self

    def __exit__(self, *_):
        accounts_lock.depth -= 1
        if accounts_lock.depth == 0:
            accounts_lock.file.close()
            accounts_lock.file = None


def removed_path():
    return os.path.join(profile_dir(), "removed.json")


def removed_accounts():
    """Emails removed from the island (see remove_account)."""
    try:
        with open(removed_path()) as f:
            return set(json.load(f))
    except (OSError, ValueError):
        return set()


def keep_removed(emails):
    write_json(removed_path(), sorted(emails))


def google_accounts():
    """The accounts signed in to the island's profile, from Google's account
    list (ListAccounts, as browsers ask it, with the profile's cookies):
    their index (authuser), name, email and photo's address."""
    accounts = []
    try:
        req = urllib.request.Request("https://accounts.google.com/ListAccounts?gpsia=1&source=ChromiumBrowser&json=standard",
                                     data=b"", method="POST",
                                     headers={"Cookie": profile_cookies("accounts.google.com"), "User-Agent": BROWSER_AGENT})
        with urllib.request.urlopen(req, timeout=8) as r:
            listed = json.loads(r.read().decode("utf-8", "replace"))[1]
        for index, a in enumerate(listed):
            # [kind, _, name, email, photo, 5: photo is the default one, …,
            # 9: session valid, 10: id, …, 14: signed out]. One Google
            # remembers whose session ended is kept too, as signed out, to
            # sign in again. Without a photo of its own, none (the island
            # shows its initial, as Google does, not the old default figure).
            if len(a) > 4:
                valid = a[9] == 1 if len(a) > 9 else True
                out = len(a) > 14 and a[14] == 1
                default = len(a) > 5 and a[5] == 1
                accounts.append({"index": index, "name": a[2] or "", "email": a[3] or "",
                                 "photo": "" if default else a[4] or "", "signedIn": valid and not out})
    except (OSError, ValueError, IndexError, TypeError):
        accounts = []
    return accounts


def save_accounts(accounts):
    """The island's accounts (Google's, but those removed from the island),
    with their photos saved beside the profile, kept in accounts.json."""
    # The photos at 128px (their address names the size: …/s48-c/photo.jpg),
    # fetched before the files are touched.
    photos = [fetch(re.sub(r"/s\d+(-c)?/", "/s128-c/", a["photo"]), 512 << 10) if a["photo"] else None
              for a in accounts]
    with accounts_lock():
        removed = removed_accounts()
        folder = os.path.join(profile_dir(), "photos")
        shutil.rmtree(folder, ignore_errors=True)
        os.makedirs(folder, mode=0o700, exist_ok=True)
        kept = []
        for a, data in zip(accounts, photos):
            if a["email"] in removed:
                continue
            a["photo"] = ""
            if data:
                a["photo"] = os.path.join(folder, "%d" % a["index"])
                with open(a["photo"], "wb") as f:
                    f.write(data)
            kept.append(a)
        write_json(os.path.join(profile_dir(), "accounts.json"), {"accounts": kept})
    return kept


def list_accounts():
    return save_accounts(google_accounts())


def remove_account(email):
    """Takes one account off the island: Google signs out only all accounts
    at once, so while others stay, this one stays signed in to the island's
    profile, hidden and unused; signing in to it again (Add account) brings
    it back. The last one signed in taken off signs the profile out
    altogether (nothing of it is left signed in)."""
    with accounts_lock():
        keep_removed(removed_accounts() | {email})
        try:
            with open(os.path.join(profile_dir(), "accounts.json")) as f:
                accounts = json.load(f).get("accounts", [])
        except (OSError, ValueError):
            accounts = []
        accounts = [a for a in accounts if a.get("email") != email]
        write_json(os.path.join(profile_dir(), "accounts.json"), {"accounts": accounts})
    if not any(a.get("signedIn") is not False for a in accounts):
        return sign_out()
    return accounts


def sign_out():
    """Signs every account out of the island's profile (all at once, the only
    way Google has)."""
    offscreen_page("https://accounts.google.com/Logout?continue=https://www.google.com/", "''")
    keep_removed(set())
    return list_accounts()


def sign_in(query, email=""):
    """Google's sign-in page in a window of the island's own web view, for
    the user to sign in to their account (once: the profile keeps it). It
    closes once Google is back on the search."""
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("WebKit2", "4.1")
    from gi.repository import GLib, Gtk, WebKit2

    view = WebKit2.WebView.new_with_context(webkit_context(WebKit2))
    window = Gtk.Window(title="Island — Sign in to Google")
    window.set_default_size(480, 720)
    window.add(view)
    window.connect("destroy", Gtk.main_quit)
    seen = {"signing": False, "done": False, "authuser": None}

    def on_load(view_, event):
        where = urllib.parse.urlparse(view_.get_uri() or "")
        host = where.hostname or ""
        # The account picked, as Google names it on the way back (authuser).
        picked = urllib.parse.parse_qs(where.query).get("authuser")
        if seen["signing"] and picked and picked[0].isdigit():
            seen["authuser"] = int(picked[0])
        if host.startswith("accounts.google."):
            seen["signing"] = True
        # Done once Google is back on the search it was sent to (it can pass
        # through www.google.com on the way, setting its cookies).
        elif event == WebKit2.LoadEvent.FINISHED and seen["signing"] and host.startswith("www.google.") and where.path == "/search" and not seen["done"]:
            seen["done"] = True
            window.destroy()

    view.connect("load-changed", on_load)
    # Every sign-in starts at Google's account chooser: the accounts already
    # in the profile (those taken off the island too) a click away, "Use
    # another account" for a new one (with none, Google goes straight to
    # its sign-in).
    params = {"continue": search_url(query or "google", ai=True)}
    before = {a["email"] for a in google_accounts()}
    view.load_uri("https://accounts.google.com/AccountChooser?" + urllib.parse.urlencode(params))
    window.show_all()
    to_empty_workspace(GLib)
    Gtk.main()
    listed = google_accounts()
    if seen["done"]:
        # Signed in to one removed from the island: it's back. Which one, as
        # Google named it on the way back; or a new one; or else (Google
        # adds none for an account already in the profile) those removed.
        new = {a["email"] for a in listed} - before
        named = [a["email"] for a in listed if a["index"] == seen["authuser"]]
        with accounts_lock():
            removed = removed_accounts()
            if email:
                removed.discard(email)
            elif named:
                removed -= set(named)
            elif new:
                removed -= new
            else:
                removed = set()
            keep_removed(removed)
    accounts = save_accounts(listed)
    emit({"state": "signed-in" if seen["done"] else "closed", "accounts": accounts})
    return 0


ATTACH_MAX = 20 << 20                # a file put to Google (sent whole: see attached)


def attachable(path):
    """Whether a file can go with a question: there, and not over ATTACH_MAX."""
    try:
        return os.path.isfile(path) and os.path.getsize(path) <= ATTACH_MAX
    except OSError:
        return False


def attached(path):
    """A file put to Google (a picture, a PDF, a document) as {uri, name}:
    a data: URI (a picture's type from its first bytes, another file's from
    its name) and its name."""
    import mimetypes
    with open(path, "rb") as f:
        data = f.read()
    kind = ("image/png" if data[:8] == b"\x89PNG\r\n\x1a\n" else "image/gif" if data[:3] == b"GIF"
            else "image/webp" if data[8:12] == b"WEBP" else "image/jpeg" if data[:3] == b"\xff\xd8\xff"
            else "application/pdf" if data[:5] == b"%PDF-"
            else mimetypes.guess_type(path)[0] or "application/octet-stream")
    return {"uri": "data:%s;base64,%s" % (kind, base64.b64encode(data).decode()), "name": os.path.basename(path)}


# The pause the page scripts wait with (put before each that waits).
SLEEP = "const sleep = ms => new Promise(r => setTimeout(r, ms));\n"


# Pictures (and other files) and words put to AI Mode as a person would:
# pasted into its question box (pictures scaled to 1600px at most), once
# they're in the words typed, and sent. Returns "sent", or why not.
ASK_WITH_PICTURES = SLEEP + """
let box = null;
for (let t = 0; t < 50 && !box; t++) {
  box = [...document.querySelectorAll("textarea")].find(e => e.getBoundingClientRect().width > 0);
  if (!box) await sleep(100);
}
if (!box) return "no question box";
const files = [];
for (const [i, {uri: src, name}] of JSON.parse(pictures).entries()) {
  // A file as it is (its own name); a picture scaled down.
  if (!src.startsWith("data:image/")) {
    const blob = await (await fetch(src)).blob();
    files.push(new File([blob], name, {type: blob.type}));
    continue;
  }
  const img = new Image();
  img.src = src;
  try { await img.decode(); } catch (e) { continue; }
  const scale = Math.min(1, 1600 / Math.max(img.naturalWidth, img.naturalHeight));
  const canvas = document.createElement("canvas");
  canvas.width = Math.max(1, Math.round(img.naturalWidth * scale));
  canvas.height = Math.max(1, Math.round(img.naturalHeight * scale));
  canvas.getContext("2d").drawImage(img, 0, 0, canvas.width, canvas.height);
  const blob = await new Promise(r => canvas.toBlob(r, "image/jpeg", 0.9));
  files.push(new File([blob], "image" + (i + 1) + ".jpg", {type: "image/jpeg"}));
}
const thumbs = () => [...document.querySelectorAll("img")].filter(e => /^(blob|data):/.test(e.src)
  && e.getBoundingClientRect().width > 20 && e.getBoundingClientRect().width < 200).length;
const before = thumbs();
box.focus();
const transfer = new DataTransfer();
files.forEach(f => transfer.items.add(f));
box.dispatchEvent(new ClipboardEvent("paste", {clipboardData: transfer, bubbles: true, cancelable: true}));
// (Pictures show as thumbnails once in; a PDF as a chip, not counted.)
const shown = files.filter(f => f.type.startsWith("image/")).length;
for (let t = 0; t < 200 && thumbs() - before < shown; t++) await sleep(100);
// (Their upload goes on past the thumbnails; the words go once it's done.)
await sleep(3500);
if (text) {
  Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value").set.call(box, text);
  box.dispatchEvent(new Event("input", {bubbles: true}));
}
await sleep(300);
box.dispatchEvent(new KeyboardEvent("keydown", {key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true, cancelable: true}));
return "sent";
"""


PRESS_ENTER = """(() => {
  const box = [...document.querySelectorAll("textarea")].find(e => e.getBoundingClientRect().width > 0);
  if (box) box.dispatchEvent(new KeyboardEvent("keydown", {key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true, cancelable: true}));
  return !!box;
})()"""


def read_answer(query, light, account, url, view=None, images=(), thread=None):
    """Reads the AI Mode answer to `query` off Google, printing it as it's
    written (see pending) and then whole, its pictures saved (see
    save_answer). In a new hidden page, or in `view` (see verify: the page
    just let through, the search loaded in it again). Or `thread`, one of
    the account's conversations, whole (see read_thread). Then the page
    stays open while the island shows it, for the conversation to go on
    (see converse)."""
    GLib, Gtk, WebKit2 = load_webkit()

    with open(os.path.join(HERE, "overview.js"), encoding="utf-8") as f:
        reader = ("location.pathname.startsWith('/sorry') ? JSON.stringify({state: 'blocked'}) : "
                  + f.read().strip().rstrip(";"))

    # The latest answer, or (a conversation read whole) the one at `turn`.
    def script_for(turn=None):
        return "var islandTurn = %s;\n%s" % ("null" if turn is None else int(turn), reader)
    script = script_for()

    # Pages in the island's look (Google's code colours are made for it).
    Gtk.Settings.get_default().set_property("gtk-application-prefer-dark-theme", not light)
    # A desktop's window (Google lays the answer out as on one); a page
    # already open (see verify) moves into it.
    view, window = offscreen_view(Gtk, WebKit2, view)

    fresh_poll = {"shape": None, "still": 0, "waited": 0, "started": False, "last": None, "final": None, "making": False, "thinking": False, "told": "", "files": {}, "shown": None}
    poll = dict(fresh_poll, t0=time.time(), folder=turn_folder(0))

    # Settles the search once: the first outcome wins and the loop ends;
    # saving and printing come after it, never inside a poll's callback.
    def finish(result):
        if poll["final"] is None:
            poll["final"] = result or {"state": "none"}
            if poll["final"].get("imageSlots"):
                await_photos()
            else:
                last_touches()
        return False

    # A wait's end or its fallback, whichever comes first, closes the round
    # once: the other, late, would cut short what follows on a page kept
    # open (a quiz, choices): the wait for the island's pick, or the next
    # round.
    def round_ender():
        began = poll["t0"]
        ended = [False]

        def end():
            if not ended[0] and poll["t0"] == began and Gtk.main_level():
                ended[0] = True
                Gtk.main_quit()
            return False
        # (Ended another way: its fallback, late, would quit the wait that
        # follows, for the island's next command.)
        end.ended = ended
        return end

    def last_touches():
        if any(b.get("kind") == "map" for b in poll["final"].get("blocks") or []):
            sharpen_map()
        else:
            Gtk.main_quit()

    # The carousel's photos: Google sets out their tiles with the words and
    # fills them a moment later (after the words can be all there). Given
    # until they're in (see PHOTOS_SCRIPT), then the answer's read again,
    # with them.
    def await_photos():
        end = round_ender()
        began = poll["t0"]

        def reread(view_, task):
            if poll["t0"] != began:
                return
            try:
                again = json.loads(view_.evaluate_javascript_finish(task).to_string())
                if again.get("state") == "ok":
                    poll["final"] = again
            except (GLib.Error, ValueError):
                pass
            end.ended[0] = True
            last_touches()

        def waited(view_, task):
            try:
                view_.call_async_javascript_function_finish(task)
            except GLib.Error:
                pass
            view_.evaluate_javascript(script, -1, None, None, None, reread)
        view.call_async_javascript_function(PHOTOS_SCRIPT, -1, None, None, None, None, waited)
        # Never held up by it: the answer goes as it was read.
        GLib.timeout_add(6000, end)

    # The map, sharp: the page draws it from tiles at twice the density it
    # shows them (pins and labels in them), at blob: addresses only it can
    # read. Brought into view (tiles load as they're seen), given a moment
    # to cover it, then put together here, at their density.
    def sharpen_map():
        end = round_ender()
        final = poll["final"]

        def done(view_, task):
            try:
                drawn = view_.call_async_javascript_function_finish(task).to_string()
            except GLib.Error:
                drawn = ""
            if drawn.startswith("data:image/"):
                for block in final.get("blocks") or []:
                    if block.get("kind") == "map":
                        block["src"] = drawn
                        break
            end()
        view.call_async_javascript_function(MAP_SCRIPT, -1, None, None, None, None, done)
        # Never held up by it: the answer goes with the page's map.
        GLib.timeout_add(4000, end)

    def read(view_, task):
        if poll["final"] is not None:
            return
        try:
            result = json.loads(view_.evaluate_javascript_finish(task).to_string())
        except (GLib.Error, ValueError):
            return
        # (After "another quiz": only the conversation's new answer. A page
        # with none yet, Google's check, say, is read as ever.)
        if poll.get("after_turns") and (result.get("turns") or 0) <= poll["after_turns"] and result.get("state") != "blocked":
            return
        poll["last"] = result
        # A file Google made: fetched as soon as it shows.
        for block in result.get("blocks") or []:
            if block.get("kind") == "file":
                fetch_file_early(poll, block)
        # An image being made: the island shows that while it waits.
        if result.get("generating") and not poll["making"]:
            poll["making"] = True
            # With the answer so far (its text, where the image will be), so
            # the island shows it now; pictures and icons come with the end.
            # Only the image's place for now: its text ("Here's the image")
            # comes with the image.
            emit({"state": "generating", "blocks": [{"kind": "making", "text": "", "cites": []}], "url": url})
        if result.get("generating"):
            poll["still"] = 0
            return
        if result.get("state") in ("blocked", "signin", "unreadable", "failed"):
            finish(result)
        elif result.get("state") == "ok":
            if poll["shape"] is None:
                poll["begun"] = time.time()
            # (Its photos too: Google adds the carousel's one by one, after
            # the words can be all there.)
            shape = (result.get("length"), len(result.get("sources") or []),
                     len(result.get("images") or []), result.get("imageSlots") or 0,
                     sum(len(b.get("questions") or []) for b in result.get("blocks") or [] if b.get("kind") == "quiz"))
            poll["still"] = poll["still"] + 1 if shape == poll["shape"] else 0
            poll["shape"] = shape
            # Done once Google adds what it adds under a finished answer (its
            # feedback buttons, or its source cards) and nothing changed for
            # ~0.75s; failing both, ~6s with nothing new (it can pause a few
            # seconds mid-answer). (The page's data-complete flag is set on
            # the first chunk already: no use.)
            # A quiz Google's still making (a question at a time, for half a
            # minute or so) holds the answer open; its questions go out as
            # they're done.
            quizzes = [b for b in result.get("blocks") or [] if b.get("kind") == "quiz"]
            # (Not past ~60s with no question: Google gave up making it.)
            # After "another quiz", one is on its way even before its box is
            # set out: Google can mark its line ("Here's a new quiz") done
            # first.
            quizzing = (any(b.get("loading") for b in quizzes) or (poll.get("want_quiz") and not quizzes)) \
                and time.time() - poll["begun"] < 60
            if quizzing:
                poll["still"] = 0
            # With a quiz, ~10s with no new question (Google takes a second
            # or two over each, 25 at most, the last ones slower); meanwhile
            # past the usual time limit (see time_up).
            settle = 66 if quizzes else 5
            poll["quizzing"] = quizzing or bool(quizzes)
            # Without Google's mark that it's done, ~20s with nothing new
            # (it can think a while before setting out a quiz); with it, ~6s
            # at most.
            fallback = max(40, settle) if result.get("done") else max(133, settle)
            if not quizzing and (((result.get("done") or shape[1] > 0) and poll["still"] >= settle) or poll["still"] >= fallback):
                finish(result)
            # The answer so far, each time it grows: its carousel, map and
            # cards found by their place on the page (their pictures may
            # still load), each held in place by the island, its words
            # written out ahead, its pictures with the end. Google puts its
            # carousel in around the answer's first words, a little before
            # or after (whole, pictures loaded): it starts once that's in,
            # or the words are well under way without one (~250 letters),
            # or ~1.2s on, so the carousel never drops in over them.
            elif (poll["shown"] or result.get("imageSlots") or (result.get("length") or 0) >= 250
                  or time.time() - poll["begun"] >= 1.2):
                partial = pending(result)
                partial["url"] = url
                text = json.dumps(partial, ensure_ascii=False, sort_keys=True)
                if text != poll["shown"]:
                    poll["shown"] = text
                    emit(partial)
        elif result.get("loaded"):
            # ~12s after load with no answer begun: none (AI Mode can take 5s
            # or more to start one). Unless its box for the answer is set out
            # (empty): Google is at it, making something before it writes a
            # word (a file can take 20s or more); then as long as an image.
            poll["waited"] += 1
            poll["thinking"] = (result.get("turns") or 0) > poll.get("after_turns", 0)
            # Google's note that it's taking longer ("Thinking a bit more"),
            # while its box is still empty: the island says so (in its own
            # words) rather than showing its dots.
            note = result.get("thinking") or ""
            if poll["thinking"] and note and note != poll.get("told"):
                poll["told"] = note
                emit({"state": "generating", "thinking": True,
                      "blocks": [{"kind": "making", "text": "", "cites": []}], "url": url})
            # (No box yet: AI Mode always sets one out, sometimes late;
            # waited on as long as any search (see time_up), never taken
            # for a search without an answer.)
            if poll["thinking"] and poll["waited"] > TIMEOUT_MAKING / 0.15:
                finish(result)

    def tick():
        if poll["final"] is not None or not Gtk.main_level():
            return False
        view.evaluate_javascript(script, -1, None, None, None, read)
        return True

    def on_load(view_, event):
        # Sent on to Google's check (a reply's page can be, as a search's):
        # said at once, rather than read as an answer that never comes.
        if event == WebKit2.LoadEvent.COMMITTED and urllib.parse.urlparse(view_.get_uri() or "").path.startswith("/sorry"):
            finish({"state": "blocked"})
            return
        # With pictures: put to AI Mode once its page is up (Google's code
        # done setting out its question box), a moment after.
        if event == WebKit2.LoadEvent.FINISHED and poll.get("ask_later"):
            GLib.timeout_add(1500, poll.pop("ask_later"))
        if event == WebKit2.LoadEvent.COMMITTED and not poll["started"] and not poll.get("sending"):
            poll["started"] = True
            GLib.timeout_add(150, tick)

    def on_fail(view_, event, failing_uri, error):
        # A load cut short by the next one (Google sending the page on, to its
        # check, say) isn't a failure: the next one is read instead.
        if error.matches(WebKit2.NetworkError.quark(), WebKit2.NetworkError.CANCELLED):
            return False
        # Google out of reach (no name lookup, no connection): offline.
        if error.domain in ("g-resolver-error-quark", "g-io-error-quark") \
                or error.matches(WebKit2.NetworkError.quark(), WebKit2.NetworkError.TRANSPORT):
            finish({"state": "offline"})
        else:
            finish({"state": "error", "error": error.message})
        return True

    view.connect("load-changed", on_load)
    view.connect("load-failed", on_fail)
    if images:
        # AI Mode's own page, the pictures and words put to it there; read
        # from where it goes once they're sent.
        poll["sending"] = True

        def sent(view_, task):
            try:
                how = view_.call_async_javascript_function_finish(task).to_string()
            except GLib.Error as e:
                how = str(e)
            if how != "sent":
                finish({"state": "error", "error": "Couldn't put the pictures to Google"})
                return
            poll["sending"] = False
            # The answer comes on the same page (AI Mode only changes its
            # address): read it from now.
            if not poll["started"]:
                poll["started"] = True
                GLib.timeout_add(150, tick)
            # Google sends the words only once the pictures are up: Enter
            # again every 1.5s until the answer's begun (~20s at most).
            tries = [0]

            def nudge():
                tries[0] += 1
                if poll["shape"] is not None or poll["final"] is not None or tries[0] > 13:
                    return False
                view.evaluate_javascript(PRESS_ENTER, -1, None, None, None, None)
                return True
            GLib.timeout_add(1500, nudge)

        def ask_with_pictures():
            uris = [attached(path) for path in images]
            # (The pictures as one JSON string: WebKit takes plain values.)
            arguments = GLib.Variant("a{sv}", {"pictures": GLib.Variant("s", json.dumps(uris)), "text": GLib.Variant("s", query)})
            view.call_async_javascript_function(ASK_WITH_PICTURES, -1, arguments, None, None, None, sent)
            return False
        page = "https://www.google.com/search?" + urllib.parse.urlencode(dict({"udm": "50"}, **({"authuser": account} if account is not None else {})))
        poll["ask_later"] = ask_with_pictures
        view.load_uri(page)
    elif not thread:
        view.load_uri(search_url(query, ai=True, account=account))

    def time_up(t0):
        if poll["t0"] != t0:
            return False                         # (a round since)
        if (poll["making"] or poll.get("quizzing")) and time.time() - t0 < TIMEOUT_MAKING:
            return True                          # making an image, a quiz, a file: keep waiting
        # Thinking longer with nothing written yet: a minute at most (past
        # it, Google's stuck: said, not waited on for good).
        if poll.get("thinking") and poll["shape"] is None and time.time() - t0 < TIMEOUT_THINKING:
            return True
        # Nothing written at all: Google didn't answer (its own "something
        # went wrong" comes long after), not a search without an answer.
        if poll["shape"] is None and (poll["last"] or {}).get("state") in (None, "none"):
            return finish({"state": "timeout"})
        return finish(poll["last"])

    told = {"threads": None}

    def recount_threads(t0):
        def got(view_, task):
            try:
                threads = json.loads(view_.evaluate_javascript_finish(task).to_string())
            except (GLib.Error, ValueError):
                return
            if poll["t0"] == t0 and threads and threads != told["threads"]:
                told["threads"] = threads
                tell_threads(threads)
        view.evaluate_javascript(THREADS, -1, None, None, None, got)
        return False

    # A wait of the page's, run to its end (or `seconds`): a script's
    # value, a load.
    def run_js(code):
        out = {"value": None, "done": False}

        def done(view_, task):
            try:
                out["value"] = view_.evaluate_javascript_finish(task).to_string()
            except GLib.Error:
                pass
            out["done"] = True
            Gtk.main_quit()
        view.evaluate_javascript(code, -1, None, None, None, done)
        # (Till it's done: never cut short by another's quit.)
        while not out["done"]:
            Gtk.main()
        return out["value"]

    def pause(seconds):
        over = {"done": False}

        def up():
            over["done"] = True
            Gtk.main_quit()
            return False
        GLib.timeout_add(int(seconds * 1000), up)
        while not over["done"]:
            Gtk.main()

    if thread:
        result = read_thread(thread, account, view, run_js, lambda code, args: run_js_async(view, code, args, GLib, Gtk), pause, script_for, poll)
    else:
        GLib.timeout_add_seconds(TIMEOUT, time_up, poll["t0"])
        Gtk.main()
        result = deliver(url, poll, folder=turn_folder(0))

    # The conversation goes on, on the page, while the island shows it; its
    # commands on stdin, one a line; stdin closing (the answer closed) ends
    # it. "reply <words, as JSON>": Google asked on (its own question box);
    # "choose <picks, as JSON>": the choices Google asked marked and sent
    # (see CHOOSE); "another": a quiz's "Create another quiz". Each brings
    # the conversation's next answer, read as the first was.
    while not sys.stdin.isatty() and result.get("state") not in ("missing", "offline"):
        # Google names a new conversation a moment after its first answer:
        # its list looked at again meanwhile, told if it's changed.
        for wait in (3, 8):
            GLib.timeout_add_seconds(wait, recount_threads, poll["t0"])
        command = read_command(GLib, Gtk) or ""
        if command == "another":
            view.evaluate_javascript(ANOTHER_QUIZ, -1, None, None, None, None)
        elif command.startswith("choose "):
            picks = GLib.Variant("a{sv}", {"picks": GLib.Variant("s", command[len("choose "):])})
            view.call_async_javascript_function(CHOOSE, -1, picks, None, None, None, None)
        elif command.startswith("forget "):
            # One of the account's conversations deleted, on Google (see
            # FORGET_THREAD); the list told again after.
            gone = run_js_async(view, FORGET_THREAD, {"id": command[len("forget "):].strip()}, GLib, Gtk)
            emit({"state": "forgot", "id": command[len("forget "):].strip(), "ok": gone == "deleted"})
            continue
        elif command.startswith("period "):
            # A finance chart's period ("period <answer> <chart> <key>": its
            # answer's place in the conversation, its own among the
            # answer's charts, the button's key): pressed on the page, the
            # chart read again once it's redrawn, and sent alone.
            try:
                at, index, key = command.split()[1:4]
                at, index = int(at), int(index)
            except ValueError:
                continue
            moved = run_js_async(view, CHART_PERIOD, {"turn": str(at), "index": str(index), "key": key}, GLib, Gtk)
            try:
                read = json.loads(run_js(script_for(at)) or "{}")
            except ValueError:
                read = {}
            charts = [b for b in read.get("blocks") or [] if b.get("kind") == "chart"]
            emit({"state": "redrawn", "kind": "chart", "turn": at, "index": index,
                  "block": charts[index] if index < len(charts) else None})
            continue
        elif command.startswith("day "):
            # A weather card's day ("day <answer> <card> <day>"), as a
            # chart's period: pressed on the page, the card read again
            # once its hours change, its pictures kept, and sent alone.
            try:
                at, index, day = (int(x) for x in command.split()[1:4])
            except ValueError:
                continue
            run_js_async(view, WEATHER_DAY, {"turn": str(at), "index": str(index), "day": str(day)}, GLib, Gtk)
            try:
                read = json.loads(run_js(script_for(at)) or "{}")
            except ValueError:
                read = {}
            cards = [b for b in read.get("blocks") or [] if b.get("kind") == "weather"]
            block = cards[index] if index < len(cards) else None
            if block:
                # (Into its answer's own folder, as it was kept: the same
                # pictures, the same files, nothing loaded again. A new
                # conversation's first answer has folder 0, any other its
                # place + 1.)
                kept = {"blocks": [block]}
                save_answer(kept, turn_folder(0 if at == 0 and not thread else at + 1))
                block = (kept["blocks"] or [None])[0]
            emit({"state": "redrawn", "kind": "weather", "turn": at, "index": index, "block": block})
            continue
        elif command.startswith("threads "):
            # The account's conversations, further down its list.
            try:
                threads = json.loads(run_js_async(view, MORE_THREADS, {"count": command.split()[1]}, GLib, Gtk) or "[]")
            except (ValueError, IndexError):
                threads = []
            tell_threads(threads, more=True)
            continue
        elif command.startswith("reply "):
            # Its words (as JSON), or {"text", "pictures": [paths]}: the
            # pictures put to Google's box with them, as a search's are.
            try:
                said = json.loads(command[len("reply "):])
            except ValueError:
                continue
            pictures = []
            if isinstance(said, dict):
                pictures = [p for p in said.get("pictures") or [] if isinstance(p, str) and attachable(p)][:10]
                said = said.get("text") or ""
            words = str(said)
            if pictures:
                uris = json.dumps([attached(path) for path in pictures])
                asked = run_js_async(view, ASK_WITH_PICTURES, {"pictures": uris, "text": words}, GLib, Gtk)
            else:
                asked = run_js_async(view, REPLY, {"text": words}, GLib, Gtk)
            if asked != "sent":
                emit({"state": "error", "error": "Couldn't reach Google's conversation", "url": url})
                continue
            if pictures:
                # Google sends the words only once the pictures are up:
                # Enter again every 1.5s till the answer's begun (as a
                # search with pictures).
                tries = [0]

                def nudge():
                    tries[0] += 1
                    if poll.get("shape") is not None or poll.get("final") is not None or tries[0] > 13:
                        return False
                    view.evaluate_javascript(PRESS_ENTER, -1, None, None, None, None)
                    return True
                GLib.timeout_add(1500, nudge)
        else:
            break
        turns = result.get("turns") or 1
        poll.clear()
        poll.update(fresh_poll, t0=time.time(), after_turns=turns, folder=turn_folder(turns + 1))
        poll["started"] = True
        poll["want_quiz"] = command == "another"
        GLib.timeout_add(150, tick)
        GLib.timeout_add_seconds(TIMEOUT, time_up, poll["t0"])
        Gtk.main()
        last = result
        result = deliver(url, poll, folder=turn_folder(turns + 1))
        # (Nothing new read: the conversation's still as long as it was.)
        result.setdefault("turns", last.get("turns"))
    return 0


def run_js_async(view, code, arguments, GLib, Gtk):
    """An async function of the page's (`code`, its `arguments` as strings),
    run to its end: its value as a string, or ""."""
    out = {"value": "", "done": False}

    def done(view_, task):
        try:
            out["value"] = view_.call_async_javascript_function_finish(task).to_string()
        except GLib.Error as e:
            out["value"] = str(e)
        out["done"] = True
        Gtk.main_quit()
    args = GLib.Variant("a{sv}", {k: GLib.Variant("s", v) for k, v in arguments.items()})
    view.call_async_javascript_function(code, -1, args, None, None, None, done)
    while not out["done"]:
        Gtk.main()
    return out["value"]


# A reply in the conversation: put in Google's own question box (its
# textarea, the page's only one shown), and sent.
REPLY = SLEEP + """
let box = null;
for (let t = 0; t < 50 && !box; t++) {
  box = [...document.querySelectorAll("textarea")].find(e => e.getBoundingClientRect().width > 0);
  if (!box) await sleep(100);
}
if (!box) return "no question box";
box.focus();
Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value").set.call(box, text);
box.dispatchEvent(new Event("input", {bubbles: true}));
await sleep(300);
box.dispatchEvent(new KeyboardEvent("keydown", {key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true, cancelable: true}));
return "sent";
"""


# The side bar's list of the account's conversations (it holds only the
# rows it shows, more as it's scrolled): sideList(), with the box that
# scrolls it (`box`, or null), the bar opened first if it's shut (its first
# button, top left); null with no list at all.
SIDE_LIST = SLEEP + r"""
const sideList = async () => {
  const first = document.querySelector("[data-thread-id]");
  if (!first) return null;
  const list = first.closest("[role=list]") || first.parentElement;
  if (!list.getBoundingClientRect().height || !first.getBoundingClientRect().width) {
    const open = [...document.querySelectorAll("button")].find(b => { const r = b.getBoundingClientRect(); return r.width > 0 && r.x < 80 && r.y < 150 && b.getAttribute("aria-hidden") !== "true" });
    if (open) { open.click(); await sleep(900); }
  }
  let box = list;
  while (box && !(box.scrollHeight > box.clientHeight + 4 && /auto|scroll/.test(getComputedStyle(box).overflowY))) box = box.parentElement;
  return { box };
};
"""


# One of the account's conversations (its `id`), opened from the side bar's
# list, on AI Mode's own page, once the list is in: there already (the bar
# shut or not), or further down the list, scrolled to.
OPEN_THREAD = SIDE_LIST + r"""
const find = () => [...document.querySelectorAll("[data-thread-id]")].find(e => e.getAttribute("data-thread-id") === id);
// (The list comes in a moment after the page: waited for, 8s at most.)
for (let t = 0; t < 80 && !document.querySelector("[data-thread-id]"); t++) await sleep(100);
let row = find();
if (!row) {
  const side = await sideList();
  const box = side && side.box;
  for (let step = 0; box && !row && step < 120; step++) {
    const before = box.scrollTop;
    box.scrollTop = before + box.clientHeight * 0.8;
    await sleep(350);
    row = find();
    if (box.scrollTop === before) break;
  }
}
if (row) row.click();
return row ? "opened" : "missing";
"""
# A finance chart's period button pressed (see overview.js's charts: the
# chart `index` of the answer `turn`, the button with the `key`), then a
# wait till its lines change (8s at most). "moved", "same", or why not.
CHART_PERIOD = SLEEP + r"""
const box = [...document.querySelectorAll('[data-subtree~="aimc"]')][+turn];
if (!box) return "no answer";
const svg = [...box.querySelectorAll("svg")].filter(s => s.querySelector("g[role=region]") && s.querySelector("polyline") && !s.closest("[data-ignore-copy]"))[+index];
if (!svg) return "no chart";
let root = svg;
while (root.parentElement && root !== box && !root.querySelector("button[key]")) root = root.parentElement;
const button = root.querySelector('button[key="' + key + '"]');
if (!button) return "no button";
// (Read anew each time: the page may draw a new chart in its place.)
const charts = () => [...box.querySelectorAll("svg")].filter(s => s.querySelector("g[role=region]") && s.querySelector("polyline") && !s.closest("[data-ignore-copy]"));
const shape = () => { const now = charts()[+index]; return now ? [...now.querySelectorAll("polyline")].map(p => p.getAttribute("points") || "").join("|") : "" };
const before = shape();
button.click();
for (let t = 0; t < 80; t++) {
  await sleep(100);
  if (shape() && shape() !== before) { await sleep(250); return "moved" }
}
return "same";
"""


# A weather card's day pressed (see overview.js's weather: the card `index`
# of the answer `turn`, its day `day`), then a wait till its hours change
# (6s at most). "moved", "same", or why not.
WEATHER_DAY = SLEEP + r"""
const box = [...document.querySelectorAll('[data-subtree~="aimc"]')][+turn];
if (!box) return "no answer";
const cards = [...box.querySelectorAll("article")].filter(a => a.querySelector("[role=list] [role=listitem] img[alt]")
  && [...a.querySelectorAll("button[aria-label]")].some(b => /°/.test(b.getAttribute("aria-label"))));
const card = cards[+index];
if (!card) return "no card";
const button = [...card.querySelectorAll("button[aria-label]")].filter(b => /°/.test(b.getAttribute("aria-label")) && b.querySelector("img[alt]"))[+day];
if (!button) return "no day";
const hours = () => { const list = card.querySelector("[role=list]"); return list ? list.innerText : "" };
const before = hours();
button.click();
for (let t = 0; t < 60; t++) {
  await sleep(100);
  if (hours() !== before) { await sleep(250); return "moved" }
}
return "same";
"""


# The account's conversations, as overview.js reads them.
THREADS = """JSON.stringify([...document.querySelectorAll("[data-thread-id]")].map(b => ({
  id: b.getAttribute("data-thread-id"),
  title: (b.getAttribute("aria-label") || b.textContent || "").trim().replace(/,\\s*\\d+\\s+\\S+\\s+\\d+$/, ""),
  current: b.getAttribute("aria-current") === "true",
})).filter(t => t.id && t.title))"""
# The account's conversations, `count` of them at most (the side bar's list
# holds only the rows it shows: the bar opened, its first button at the top
# left, and the list scrolled down a screen at a time), with how many there
# are in all (`of`, each row's place in it: "Title, 12 of 300").
MORE_THREADS = SIDE_LIST + r"""
const want = Number(count) || 10;
const side = await sideList();
if (!side) return "[]";
const box = side.box;
const seen = new Map();
let total = 0;
const read = () => {
  for (const b of document.querySelectorAll("[data-thread-id]")) {
    const label = (b.getAttribute("aria-label") || b.textContent || "").trim();
    const place = label.match(/,\s*(\d+)\s+\S+\s+(\d+)$/);
    const at = place ? Number(place[1]) : seen.size + 1;
    if (place) total = Number(place[2]);
    if (!seen.has(at)) seen.set(at, { id: b.getAttribute("data-thread-id"), title: label.replace(/,\s*\d+\s+\S+\s+\d+$/, ""),
      current: b.getAttribute("aria-current") === "true", of: 0 });
  }
};
read();
for (let step = 0; box && step < 60 && seen.size < want && (!total || seen.size < total); step++) {
  const before = box.scrollTop;
  box.scrollTop = before + box.clientHeight * 0.8;
  await sleep(350);
  read();
  if (box.scrollTop === before) break;
}
const rows = [...seen.entries()].sort((a, b) => a[0] - b[0]).map(e => Object.assign(e[1], { of: total })).filter(t => t.id && t.title);
return JSON.stringify(rows.slice(0, want));
"""
# One of the account's conversations deleted, as from Google's side bar: its
# row found (the list scrolled to it), its options button (the row's other
# button) opened, the menu's last item (Delete) picked, and the dialog's
# last button (its Delete) pressed.
FORGET_THREAD = SLEEP + r"""
// (The one before's menu and dialog gone first: still fading out, their
// items would be taken for this one's.)
const shown = sel => [...document.querySelectorAll(sel)].some(e => e.getBoundingClientRect().width > 0);
for (let t = 0; t < 30 && shown("[role=menu], [role=menuitem], [role=dialog], [role=alertdialog]"); t++) await sleep(100);
const find = () => [...document.querySelectorAll("[data-thread-id]")].find(b => b.getAttribute("data-thread-id") === id);
const first = document.querySelector("[data-thread-id]");
if (!first) return "no list";
if (!first.getBoundingClientRect().width) {
  const open = [...document.querySelectorAll("button")].find(b => { const r = b.getBoundingClientRect(); return r.width > 0 && r.x < 80 && r.y < 150 && b.getAttribute("aria-hidden") !== "true" });
  if (open) { open.click(); await sleep(900); }
}
let box = (first.closest("[role=list]") || first.parentElement);
while (box && !(box.scrollHeight > box.clientHeight + 4 && /auto|scroll/.test(getComputedStyle(box).overflowY))) box = box.parentElement;
if (box) box.scrollTop = 0;
await sleep(300);
let row = find();
for (let step = 0; !row && box && step < 60; step++) {
  const before = box.scrollTop;
  box.scrollTop = before + box.clientHeight * 0.8;
  await sleep(350);
  row = find();
  if (box.scrollTop === before) break;
}
if (!row) return "not found";
// (Only the row's own list item, holding this one conversation: never a
// wider box, whose buttons could be another conversation's.)
const item = row.closest("[role=listitem]");
if (!item || item.querySelectorAll("[data-thread-id]").length !== 1) return "no row";
row.scrollIntoView({ block: "center" });
await sleep(200);
const options = [...item.querySelectorAll("button")].find(b => b !== row && !row.contains(b)
  && (b.hasAttribute("aria-haspopup") || b.hasAttribute("aria-expanded")));
if (!options) return "no options";
options.click();
let menu = [];
for (let t = 0; t < 20 && !menu.length; t++) { await sleep(100); menu = [...document.querySelectorAll("[role=menuitem]")].filter(e => e.getBoundingClientRect().width > 0); }
if (!menu.length) return "no menu";
// Delete, by its name (in the page's language) where it has one; the last
// item (where Google keeps it) otherwise. The same for the dialog's button.
const named = e => (e.getAttribute("aria-label") || "") + " " + e.textContent;
const deleteWords = /delet|exclu|elimin|supprim|lösch|usuń|удал|削除|删除|삭제/i;
const pick = list => list.find(e => deleteWords.test(named(e))) || list[list.length - 1];
pick(menu).click();
let dialog = null;
for (let t = 0; t < 20 && !dialog; t++) {
  await sleep(100);
  dialog = [...document.querySelectorAll("[role=dialog], [role=alertdialog]")].filter(d => d.getBoundingClientRect().width > 0 && d.querySelector("button")).pop();
}
if (!dialog) return "no dialog";
pick([...dialog.querySelectorAll("button")].filter(b => b.getBoundingClientRect().width > 0)).click();
for (let t = 0; t < 30; t++) { await sleep(100); if (!find()) return "deleted"; }
return "still there";
"""
# Its answers so far once they're all in (each marked complete, the images
# Google made in them loaded), or 0.
THREAD_READY = """(() => {
  if (location.pathname.startsWith("/sorry")) return -1;
  const boxes = [...document.querySelectorAll('[data-subtree~="aimc"]')];
  const made = [...document.querySelectorAll('[id^="aim-img-"]')].every(box => [...box.querySelectorAll("img")].some(i => i.naturalWidth > 0));
  return boxes.length && made && boxes.every(b => b.getAttribute("data-complete") === "true") ? boxes.length : 0;
})()"""
# The conversation taken up to its start (Google brings its earlier answers
# in as it's scrolled up to them): its first answer's scrolling box, and the
# page, to the top.
THREAD_TOP = """(() => {
  const first = document.querySelector('[data-subtree~="aimc"]');
  for (let e = first; e; e = e.parentElement)
    if (e.scrollHeight > e.clientHeight + 4 && /auto|scroll/.test(getComputedStyle(e).overflowY)) e.scrollTop = 0;
  window.scrollTo(0, 0);
  return true;
})()"""


def read_thread(thread, account, view, run_js, run_async, pause, script_for, poll):
    """One of the account's conversations (its id), whole: AI Mode's page
    loaded, the conversation opened from its list, each answer read with
    what was asked for it and its pictures saved; printed as one
    ("conversation", its turns), then the account's conversations. Its
    last read, for the conversation to go on from."""
    home = "https://www.google.com/search?" + urllib.parse.urlencode(dict({"udm": "50"}, **({"authuser": account} if account is not None else {})))
    poll["started"] = True                       # (nothing read till it's open)
    view.load_uri(home)
    for _ in range(50):
        pause(0.3)
        if not view.is_loading():
            break
    if run_async(OPEN_THREAD, {"id": thread}) != "opened":
        emit({"state": "error", "error": "That conversation isn't in your Google account's history", "url": home})
        return {"state": "error"}
    count = 0
    for _ in range(60):
        pause(0.4)
        count = int(float(run_js(THREAD_READY) or 0))
        if count:
            break
    if count < 0:
        emit({"state": "blocked", "url": home})
        return {"state": "blocked"}
    if not count:
        emit({"state": "error", "error": "Couldn't open that conversation", "url": home})
        return {"state": "error"}
    # The whole of it: taken up to its start till no more answers come in
    # (each one in, complete), its pictures meanwhile.
    same = 0
    for _ in range(60):
        run_js(THREAD_TOP)
        pause(0.3)
        now = int(float(run_js(THREAD_READY) or 0))
        if now > count:
            count, same = now, 0
        elif now == count:
            same += 1
            if same >= 3:
                break
    read, threads = [], None
    for turn in range(count):
        try:
            result = json.loads(run_js(script_for(turn)) or "{}")
        except ValueError:
            result = {}
        result.pop("raw", None)
        threads = result.pop("threads", threads)
        if result.get("state") != "ok":
            continue
        result = finished(result)
        result.pop("turns", None)
        read.append((turn, result))
    # What each answer holds (its pictures, the files Google made in it)
    # kept, the latest answers first: it opens at its end, and with no room
    # left for all of it (see make_room), the earliest go without.
    for turn, result in reversed(read):
        keep_files(result, turn_folder(turn + 1))
        try:
            save_answer(result, turn_folder(turn + 1))
        except Exception as e:  # noqa: BLE001
            print("[pictures] %s" % e, file=sys.stderr, flush=True)
        result.update(drop_unsaved(result))
        result.pop("state", None)
    turns = [result for _, result in read]
    emit({"state": "conversation", "turns": turns, "url": home})
    tell_threads(threads)
    return {"state": "ok", "turns": count}


# The latest choices answered: each question's picks (by their values)
# marked, then the button under them, once it's on, pressed.
CHOOSE = SLEEP + """
const latest = [...document.querySelectorAll('[data-subtree~="aimc"]')].pop() || document;
const questions = [...latest.querySelectorAll("[data-question]")];
JSON.parse(picks).forEach((values, i) => {
  const q = questions[i];
  if (!q) return;
  for (const input of q.querySelectorAll("input"))
    if (values.indexOf(input.value) >= 0 && !input.checked) input.click();
});
let root = questions[0];
for (let up = 0; root && up < 6 && root.parentElement && ![...root.querySelectorAll("button")].some(b => !b.closest("[data-question]")); up++) root = root.parentElement;
const send = root && [...root.querySelectorAll("button")].filter(b => !b.closest("[data-question]")).pop();
for (let t = 0; send && t < 30 && send.disabled; t++) await sleep(100);
if (send && !send.disabled) send.click();
return send ? "sent" : "no button";
"""


# Google's own "Create another quiz", the last button in the latest quiz
# (after "Explain my results").
ANOTHER_QUIZ = """(() => {
  const key = [...document.querySelectorAll("[data-answer-key-container]")].pop();
  const root = key && (key.closest("[data-skip-canvas-highlight]") || key.parentElement.parentElement);
  const last = root && [...root.querySelectorAll("button")].filter(b => !b.hasAttribute("data-mcq-index") && !b.getAttribute("aria-controls")).pop();
  if (last) last.click();
  return !!last;
})()"""


# What the island sent past the line read (two can come at once).
COMMANDS = []


def read_command(GLib, Gtk):
    """A line from the island on stdin, or None once it's closed."""
    if COMMANDS:
        return COMMANDS.pop(0)
    got = {"line": None, "done": False}

    def ready(fd, condition):
        data = os.read(fd, 65536) if condition & GLib.IO_IN else b""
        lines = [x.strip() for x in data.decode("utf-8", "replace").split("\n") if x.strip()] if data else []
        if data and not lines:
            return True                          # (a blank line: still waiting)
        got["line"] = lines[0] if lines else None
        COMMANDS.extend(lines[1:])
        got["done"] = True
        Gtk.main_quit()
        return False
    GLib.io_add_watch(sys.stdin.fileno(), GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, ready)
    # (Till a line comes, or stdin closes: never cut short by a page's
    # late quit.)
    while not got["done"]:
        Gtk.main()
    return got["line"]


def finished(result):
    """An answer as read, cut to what's whole: a quiz as far as Google got
    with it (none if it made no question)."""
    for key in ("loaded", "length", "done", "generating", "imageSlots", "thinking"):
        result.pop(key, None)
    if result.get("blocks"):
        result["blocks"] = [b for b in result["blocks"] if b.get("kind") != "quiz" or b.get("questions")]
        for b in result["blocks"]:
            if b.get("kind") == "quiz":
                b["loading"] = False
    return result


def tell_threads(threads, more=False):
    """The conversations Google keeps for the account (see overview.js), the
    open one marked: for the island's menu and title. `more`: the ones the
    island asked for, further down the list (not the page's first ten,
    told on their own)."""
    if threads is not None:
        emit(dict({"state": "meta", "threads": threads}, **({"more": True} if more else {})))


def deliver(url, poll, folder):
    """The answer as read, finished: cut to what's whole, its pictures
    saved in `folder` (its turn's), printed, and the account's
    conversations after it."""
    result = poll["final"] or poll["last"] or {"state": "none"}
    threads = result.pop("threads", None)
    result = finished(result)
    result["url"] = url
    if result.get("state") == "ok":
        keep_files(result, folder, poll.get("files"))
        # If saving its pictures fails, the answer still shows.
        try:
            save_answer(result, folder)
        except Exception as e:  # noqa: BLE001
            print("[pictures] %s" % e, file=sys.stderr, flush=True)
            # Pictures not saved don't go out as addresses (the island shows
            # files only): left out.
            result = drop_unsaved(result)
    emit(result)
    tell_threads(threads)
    return result


def main(argv):
    args = argv[1:]
    if args[:1] == ["--verify"]:
        args = args[1:]
        account = None
        if args[:1] == ["--account"] and len(args) > 1:
            account = account_of(args[1])
            args = args[2:]
        light = args[:1] == ["--light"]
        if args[:1] in (["--light"], ["--dark"]):
            args = args[1:]
        if args[:1] == ["--"]:
            args = args[1:]
        return verify(" ".join(args).strip(), light, account)
    if args[:1] == ["--signin"]:
        return sign_in(" ".join(args[1:]).strip())
    if args[:1] == ["--add-account"]:
        return sign_in("", email=args[1] if len(args) > 1 else "")
    if args[:1] == ["--accounts"]:
        emit({"accounts": list_accounts()})
        return 0
    if args[:1] == ["--remove"] and len(args) > 1:
        emit({"accounts": remove_account(args[1])})
        return 0
    if args[:1] == ["--signout"]:
        emit({"accounts": sign_out()})
        return 0
    # The account's conversations (for the island's menu, with no page of
    # its own open), off AI Mode's page.
    # Deleted on Google, with no conversation's page open to do it on: its
    # id, then any more on stdin (one a line, till "done"), on one page.
    if args[:1] == ["--forget"] and len(args) > 2:
        account = account_of(args[1])
        home = "https://www.google.com/search?" + urllib.parse.urlencode(dict({"udm": "50"}, **({"authuser": account} if account is not None else {})))
        forget_threads(home, args[2])
        return 0
    # A file of the user's (one attached to a question), previewed as one
    # Google made is (see file_preview), into a folder of its own with the
    # files: {"state": "preview", "path", "name", "size", "type", "preview"}
    # (preview null: the island can't show it).
    if args[:1] == ["--preview"] and len(args) > 1 and os.path.isfile(args[1]):
        path = args[1]
        kind = os.path.splitext(path)[1][1:].lower()
        folder = os.path.join(FILES, "preview-" + hashlib.sha1(path.encode()).hexdigest()[:16])
        shutil.rmtree(folder, ignore_errors=True)
        os.makedirs(folder, mode=0o700, exist_ok=True)
        try:
            preview = file_preview(path, kind, folder)
        except Exception as e:  # noqa: BLE001
            print("[file preview] %s" % e, file=sys.stderr, flush=True)
            preview = None
        emit({"state": "preview", "path": path, "name": os.path.basename(path), "size": os.path.getsize(path),
              "type": kind, "preview": preview})
        return 0
    if args[:1] == ["--threads"]:
        account = account_of(args[1]) if len(args) > 1 else None
        count = args[2] if len(args) > 2 and args[2].isdigit() else "10"
        home = "https://www.google.com/search?" + urllib.parse.urlencode(dict({"udm": "50"}, **({"authuser": account} if account is not None else {})))
        try:
            threads = json.loads(offscreen_page(home, MORE_THREADS, wait=30, arguments={"count": count}) or "[]")
        except ValueError:
            threads = []
        tell_threads(threads, more=True)
        return 0
    # Options, in any order: as one of the profile's accounts (its index,
    # Google's authuser); in the island's look (pages, and Google's code
    # colours, match).
    account, light, images, thread = None, False, [], None
    while args[:1] and args[0].startswith("--"):
        # The question after "--", whatever it starts with ("--force in
        # git?" is a question, not an option).
        if args[0] == "--":
            args = args[1:]
            break
        if args[0] == "--account" and len(args) > 1:
            account = account_of(args[1])
            args = args[2:]
            continue
        # One of the account's conversations, opened whole (its id: see
        # read_thread).
        if args[0] == "--thread" and len(args) > 1:
            thread = args[1]
            args = args[2:]
            continue
        # Pictures asked about along with the words (up to 10).
        if args[0] == "--image" and len(args) > 1:
            if len(images) < 10 and attachable(args[1]):
                images.append(args[1])
            args = args[2:]
            continue
        light = args[0] == "--light" or (light and args[0] != "--dark")
        args = args[1:]
    query = " ".join(args).strip()
    url = search_url(query)
    if not query and not images and not thread:
        emit({"state": "error", "error": "nothing to search", "url": url})
        return 1
    _lock = only_search()

    try:
        GLib, Gtk, WebKit2 = load_webkit()
    except (ImportError, ValueError) as e:
        emit({"state": "missing", "error": str(e), "url": url})
        return 0
    # No network at all: said at once, rather than after a load times out.
    try:
        from gi.repository import Gio
        if not Gio.NetworkMonitor.get_default().get_network_available():
            emit({"state": "offline", "url": url})
            return 0
    except Exception:  # noqa: BLE001
        pass

    return read_answer(query, light, account, url, images=images, thread=thread)

if __name__ == "__main__":
    sys.exit(main(sys.argv))
