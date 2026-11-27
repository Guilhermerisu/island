"""Google's AI answer for a search (AI Mode), read off the page in a hidden web view.

The answer only exists on the rendered page (Google builds it with
JavaScript), so the search is loaded in WebKitGTK, the web engine Omarchy
already ships (Aether uses it), drawn offscreen: no window ever opens, and no
browser is driven by automation. overview.js reads the answer off the page;
the same search is one click away in the user's own browser, at "url".

  overview.py [--light|--dark] "question"
      prints the result as one line of JSON:
      {state, blocks, sources, links, photos, url}
      While Google makes an image, a line {"state": "generating", "label",
      "blocks"} comes first: just a "making" block, where the image will be.
      state: "ok", "none" (no AI answer for this search), "blocked" (Google
      asked for a captcha), "signin" (this needs a Google account, as making
      images does: Google's words in "message"), "missing" (WebKitGTK isn't
      installed), "error"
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
  overview.py --account N "question"
      searches as the profile's Nth signed-in account (Google's authuser)
  overview.py --verify "question"
      shows Google's check in a window for the user to answer, and prints
      {"state": "verified"} once it lets the search through

ISLAND_SEARCH_DEBUG=1 prints timings to stderr.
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
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
TIMEOUT = 30
TIMEOUT_MAKING = 120
T0 = time.time()
BROWSER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

# Answers and their pictures are kept for a while in a folder in RAM
# ($XDG_RUNTIME_DIR, a tmpfs gone at logout), so asking again shows them at
# once without searching Google again. Hard limits: room is made *before* an
# answer is written, and an answer never takes more than ENTRY_MAX, so the
# folder never holds more than CACHE_MAX.
CACHE = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "island-search")
CACHE_MAX = 10 << 20
ENTRY_MAX = 3 << 20
CACHE_ENTRIES = 20
CACHE_TTL = 15 * 60
PICTURE_MAX = 900 << 10
ICON_MAX = 64 << 10
MADE_MAX = 2800 << 10                # an image Google made, at full size
PHOTOS = 10


def mark(what):
    if os.environ.get("ISLAND_SEARCH_DEBUG"):
        print("[time] %5.2fs %s" % (time.time() - T0, what), file=sys.stderr, flush=True)


def emit(result):
    print(json.dumps(result, ensure_ascii=False), flush=True)


def search_url(query, ai=False, account=None):
    params = {"q": query, "udm": "50"} if ai else {"q": query}
    if account:
        params["authuser"] = str(account)
    return "https://www.google.com/search?" + urllib.parse.urlencode(params)


def profile_dir():
    return os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "island", "search-webkit")


# --- The cache ---------------------------------------------------------------

def cache_key(query, light=False, account=None):
    """One answer per question, look (light or dark: code colours differ)
    and account."""
    normal = " ".join(query.lower().split()).rstrip("?!. ") + (" light" if light else "") + (" @%s" % account if account else "")
    return hashlib.sha1(normal.encode()).hexdigest()[:16]


def folder_size(path):
    total = 0
    for root, _, files in os.walk(path):
        for name in files:
            try:
                total += os.path.getsize(os.path.join(root, name))
            except OSError:
                pass
    return total


def prune_cache(room):
    """Drop expired answers, then the oldest, until at most CACHE_ENTRIES - 1
    remain and `room` more bytes fit under CACHE_MAX."""
    entries = []
    for name in os.listdir(CACHE):
        path = os.path.join(CACHE, name)
        if not os.path.isdir(path):
            try:
                os.remove(path)
            except OSError:
                pass
            continue
        try:
            mtime = os.path.getmtime(path)
        except OSError:
            continue
        if time.time() - mtime > CACHE_TTL:
            shutil.rmtree(path, ignore_errors=True)
        else:
            entries.append((mtime, path, folder_size(path)))
    entries.sort()
    total = sum(size for _, _, size in entries)
    while entries and (len(entries) >= CACHE_ENTRIES or total + room > CACHE_MAX):
        _, path, size = entries.pop(0)
        shutil.rmtree(path, ignore_errors=True)
        total -= size


def cached(query, light, account=None):
    path = os.path.join(CACHE, cache_key(query, light, account), "answer.json")
    try:
        if time.time() - os.path.getmtime(path) <= CACHE_TTL:
            with open(path, encoding="utf-8") as f:
                return json.load(f)
    except (OSError, ValueError):
        pass
    return None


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


def site_domain(source):
    """A source's domain, when the extraction has it (its link, or a name
    that is one), else ""."""
    for u in (source.get("link"), source.get("site")):
        host = urllib.parse.urlparse(u if "://" in (u or "") else "https://" + (u or "")).hostname or ""
        if "." in host and " " not in host and "google." not in host:
            return host[4:] if host.startswith("www.") else host
    return ""


PICTURE_KEYS = ("src", "img", "icon", "original")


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
    partial = mark_pictures({k: v for k, v in result.items() if k not in ("images", "loaded", "length", "done", "generating")})
    partial["photos"] = ["pending"] * min(len(result.get("images") or []), PHOTOS)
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


def save_answer(query, result, light, account=None):
    """Save the answer's pictures (into result, as file paths) and the answer."""
    entry = os.path.join(CACHE, cache_key(query, light, account))
    shutil.rmtree(entry, ignore_errors=True)
    prune_cache(room=ENTRY_MAX)
    os.makedirs(entry, mode=0o700, exist_ok=True)
    used = [0]

    def keep(src, data):
        """Write a picture into the answer's folder, if it fits under
        ENTRY_MAX (64K kept for answer.json); its path, or ""."""
        if not data or used[0] + len(data) > ENTRY_MAX - (64 << 10):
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
        domain = site_domain(source)
        if not domain:
            return None
        url = "https://www.google.com/s2/favicons?domain=%s&sz=64" % urllib.parse.quote(domain)
        data = fetch(url, ICON_MAX)
        return (url, data) if data else None

    with ThreadPoolExecutor(max_workers=8) as pool:
        sharp = list(pool.map(sharp_icon, sources))
    for source, found in zip(sources, sharp):
        source["icon"] = keep(*found) if found else picture(source.get("icon"), ICON_MAX)
        source.pop("thumb", None)

    text = json.dumps(result, ensure_ascii=False)
    if len(text.encode()) <= 64 << 10:
        with open(os.path.join(entry, "answer.json"), "w", encoding="utf-8") as f:
            f.write(text)


# --- The search ----------------------------------------------------------------

def only_search():
    """One search at a time: a new one stops the one still running (another
    monitor's island, or one left behind), then holds a lock until it ends."""
    os.makedirs(CACHE, mode=0o700, exist_ok=True)
    pid_file = os.path.join(os.path.dirname(CACHE), "island-search.pid")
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


def webkit_context(WebKit2):
    """A profile of the island's own that keeps its cookies between searches,
    like any browser coming back to a site (a brand-new visitor every time
    stands out), and keeps the pass Google gives once its check is answered.
    No page cache: nothing grows on disk."""
    profile = profile_dir()
    os.makedirs(profile, mode=0o700, exist_ok=True)
    data = WebKit2.WebsiteDataManager(base_data_directory=profile, base_cache_directory=os.path.join(profile, "cache"))
    data.get_cookie_manager().set_persistent_storage(os.path.join(profile, "cookies.sqlite"), WebKit2.CookiePersistentStorage.SQLITE)
    context = WebKit2.WebContext(website_data_manager=data)
    context.set_cache_model(WebKit2.CacheModel.DOCUMENT_VIEWER)
    return context


def to_empty_workspace(GLib):
    """Once this process's window is up, move it to the first empty
    workspace (counting up from 1) and go there with it, as links do."""
    import subprocess

    def hypr(*args):
        try:
            return subprocess.run(["hyprctl", *args], capture_output=True, text=True, timeout=3).stdout
        except (OSError, subprocess.TimeoutExpired):
            return ""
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


def verify(query):
    """Google's "is this a person?" check, in a window of the island's own web
    view, for the user to answer. It closes once Google lets the search
    through (after asking, or straight away if it no longer asks), and a
    window closed on the search counts too: the island then searches again.
    The pass stays in the profile."""
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("WebKit2", "4.1")
    from gi.repository import GLib, Gtk, WebKit2

    view = WebKit2.WebView.new_with_context(webkit_context(WebKit2))
    window = Gtk.Window(title="Island — Google verification")
    window.set_default_size(480, 680)
    window.add(view)
    window.connect("destroy", Gtk.main_quit)
    seen = {"passed": False}

    def on_search(view_):
        return urllib.parse.urlparse(view_.get_uri() or "").path == "/search"

    def on_load(view_, event):
        if event == WebKit2.LoadEvent.FINISHED and on_search(view_) and not seen["passed"]:
            seen["passed"] = True
            window.destroy()

    def on_close(window_, event):
        seen["passed"] = seen["passed"] or on_search(view)
        return False

    view.connect("load-changed", on_load)
    window.connect("delete-event", on_close)
    view.load_uri(search_url(query or "google", ai=True))
    window.show_all()
    to_empty_workspace(GLib)
    Gtk.main()
    emit({"state": "verified" if seen["passed"] else "closed"})
    return 0


def offscreen_page(url, script, wait=8):
    """Loads a page in the island's profile, offscreen, and returns
    `script`'s string result once it's loaded (or None)."""
    os.environ.setdefault("WEBKIT_DISABLE_COMPOSITING_MODE", "1")
    os.environ.setdefault("WEBKIT_DISABLE_DMABUF_RENDERER", "1")
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("WebKit2", "4.1")
    from gi.repository import GLib, Gtk, WebKit2
    view = WebKit2.WebView.new_with_context(webkit_context(WebKit2))
    window = Gtk.OffscreenWindow()
    window.add(view)
    window.show_all()
    out = {"value": None}

    def done(view_, task):
        try:
            out["value"] = view_.evaluate_javascript_finish(task).to_string()
        except GLib.Error:
            pass
        Gtk.main_quit()

    def on_load(view_, event):
        if event == WebKit2.LoadEvent.FINISHED:
            view_.evaluate_javascript(script, -1, None, None, None, done)

    view.connect("load-changed", on_load)
    view.load_uri(url)
    GLib.timeout_add_seconds(wait, lambda: Gtk.main_quit() or False)
    Gtk.main()
    return out["value"]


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
    with open(removed_path(), "w") as f:
        json.dump(sorted(emails), f)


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
    removed = removed_accounts()
    accounts = [a for a in accounts if a["email"] not in removed]
    folder = os.path.join(profile_dir(), "photos")
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder, mode=0o700, exist_ok=True)
    for a in accounts:
        # The photo at 128px (its address names the size: …/s48-c/photo.jpg).
        data = fetch(re.sub(r"/s\d+(-c)?/", "/s128-c/", a["photo"]), 512 << 10) if a["photo"] else None
        a["photo"] = ""
        if data:
            a["photo"] = os.path.join(folder, "%d" % a["index"])
            with open(a["photo"], "wb") as f:
                f.write(data)
    with open(os.path.join(profile_dir(), "accounts.json"), "w") as f:
        json.dump({"accounts": accounts}, f)
    return accounts


def list_accounts():
    return save_accounts(google_accounts())


def remove_account(email):
    """Takes one account off the island: Google signs out only all accounts
    at once, so this one stays signed in to the island's profile, unused;
    signing in to it again (Add account) brings it back. At once, without
    asking Google."""
    keep_removed(removed_accounts() | {email})
    try:
        with open(os.path.join(profile_dir(), "accounts.json")) as f:
            accounts = json.load(f).get("accounts", [])
    except (OSError, ValueError):
        accounts = []
    accounts = [a for a in accounts if a.get("email") != email]
    with open(os.path.join(profile_dir(), "accounts.json"), "w") as f:
        json.dump({"accounts": accounts}, f)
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
        if event == WebKit2.LoadEvent.FINISHED:
            mark("sign-in page %s%s" % (host, where.path))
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


def main(argv):
    args = argv[1:]
    if args[:1] == ["--verify"]:
        return verify(" ".join(args[1:]).strip())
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
    # As one of the profile's accounts (its index, Google's authuser).
    account = None
    if args[:1] == ["--account"] and len(args) > 1:
        account = args[1] if args[1].isdigit() else None
        args = args[2:]
    # The island's look, so pages (and Google's code colours) match it.
    light = args[:1] == ["--light"]
    if args[:1] in (["--light"], ["--dark"]):
        args = args[1:]
    query = " ".join(args).strip()
    url = search_url(query)
    if not query:
        emit({"state": "error", "error": "nothing to search", "url": url})
        return 1
    _lock = only_search()
    answer = cached(query, light, account)
    if answer:
        emit(answer)
        return 0

    # Offscreen there's no GL context for WebKit's GPU compositing: draw in
    # software (WebKit can't start offscreen otherwise).
    os.environ.setdefault("WEBKIT_DISABLE_COMPOSITING_MODE", "1")
    os.environ.setdefault("WEBKIT_DISABLE_DMABUF_RENDERER", "1")
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        gi.require_version("WebKit2", "4.1")
        from gi.repository import GLib, Gtk, WebKit2
    except (ImportError, ValueError) as e:
        emit({"state": "missing", "error": str(e), "url": url})
        return 0
    mark("webkit loaded")

    with open(os.path.join(HERE, "overview.js"), encoding="utf-8") as f:
        script = ("location.pathname.startsWith('/sorry') ? JSON.stringify({state: 'blocked'}) : "
                  + f.read().strip().rstrip(";"))

    # Pages in the island's look (Google's code colours are made for it).
    Gtk.Settings.get_default().set_property("gtk-application-prefer-dark-theme", not light)
    view = WebKit2.WebView.new_with_context(webkit_context(WebKit2))
    # A desktop's window (Google lays the answer out as on one).
    window = Gtk.OffscreenWindow()
    window.set_default_size(1200, 900)
    window.add(view)
    window.show_all()

    poll = {"shape": None, "still": 0, "waited": 0, "started": False, "last": None, "final": None, "making": False, "shown": None}

    # Settles the search once: the first outcome wins and the loop ends;
    # saving and printing come after it, never inside a poll's callback.
    def finish(result):
        if poll["final"] is None:
            poll["final"] = result or {"state": "none"}
            Gtk.main_quit()
        return False

    def read(view_, task):
        if poll["final"] is not None:
            return
        try:
            result = json.loads(view_.evaluate_javascript_finish(task).to_string())
        except (GLib.Error, ValueError):
            return
        poll["last"] = result
        # An image being made: the island shows that while it waits.
        if result.get("generating") and not poll["making"]:
            poll["making"] = True
            mark("making an image")
            # With the answer so far (its text, where the image will be), so
            # the island shows it now; pictures and icons come with the end.
            # Only the image's place for now: its text ("Here's the image")
            # comes with the image.
            emit({"state": "generating", "label": result["generating"] if result["generating"] != "…" else "",
                  "blocks": [{"kind": "making", "text": "", "cites": []}], "url": url})
        if result.get("generating"):
            poll["still"] = 0
            return
        if result.get("state") in ("blocked", "signin"):
            finish(result)
        elif result.get("state") == "ok":
            if poll["shape"] is None:
                mark("answer begun")
                poll["begun"] = time.time()
            shape = (result.get("length"), len(result.get("sources") or []))
            poll["still"] = poll["still"] + 1 if shape == poll["shape"] else 0
            poll["shape"] = shape
            # Done once Google adds what it adds under a finished answer (its
            # feedback buttons, or its source cards) and nothing changed for
            # ~0.75s; failing both, ~6s with nothing new (it can pause a few
            # seconds mid-answer). (The page's data-complete flag is set on
            # the first chunk already: no use.)
            if ((result.get("done") or shape[1] > 0) and poll["still"] >= 5) or poll["still"] >= 40:
                mark("answer done")
                finish(result)
            # The answer so far, each time it grows (the island writes it out
            # as it comes; its pictures come with the end). Not before its
            # photos show on the page (a moment after its first words), or
            # ~0.8s: they'd come in over the words, pushing them down.
            elif result.get("images") or time.time() - poll["begun"] > 0.8:
                partial = pending(result)
                partial["url"] = url
                text = json.dumps(partial, ensure_ascii=False, sort_keys=True)
                if text != poll["shown"]:
                    poll["shown"] = text
                    emit(partial)
        elif result.get("loaded"):
            # ~12s after load with no answer begun: none (AI Mode can take 5s
            # or more to start one).
            poll["waited"] += 1
            if poll["waited"] > 80:
                finish(result)

    def tick():
        if poll["final"] is not None or not Gtk.main_level():
            return False
        view.evaluate_javascript(script, -1, None, None, None, read)
        return True

    def on_load(view_, event):
        mark("page %s" % event.value_nick)
        if event == WebKit2.LoadEvent.COMMITTED and not poll["started"]:
            poll["started"] = True
            GLib.timeout_add(150, tick)

    def on_fail(view_, event, failing_uri, error):
        # A load cut short by the next one (Google sending the page on, to its
        # check, say) isn't a failure: the next one is read instead.
        if error.matches(WebKit2.NetworkError.quark(), WebKit2.NetworkError.CANCELLED):
            return False
        finish({"state": "error", "error": error.message})
        return True

    view.connect("load-changed", on_load)
    view.connect("load-failed", on_fail)
    view.load_uri(search_url(query, ai=True, account=account))
    def time_up():
        if poll["making"] and time.time() - T0 < TIMEOUT_MAKING:
            return True                          # making an image: keep waiting
        return finish(poll["last"])
    GLib.timeout_add_seconds(TIMEOUT, time_up)
    Gtk.main()

    result = poll["final"] or poll["last"] or {"state": "none"}
    for key in ("loaded", "length", "done", "generating"):
        result.pop(key, None)
    result["url"] = url
    if result.get("state") == "ok":
        # The cache is a nicety: if saving fails, the answer still shows.
        try:
            save_answer(query, result, light, account)
        except Exception as e:  # noqa: BLE001
            print("[cache] %s" % e, file=sys.stderr, flush=True)
            # Pictures not saved don't go out as addresses (the island shows
            # files only): left out.
            result = drop_unsaved(result)
    mark("answer sent")
    emit(result)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
