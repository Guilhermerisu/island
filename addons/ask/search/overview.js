// Reads Google's AI Mode answer off its page, as a JSON string (see
// overview.py). It leans on the page's structure and its stable markers, not
// on Google's generated class names, which change all the time:
//
//   data-subtree "aimc"          the answer
//   data-src-id                  a source card
//   data-im                      a tile of the photo carousel
//   data-pid                     a product tile
//   /maps/dir/ links             a place's card (its directions)
//   data-artifact-type "map"     a map
//   data-ignore-copy             not the answer's text (labels, buttons, rows)
//
// Result: { state: "ok" | "none", loaded, done, length,
//   blocks: [{ kind, text, rich?, cites: [{ name, href, icon }] , … }]
//     kind text | heading | item (level?, marker?) | quote | code (lang, rich)
//        | math (a formula on its own: text, rich)
//        | generated (an image Google made: src, width, height)
//        | making (where an image being made will be)
//        | table (rows, header) | image (src) | map (src, legend)
//        | products (items: title, price, store, img, href, note?)
//        | video (href, title, img, duration, details: [line])
//        | places (items: name, rating, reviews, category, info, note, img,
//                  photos, directions, site, phone, phoneLabel)
//        | site (a web result: title, site, url, snippet, href, icon,
//                sublinks: [title, snippet, href])
//        | weather (label, place, temp, low (a day's), icon, condition, feels, scene,
//                   hours: [time, rain, temp, condition, icon],
//                   days: [day, high, low, condition, icon, on], source)
//   sources: [{ site, title, snippet, href, link, icon }],
//   links: [{ title, site, url, snippet, href, icon }]   (quick web results)
//   images: [src]                                         (the photo carousel)
//   asked: what was asked for it (its message, just before it)
//   threads: [{ id, title, current }]    (the conversations Google keeps)
//   turns: how many answers the conversation holds
// }
(() => {
  // The conversation's answers so far, one "aimc" box each (a reply, a quiz's
  // "another", choices answered each add one). Read: the latest, or (see
  // overview.py's read_thread) the one `islandTurn` names.
  const boxes = [...document.querySelectorAll('[data-subtree~="aimc"]')];
  const turns = boxes.length;
  const answerRoot = typeof islandTurn === "number" && boxes[islandTurn] ? boxes[islandTurn] : boxes[turns - 1];
  // Google adds an answer's feedback buttons only once it's written (the
  // answer's: those after it, a conversation holding earlier ones).
  const answered = () => [...document.querySelectorAll("[aria-label]")].some(e => /^(Boa resposta|Resposta ruim|Good response|Bad response|Buena respuesta|Mala respuesta)$/i.test(e.getAttribute("aria-label").trim())
      && (!answerRoot || answerRoot.compareDocumentPosition(e) & Node.DOCUMENT_POSITION_FOLLOWING));
  // The conversations Google keeps for the account (its side bar's, in the
  // page even while it's shut: the latest ten), the one open marked; each
  // named by Google ("Water a Day, 1 of 300": its place in the list goes).
  const threads = [...document.querySelectorAll("[data-thread-id]")].map(b => ({
    id: b.getAttribute("data-thread-id"),
    title: (b.getAttribute("aria-label") || b.textContent || "").trim().replace(/,\s*\d+\s+\S+\s+\d+$/, ""),
    current: b.getAttribute("aria-current") === "true",
  })).filter(t => t.id && t.title);
  // What was asked for an answer, in its message just before it (after the
  // answer before): the end its buttons' labels share ("Copy <it>", "Edit
  // <it>": any language).
  // (Within the conversation's column only: the side bar's own buttons,
  // "Open sidebar" and "Close sidebar", share an end too.)
  const column = box => {
    let c = box;
    while (c.parentElement && c.parentElement !== document.body && !c.parentElement.querySelector("[data-thread-id]")) c = c.parentElement;
    return c;
  };
  const askedFor = box => {
    const before = boxes[boxes.indexOf(box) - 1], within = column(box);
    const labels = [...within.querySelectorAll("button[aria-label]")]
      .filter(b => (box.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_PRECEDING) && !boxes.some(x => x.contains(b))
        && (!before || before.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING))
      .map(b => b.getAttribute("aria-label"));
    for (let a = labels.length - 1; a > 0; a--) for (let b = a - 1; b >= 0; b--) {
      if (labels[a] === labels[b]) continue;
      let k = 0;
      while (k < labels[a].length && k < labels[b].length && labels[a][labels[a].length - 1 - k] === labels[b][labels[b].length - 1 - k]) k++;
      const shared = labels[a].slice(labels[a].length - k), cut = shared.indexOf(" ");
      if (cut >= 0 && cut < shared.length - 1 && labels[a].length - k <= 12 && labels[b].length - k <= 12) return shared.slice(cut + 1).trim();
    }
    return "";
  };
  // Google's note that it's taking longer over this one ("Thinking a bit
  // more"), set in the answer's box while it's still empty, in the page's
  // data (a browser shows it; offscreen it stays data): its last one.
  const thinking = () => {
    const box = [...document.querySelectorAll('[data-subtree~="aimc"]')].pop();
    if (!box) return "";
    const walker = document.createTreeWalker(box, NodeFilter.SHOW_COMMENT);
    let note = "";
    for (let c = walker.nextNode(); c; c = walker.nextNode()) {
      const m = c.data.match(/\[\[\[\["([^"\\]{2,80})"\]\],null,\d+\]\]/);
      if (m) note = m[1];
    }
    return note;
  };
  // Google's "Generating image…" line, shown (it's set in the steps it
  // shows while it works, outside the answer's box, as it sets out to make
  // one; hidden once it's done).
  // (Its words looked for in the page's text, then the element holding them
  // checked: a leaf, its whole text the line, shown.)
  const MAKING = /^(Gerando|Criando|Generating|Creating|Generando|Creando) imag/i;
  const makingLine = () => {
    const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let t = walk.nextNode(); t; t = walk.nextNode()) {
      const e = t.parentElement;
      if (MAKING.test(t.nodeValue.trim()) && e && !e.children.length && MAKING.test(e.textContent.trim()) && e.getBoundingClientRect().width > 0) return e;
    }
    return null;
  };
  const none = () => {
    const line = makingLine();
    return JSON.stringify({ state: answered() ? "unreadable" : "none", turns, threads, thinking: thinking(),
      generating: line ? line.textContent.trim() : "", loaded: document.readyState === "complete" });
  };

  // --- Helpers ---------------------------------------------------------------
  const abs = h => { try { return h ? new URL(h, location.href).href : "" } catch (e) { return "" } };
  // (A picture Google loads later, when it comes into view, holds a tiny
  // stand-in till then: its own address is in data-sfc-pl.)
  const deferred = i => i.hasAttribute("data-deferred") && ((i.getAttribute("data-sfc-pl") || "").match(/https:\/\/[^"\s\]]+/) || [""])[0];
  const img = i => i ? (i.getAttribute("data-src") || deferred(i) || i.currentSrc || i.src || "") : "";
  // (Google's word joiners, after formulas in a line, go: see the formulas.)
  const tidy = t => t.replace(/\u2060/g, "").replace(/\s+/g, " ").replace(/\s+([.,;:!?)])/g, "$1").replace(/\(\s+/g, "(").trim();
  const esc = t => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  const hex = c => { const m = String(c).match(/\d+(\.\d+)?/g); return m ? "#" + m.slice(0, 3).map(x => (+x).toString(16).padStart(2, "0")).join("") : "" };
  const size = i => Math.max(i.naturalWidth || 0, i.width || 0);
  const lines = el => el.innerText.split("\n").map(x => x.trim()).filter(Boolean);
  const param = (href, name) => { try { return new URL(href || "", location.href).searchParams.get(name) || "" } catch (e) { return "" } };
  const REVIEWS = /^\([\d.,]+\s?(mil|mi|[KkMm])?\)$/i;

  // --- The answer's box ------------------------------------------------------
  // The answer: its "aimc" box (see answerRoot).
  if (!answerRoot || answerRoot.innerText.trim().length <= 40) return none();
  // Google asking to sign in for this (making images needs an account): its
  // own words, for the island to show with a sign-in button.
  // (Its button has no link; it carries the label of the page's own sign-in
  // link, whatever the language.)
  const pageSignin = document.querySelector('a[href*="accounts.google.com/ServiceLogin"]');
  const label = pageSignin ? (pageSignin.getAttribute("aria-label") || pageSignin.innerText).trim() : "";
  const signin = label && [...answerRoot.querySelectorAll("a, button, [role=button]")]
    .find(b => (b.getAttribute("aria-label") || b.innerText || "").trim() === label);
  if (signin && answerRoot.innerText.length < 400) {
    // Its words: not the link's label, nor the "Answer for …" heading (marked
    // data-ignore-copy); the last line says why.
    const skip = new Set([signin.innerText.trim(), ...[...answerRoot.querySelectorAll("[data-ignore-copy]")].flatMap(lines)]);
    const say = lines(answerRoot).filter(l => !skip.has(l));
    return JSON.stringify({ state: "signin", loaded: true, message: say[say.length - 1] || "" });
  }
  // Never past its own turn: a box that also holds an earlier answer (a
  // conversation going on: another quiz, choices answered) is the
  // conversation, not this answer.
  const ownTurn = box => box.querySelectorAll('[data-subtree~="aimc"]').length <= 1;
  let panel = answerRoot;
  for (let i = 0; i < 8 && panel.parentElement && ownTurn(panel.parentElement) && !panel.querySelector("[data-src-id]"); i++) panel = panel.parentElement;
  if (!panel.querySelector("[data-src-id]")) panel = answerRoot;

  const answerDone = answered();

  // --- Sources: the cards beside or below the answer ---------------------------
  const sources = [], seenSource = new Set();
  for (const card of panel.querySelectorAll("[data-src-id]")) {
    const a = card.querySelector("a[href]");
    if (!a) continue;
    const href = abs(a.getAttribute("href"));
    if (seenSource.has(href)) continue;
    seenSource.add(href);
    const icon = img(card.querySelector("img"));
    const title = a.getAttribute("aria-label") || "";
    const text = lines(card);
    // The site's own address, when the link's ping carries it.
    let link = param(a.getAttribute("ping"), "url");
    if (!/^https?:\/\//.test(link)) link = /^https?:\/\/(?!www\.google\.)/.test(a.href) ? a.href : "";
    // The site's name: the card's first text of its own (its name sits apart
    // from the title and date beside it, though a line can run them
    // together: "WikipediaA ema…"); else its domain (the link's, or the
    // favicon address's).
    const own = [...card.querySelectorAll("*")].map(e => e.children.length ? "" : e.textContent.trim())
      .find(t => t && t !== title && !title.startsWith(t + " ") && t.length <= 40);
    const domain = (link.match(/^https?:\/\/(?:www\.)?([^/?#]+)/) || icon.match(/[?&]url=https?:\/\/(?:www\.)?([^/&]+)/) || [])[1] || "";
    let site = own || domain || (text[0] || "").replace(title, "").trim().slice(0, 28);
    sources.push({ site, title, snippet: text.filter(l => l !== text[0] && l !== title).join(" ").slice(0, 300), href, link, icon });
  }

  // --- Quick web results: link cards for a name (a brand, a site) --------------
  const QUICK = /^(Resultados rápidos da Web|Quick web results|Resultados web rápidos)/i;
  const quickBoxes = new Set([...panel.querySelectorAll('[role=heading][aria-level="4"]')]
    .filter(h => QUICK.test(h.textContent.trim())).map(h => h.parentElement));
  const links = [], seenLink = new Set();
  for (const box of quickBoxes) {
    for (const a of box.querySelectorAll("[data-fstnv] a[href], a[data-sb][href]")) {
      const card = a.closest("[data-fstnv]") ? a.closest("[data-fstnv]").parentElement : a.parentElement;
      // The site's address, when Google's link carries it in plain sight
      // (its "url" is sometimes a token of Google's instead).
      const url = ["data-sb", "ping"].map(attr => param(a.getAttribute(attr), "url")).find(u => /^https?:\/\//.test(u)) || "";
      const text = card.innerText.split("\n").map(x => x.trim()).filter(x => /[\p{L}\p{N}]/u.test(x));
      const title = a.getAttribute("aria-label") || text[0] || "";
      const shown = text.find(l => /^https?:\/\//.test(l)) || "";
      const at = text.indexOf(shown);
      const domain = (shown || url).replace(/^https?:\/\/(www\.)?/, "").split(/[/?#]/)[0];
      const site = (at > 0 && text[at - 1] !== title ? text[at - 1] : "") || domain;
      const snippet = text.filter(l => l !== title && l !== shown && l !== site).sort((x, y) => y.length - x.length)[0] || "";
      if (!title || seenLink.has(url || title)) continue;
      seenLink.add(url || title);
      links.push({ title, site, url, snippet: snippet.slice(0, 200), href: abs(a.getAttribute("href")), icon: img(card.querySelector("img")) });
    }
  }

  // --- A site's card (a name asked: "Spotify") ---------------------------------
  // A web result as Google shows it: its title's link (a link of its own,
  // labelled, over the card), named by "About this result" (which points at
  // it); the site's name and address, its title, its snippet, and its
  // sitelinks (each a link: its title, then its line).
  const siteCards = new Map();
  for (const about of panel.querySelectorAll("button[aria-describedby]")) {
    const link = document.getElementById(about.getAttribute("aria-describedby"));
    if (!link || link.tagName !== "A" || !/^https?:\/\//.test(link.getAttribute("href") || "") || !panel.contains(link)) continue;
    const card = link.parentElement;
    if (!card || !card.contains(about) || siteCards.has(card)) continue;
    // (Its name · address: the line with the "·" between them.)
    const nameLine = [...card.querySelectorAll("div")].find(d => [...d.children].length === 3 && d.children[1].textContent.trim() === "·");
    const site = nameLine ? nameLine.children[0].textContent.trim() : "";
    const url = nameLine ? nameLine.children[2].textContent.trim() : "";
    const sublinks = [...card.querySelectorAll("a[href]")].filter(a => a !== link).map(a => {
      const parts = [...a.querySelectorAll("span")].filter(x => !x.closest("[aria-hidden=true]")).map(x => x.textContent.replace(/\s+/g, " ").trim()).filter(Boolean);
      return { title: parts[0] || "", snippet: parts[1] || "", href: abs(a.getAttribute("href")) };
    }).filter(x => x.title);
    const firstSub = card.querySelector("a[href]:not([aria-label])");
    // Its title (hidden from screen readers: the link's label says it) and
    // its snippet, the two blocks after the name line, before the sitelinks.
    const between = [...card.querySelectorAll("div")].filter(d => d.childElementCount <= 1 && !d.querySelector("a, button, svg")
      && !(nameLine && (nameLine.contains(d) || d.contains(nameLine))) && !(firstSub && (firstSub.compareDocumentPosition(d) & Node.DOCUMENT_POSITION_FOLLOWING || firstSub.contains(d)))
      && d.textContent.trim()).map(d => d.textContent.replace(/\s+/g, " ").trim());
    const title = (link.getAttribute("aria-label") || between[0] || "").trim();
    const snippet = between.find(t => t !== title && !title.startsWith(t.replace(/\s*\.\.\.$/, ""))) || "";
    siteCards.set(card, { kind: "site", title, site, url, snippet, href: abs(link.getAttribute("href")), icon: "",
      sublinks, text: [title, url].filter(Boolean).join(" — ") });
  }

  // --- Places: a card each, found by its directions link or its stars ---------
  // Its card: the widest box around the link holding no other place's, never
  // past the place itself (a place's box is short and holds no list, table,
  // carousel or map: with a single place, the box with just one directions
  // link could be the whole answer). Some cards sit a dozen boxes up.
  const BIG = 'ul, ol, table, pre, [data-im], [data-src-id], [data-artifact-type="map"]';
  const placeCards = new Map();
  // A card's stars: the rating's own picture ("Rated 4.6 out of 5…"), just
  // after its figure. A card can come without any link (no directions, no
  // site): then it's found by them.
  // (A product's stars are a product tile's, read as the shelf: not a place.)
  const stars = [...panel.querySelectorAll("[role=img][aria-label]")]
    .filter(e => e.previousElementSibling && /^\d[.,]\d$/.test(e.previousElementSibling.textContent.trim())
      && !e.closest("a[data-pid], [data-ignore-copy]"));
  // The box round `mark` holding it alone (of those `others` says), the
  // place's own: as far up as that goes.
  const placeBox = (mark, others) => {
    let card = mark;
    for (let up = 0; up < 25; up++) {
      const p = card.parentElement;
      if (!p || p === panel || others(p) || p.querySelector(BIG) || p.innerText.length > 700) break;
      card = p;
    }
    return card;
  };
  const dirs = p => p.querySelectorAll('a[href*="/maps/dir/"]').length;
  for (const dir of panel.querySelectorAll('a[href*="/maps/dir/"]')) readPlace(placeBox(dir, p => dirs(p) !== 1), dir);
  // A card's top (its photo, name and stars) can sit apart from its links'
  // box (the photo's tile stops the climb above): the box holding both, its
  // only stars and directions, is the card, read whole. A card with no
  // links at all: its stars' own box.
  const starsIn = p => stars.filter(x => p.contains(x)).length;
  for (const star of stars) {
    if ([...placeCards.keys()].some(card => card.contains(star))) continue;
    let both = null;
    for (let box = star.parentElement, up = 0; box && box !== panel && up < 25; box = box.parentElement, up++) {
      if (starsIn(box) !== 1 || dirs(box) > 1 || box.innerText.length > 700) break;
      if (dirs(box) === 1) { both = box; break }
    }
    if (both) {
      for (const part of [...placeCards.keys()]) if (both.contains(part)) placeCards.delete(part);
      readPlace(both, both.querySelector('a[href*="/maps/dir/"]'));
      continue;
    }
    const card = placeBox(star, p => dirs(p) > 0 || starsIn(p) !== 1 || !!p.querySelector("a[data-pid]"));
    if (card.querySelector("img")) readPlace(card, null);
  }
  function readPlace(card, dir) {
    if (placeCards.has(card)) return;
    const anchors = [...card.querySelectorAll("a[href]")];
    const phoneLink = anchors.find(a => /^tel:/.test(a.getAttribute("href")));
    const site = anchors.find(a => a !== dir && a !== phoneLink && a.getAttribute("role") === "link");
    // Not what it says about the place: its buttons' labels (any language),
    // and a strip of short videos' lengths ("0:22") and "See all".
    const skip = new Set([dir, site, phoneLink, ...card.querySelectorAll("button, [role=button], [aria-describedby], a")].filter(Boolean)
      .map(a => (a.getAttribute("aria-label") || a.innerText || "").trim()).filter(t => t && !t.includes("\n") && t.length < 30));
    const text = lines(card).filter(x => !skip.has(x) && /[\p{L}\p{N}]/u.test(x)
      && !/^\d{1,2}:\d{2}$/.test(x) && !/^(Ver tudo|See all|Ver todo|Mostrar tudo)$/i.test(x));
    const rating = text.find(l => /^\d[.,]\d$/.test(l)) || "";
    const reviews = (text.find(l => REVIEWS.test(l)) || "").replace(/[()]/g, "");
    // After its name and rating: its kind, then status and address (short
    // lines), then Google's sentences about it (its note).
    const rest = text.filter((l, k) => k > 0 && l !== rating && !REVIEWS.test(l));
    const facts = rest.filter(l => l.length < 70), says = rest.filter(l => l.length >= 70);
    // Its pictures: a single place gets a strip of photos and short videos
    // (a video's tile shows its length).
    const photos = [];
    for (const im of card.querySelectorAll("img")) {
      const src = img(im);
      if (!src || size(im) < 60 || photos.some(x => x.src === src)) continue;
      let tile = im, duration = "";
      for (let up = 0; up < 5 && tile.parentElement && tile.parentElement !== card; up++) {
        tile = tile.parentElement;
        if (tile.querySelectorAll("img").length > 1) break;
        const m = tile.innerText.match(/\b(\d{1,2}:\d{2})\b/);
        if (m) { duration = m[1]; break }
      }
      photos.push({ src, duration });
    }
    // Its name: the card's first line, unless that's its rating. Then the
    // line just before the rating as the card shows it (a name that's a
    // link or a button is left out of `text` with the buttons' labels; the
    // actions, Directions, Website, Call, all come after the rating); last,
    // the directions link's destination ("/maps/dir//Keito+(Pub+Kei),+Av.+
    // Paulista…": up to its first comma; the name sits apart, up the page).
    let name = text[0] || "";
    if (!name || name === rating) {
      const raw = lines(card), at = rating ? raw.indexOf(rating) : -1;
      name = at > 0 ? raw[at - 1] : "";
    }
    if ((!name || name === rating) && dir) {
      const to = (dir.getAttribute("href").match(/\/maps\/dir\/+([^/?]+)/) || [])[1] || param(dir.getAttribute("href"), "destination") || "";
      try { name = decodeURIComponent(to.replace(/\+/g, " ")).split(",")[0].trim() } catch (e) { name = "" }
    }
    // A price range running into its kind ("R$ 100–200Japonesa"): apart.
    const category = (facts[0] || "").replace(/^((?:R\$|US\$|\$|€|£)\s?[\d.,]+(?:\s?[–-]\s?[\d.,]+)?)(?=\p{L})/u, "$1 · ");
    placeCards.set(card, {
      name, rating, reviews, category, note: says.join(" "),
      info: facts.slice(1).join(" · ").replace(/^(Aberto|Fechado|Open|Closed|Abierto|Cerrado)(?=\S)/, "$1 · "),
      img: img(card.querySelector("img")), photos: photos.length > 1 ? photos.slice(0, 10) : [],
      directions: dir ? abs(dir.getAttribute("href")) : "", site: site ? abs(site.getAttribute("href")) : "",
      phone: phoneLink ? phoneLink.getAttribute("href").replace(/^tel:/, "") : "", phoneLabel: phoneLink ? phoneLink.innerText.trim() : "" });
  }

  // --- Videos: a card each, found by its preview (a <video>) ------------------
  // Its card: the box round the preview holding its link out (the video's
  // page), never one holding another video. Its thumbnail, length, title,
  // and its lines under the title (views, "YouTube · channel").
  // (Its length: "7:11", or "4m" on a short one.)
  const DURATION = /^\d{1,2}(:\d{2}){1,2}$|^\d+\s?(s|m|min|h)$/i;
  const videoCards = new Map();
  for (const preview of panel.querySelectorAll("video")) {
    // Its card: Google's box round it that isn't the answer's text (marked
    // data-ignore-copy), holding this video only; else the nearest box
    // round it with a link out.
    const marked = preview.closest("[data-ignore-copy]");
    const out = a => /^https?:\/\/(?!www\.google\.)/.test(abs(a.getAttribute("href")));
    let card = marked && panel.contains(marked) && marked.querySelectorAll("video").length === 1 ? marked : null;
    if (!card) {
      card = preview;
      for (let up = 0; up < 10 && card.parentElement && card.parentElement !== panel; up++) {
        if (card.parentElement.querySelectorAll("video").length > 1) break;
        card = card.parentElement;
        if ([...card.querySelectorAll("a[href]")].some(out)) break;
      }
    }
    const outbound = [...card.querySelectorAll("a[href]")].filter(out);
    if (!outbound.length || [...videoCards.keys()].some(c => c.contains(card) || card.contains(c))) continue;
    const thumb = [...card.querySelectorAll("img")].sort((x, y) => size(y) - size(x))[0];
    // (Its lines as shown; its button's label, the screen readers', only
    // when it shows none.)
    const said = lines(card).map(l => l.replace(/\u00a0/g, " ")).filter(l => !DURATION.test(l));
    const named = card.querySelector("[role=button][aria-label]");
    const title = said[0] || (named && named.getAttribute("aria-label")) || "";
    videoCards.set(card, { href: abs(outbound[0].getAttribute("href")), title, img: thumb ? img(thumb) : "",
      duration: lines(card).find(l => DURATION.test(l)) || "",
      details: said.filter(l => l !== title && !title.startsWith(l) && l.length < 80).slice(0, 2) });
  }
  // The videos in a box the walk passes over (Google's labels and rows
  // hold them): read all the same, once.
  const videosIn = n => {
    for (const [card, video] of videoCards)
      if (!video.read && n.contains(card)) { video.read = true; push(Object.assign({ kind: "video", text: video.title, cites: [] }, video, { read: undefined })) }
  };

  // --- Reading the answer, block by block --------------------------------------
  const blocks = [];
  let cur = null;
  const tidyRich = t => t.replace(/\u2060/g, "").replace(/\s+/g, " ").replace(/\s+([.,;:!?)])/g, "$1").replace(/<(b|i|code|sup|sub)>\s*<\/\1>/g, "").trim();
  const close = () => {
    if (cur) {
      cur.text = tidy(cur.text);
      cur.rich = /<(b|i|code|sup|sub)>/.test(cur.rich) ? tidyRich(cur.rich) : "";
      if (cur.text) blocks.push(cur);
    }
    cur = null;
  };
  const open = kind => { close(); cur = { kind, text: "", rich: "", cites: [] } };
  const add = t => { if (!cur) open("text"); cur.text += t; cur.rich += esc(t) };
  const push = block => { close(); blocks.push(Object.assign({ text: "", cites: [] }, block)) };
  // Tiles (products, places) join the run of tiles just before them.
  const pushTile = (kind, item) => {
    const last = blocks[blocks.length - 1];
    if ((!cur || !cur.text.trim()) && last && last.kind === kind) { cur = null; last.items.push(item) }
    else push({ kind, items: [item] });
  };

  // A code block's text in Google's own colours: each piece in the colour the
  // page paints it (where it differs from the block's), as rich text with
  // its line breaks and spaces. "" when nothing is coloured.
  const codeColors = pre => {
    const base = hex(getComputedStyle(pre).color);
    const walker = document.createTreeWalker(pre, NodeFilter.SHOW_TEXT);
    let out = "", coloured = false;
    for (let t = walker.nextNode(); t; t = walker.nextNode()) {
      const piece = esc(t.textContent).replace(/ /g, "&nbsp;").replace(/\t/g, "&nbsp;&nbsp;&nbsp;&nbsp;").replace(/\n/g, "<br>");
      const colour = hex(getComputedStyle(t.parentElement).color);
      if (colour && colour !== base) { out += '<span style="color:' + colour + '">' + piece + "</span>"; coloured = true }
      else out += piece;
    }
    return coloured ? out.replace(/(<br>)+$/, "") : "";
  };
  // A table cell's lines as it shows them: only what's on screen (a
  // product's name can be hidden from screen readers but shown; their own
  // line, "Opens the product's dialog", hidden from the screen), without its
  // citation chips and buttons, a line per block.
  const cellLines = c => {
    const out = [""];
    const go = n => {
      if (n.nodeType === 3) { out[out.length - 1] += n.textContent; return }
      // (A formula as its text, as in the answer's words: see formulaOf.)
      if (n.nodeType === 1 && (n.localName === "math" || n.hasAttribute("data-xpm-math-type"))) { out[out.length - 1] += formulaOf(n)[0]; return }
      // (A citation chip has its site's icon; a product's name can be a
      // labelled link too.)
      // (A box with display: contents has no box of its own, so it never
      // checks visible; what's in it shows.)
      if (n.nodeType !== 1 || /^(BUTTON|SVG|STYLE|SCRIPT)$/i.test(n.tagName) || (isCite(n) && n.querySelector("img"))) return;
      const disp = getComputedStyle(n).display;
      if (disp !== "contents" && !n.checkVisibility()) return;
      const block = /^(block|flex|grid|list-item|-webkit-box|table)$/.test(disp);
      if (block) out.push("");
      for (const k of n.childNodes) go(k);
      if (block) out.push("");
    };
    for (const k of c.childNodes) go(k);
    return out.map(tidy).filter(Boolean);
  };
  // A citation chip: a labelled link that isn't a source card.
  const isCite = n => n.tagName === "A" && n.getAttribute("aria-label") && !n.closest("[data-src-id]")
    && (n.querySelector("img") || n.closest("[aria-hidden=true]") || n.getAttribute("aria-label") !== n.textContent.trim());
  const cite = a => ({ name: a.getAttribute("aria-label"), href: abs(a.getAttribute("href")), icon: img(a.querySelector("img")) });

  // A map: its picture (with the pins Google drew) and its legend. The dots
  // carry their colour's name for screen readers ("Orange") just before each
  // kind: that name is the kind's colour.
  const COLOURS = /^(red|orange|yellow|amber|green|lime|teal|cyan|blue|indigo|purple|violet|pink|magenta|brown|gr[ae]y)$/i;
  const readMap = (box, region) => {
    const labels = [];
    for (const leaf of box.querySelectorAll("*")) {
      if (leaf.children.length || region.contains(leaf)) continue;
      const label = leaf.textContent.trim();
      if (label && !/©|^(Terms|Termos|Términos)$|^\d+([.,]\d+)?\s?(km|m|mi|ft)$/i.test(label) && !labels.includes(label)) labels.push(label);
    }
    const legend = [];
    labels.forEach((label, k) => {
      if (COLOURS.test(label) && labels[k + 1] && !COLOURS.test(labels[k + 1])) return;
      legend.push({ label, colour: k > 0 && COLOURS.test(labels[k - 1]) ? labels[k - 1].toLowerCase() : "" });
    });
    // The map as a picture: the one of it all the page keeps beside its
    // tiles, at screen density (overview.py puts the tiles together, sharp,
    // as the answer's handed over).
    const pic = [...region.querySelectorAll("img")].find(i => /^(https|data):/.test(i.currentSrc || i.src || "") && size(i) >= 120)
      || region.querySelector("img");
    return { kind: "map", src: img(pic),
             label: region.getAttribute("aria-label") || "", legend };
  };

  // A formula (MathML) as text: its structure kept (powers and indices as
  // super/subscripts, roots with √, fractions in a line), never the
  // screen readers' spoken form that comes with it. Returns [plain, rich]:
  // plain in Unicode (b², √Δ, (−b ± √Δ)/(2a)), rich with <i> letters and
  // <sup>/<sub>.
  const SUP = { "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "+": "⁺", "-": "⁻", "−": "⁻", "=": "⁼", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ" };
  const SUB = { "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉", "+": "₊", "-": "₋", "−": "₋", "=": "₌", "(": "₍", ")": "₎", "a": "ₐ", "e": "ₑ", "o": "ₒ", "x": "ₓ", "i": "ᵢ", "j": "ⱼ", "n": "ₙ" };
  const script = (t, map, mark) => [...t].every(ch => map[ch]) ? [...t].map(ch => map[ch]).join("") : mark + "(" + t + ")";
  // One symbol (a letter, a number, a root, something in brackets) needs no
  // brackets around it in a line; anything more does: (−b ± √Δ)/(2a).
  const grouped = t => /^(\p{L}|[\p{N}.]+|√\S+|\(.*\))$/u.test(t) ? t : "(" + t + ")";
  const SPACED = /^[=±≠≈≤≥<>→⇒⇔⟹⟸⟺↔∴∈+−×÷⋅·]$/;
  const mathml = el => {
    const kids = n => [...n.children].filter(c => !/^annotation/.test(c.localName));
    const go = n => {
      const tag = n.localName, k = kids(n);
      if (tag === "mi") { const t = n.textContent.trim(); return [t, t.length === 1 && /\p{L}/u.test(t) ? "<i>" + esc(t) + "</i>" : esc(t)] }
      if (/^(mn|ms)$/.test(tag)) { const t = n.textContent.trim(); return [t, esc(t)] }
      // (Text keeps its spaces, as a space of its own does: Light Energy.)
      if (tag === "mtext") { const t = n.textContent.replace(/\s+/g, " "); return [t, esc(t)] }
      if (tag === "mspace") return [" ", " "];
      if (tag === "mo") {
        const t = n.textContent.trim();
        // A binary operator gets spaces, unless it opens its row (a sign).
        const spaced = SPACED.test(t) && n.previousElementSibling && !/^mo$/.test(n.previousElementSibling.localName);
        return spaced || /^[=±≠≈≤≥<>→⇒⇔⟹⟸⟺↔∴]$/.test(t) ? [" " + t + " ", " " + esc(t) + " "] : [t, esc(t)];
      }
      const parts = k.map(go);
      if (tag === "msup" && parts.length === 2) return [parts[0][0] + script(parts[1][0], SUP, "^"), parts[0][1] + "<sup>" + parts[1][1] + "</sup>"];
      if (tag === "msub" && parts.length === 2) return [parts[0][0] + script(parts[1][0], SUB, "_"), parts[0][1] + "<sub>" + parts[1][1] + "</sub>"];
      if (tag === "msubsup" && parts.length === 3) return [parts[0][0] + script(parts[1][0], SUB, "_") + script(parts[2][0], SUP, "^"),
        parts[0][1] + "<sub>" + parts[1][1] + "</sub><sup>" + parts[2][1] + "</sup>"];
      // An arrow with words over it (Google's own element, as its LaTeX's
      // \xrightarrow): see latex.
      if (tag === "xrightarrow" || tag === "xleftarrow") {
        const arrow = tag === "xrightarrow" ? "→" : "←", p = parts.map(x => x[0]).join("").trim(), r = parts.map(x => x[1]).join("").trim();
        return p ? [" " + arrow + " (" + p + ") ", " " + arrow + "<sup>" + r + "</sup> "] : [" " + arrow + " ", " " + arrow + " "];
      }
      // Over or under its base (an arrow's words, a limit's): raised or
      // lowered after it.
      if (/^(mover|munder)$/.test(tag) && parts.length === 2) return tag === "mover"
        ? [parts[0][0] + " (" + parts[1][0].trim() + ") ", parts[0][1] + "<sup>" + parts[1][1] + "</sup> "]
        : [parts[0][0] + script(parts[1][0], SUB, "_"), parts[0][1] + "<sub>" + parts[1][1] + "</sub>"];
      if (tag === "mfrac" && parts.length === 2) return [grouped(parts[0][0].trim()) + "/" + grouped(parts[1][0].trim()),
        (grouped(parts[0][0].trim()) === parts[0][0].trim() ? parts[0][1] : "(" + parts[0][1] + ")") + "/" + (grouped(parts[1][0].trim()) === parts[1][0].trim() ? parts[1][1] : "(" + parts[1][1] + ")")];
      if (tag === "msqrt") { const t = parts.map(x => x[0]).join("").trim(), r = parts.map(x => x[1]).join("").trim(); return grouped(t) === t ? ["√" + t, "√" + r] : ["√(" + t + ")", "√(" + r + ")"] }
      if (tag === "mroot" && parts.length === 2) return [script(parts[1][0], SUP, "") + "√" + grouped(parts[0][0].trim()), "<sup>" + parts[1][1] + "</sup>√" + parts[0][1]];
      return [parts.map(x => x[0]).join(""), parts.map(x => x[1]).join("")];
    };
    const [plain, rich] = go(el);
    return [plain.replace(/\s+/g, " ").trim(), rich.replace(/\s+/g, " ").trim()];
  };

  // A formula Google draws as pictures, by the LaTeX each carries (in
  // pieces: \hphantom{} at the start of all but the first), as mathml
  // above does it: [plain, rich].
  const GREEK = { alpha: "α", beta: "β", gamma: "γ", Gamma: "Γ", delta: "δ", Delta: "Δ", epsilon: "ε", varepsilon: "ε", theta: "θ", Theta: "Θ",
    lambda: "λ", Lambda: "Λ", mu: "μ", pi: "π", Pi: "Π", rho: "ρ", sigma: "σ", Sigma: "Σ", tau: "τ", phi: "φ", varphi: "φ", Phi: "Φ", omega: "ω", Omega: "Ω" };
  const SYMBOL = { pm: "±", mp: "∓", cdot: "⋅", times: "×", div: "÷", le: "≤", leq: "≤", ge: "≥", geq: "≥", ne: "≠", neq: "≠", approx: "≈",
    to: "→", rightarrow: "→", Rightarrow: "⇒", leftrightarrow: "↔", Leftrightarrow: "⇔", infty: "∞", in: "∈", ldots: "…", cdots: "⋯", circ: "∘", degree: "°",
    "{": "{", "}": "}", "%": "%", "$": "$", "&": "&", "#": "#", "_": "_" };
  const latex = src => {
    let i = 0;
    const ws = () => { while (/\s/.test(src[i] || "")) i++ };
    const val = (p, r) => ({ p, r: r === undefined ? esc(p) : r, op: false });
    const op = p => ({ p, r: esc(p), op: true });
    const join = list => {
      let p = "", r = "";
      list.forEach((t, k) => {
        // (A sign, not an operation, after an opening bracket or a comma:
        // (−2π, −1).)
        const sign = k > 0 && /[([{,]$/.test(list[k - 1].p);
        const spaced = t.op && (/^[=±∓≠≈≤≥<>→⇒↔⇔∈]$/.test(t.p) || (k > 0 && !list[k - 1].op && !sign));
        p += spaced ? " " + t.p + " " : t.p;
        r += spaced ? " " + t.r + " " : t.r;
      });
      return val(p.replace(/\s+/g, " ").trim(), r.replace(/\s+/g, " ").trim());
    };
    const arg = () => {
      ws();
      if (src[i] === "{") { i++; const t = seq("}"); i++; return t }
      return item() || val("");
    };
    const word = () => { const m = /^[A-Za-z]+|^./.exec(src.slice(i)); i += m ? m[0].length : 0; return m ? m[0] : "" };
    const item = () => {
      const c = src[i];
      if (c === "{") { i++; const t = seq("}"); i++; return t }
      if (c === "\\") {
        i++;
        const name = word();
        if (name === "frac" || name === "dfrac" || name === "tfrac") {
          const a = arg(), b = arg(), g = x => grouped(x.p) === x.p ? x.r : "(" + x.r + ")";
          return val(grouped(a.p) + "/" + grouped(b.p), g(a) + "/" + g(b));
        }
        if (name === "sqrt") {
          ws();
          let n = null;
          if (src[i] === "[") { const end = src.indexOf("]", i); n = src.slice(i + 1, end); i = end + 1 }
          const x = arg(), root = grouped(x.p) === x.p ? ["√" + x.p, "√" + x.r] : ["√(" + x.p + ")", "√(" + x.r + ")"];
          return n ? val(script(n, SUP, "") + root[0], "<sup>" + esc(n) + "</sup>" + root[1]) : val(root[0], root[1]);
        }
        if (/^(h|v)?phantom$/.test(name)) { arg(); return null }
        // An arrow with words over it (\xrightarrow{light}): the arrow,
        // its words after it, raised.
        if (name === "xrightarrow" || name === "xleftarrow") {
          ws();
          if (src[i] === "[") { const end = src.indexOf("]", i); i = end + 1 }
          const over = arg(), arrow = name === "xrightarrow" ? "→" : "←";
          return over.p ? val(" " + arrow + " (" + over.p + ") ", " " + arrow + "<sup>" + over.r + "</sup> ") : op(arrow);
        }
        // Something with a mark over it (\overset{a}{b}): b, a raised.
        if (name === "overset" || name === "stackrel") {
          const over = arg(), base = arg(), gap = /^[=±∓≠≈≤≥<>→←⇒⇔↔]$/.test(base.p) ? " " : "";
          return val(gap + base.p + script(over.p, SUP, "^") + gap, gap + base.r + "<sup>" + over.r + "</sup>" + gap);
        }
        if (/^(left|right|big|Big|bigg|Bigg)$/.test(name)) { ws(); return src[i] === "\\" ? item() : val(src[i++] === "." ? "" : src[i - 1]) }
        // Text mode (\text{Light Energy}): its words as written, spaces
        // kept; a font (\mathrm{H_2O}) is still a formula.
        if (/^(text|textbf|textit|operatorname)$/.test(name)) {
          ws();
          if (src[i] !== "{") return arg();
          let depth = 1, j = i + 1;
          for (; j < src.length && depth; j++) depth += src[j] === "{" ? 1 : src[j] === "}" ? -1 : 0;
          const words = src.slice(i + 1, j - 1).replace(/\\([{}%$&#_ ])/g, "$1").replace(/[{}]/g, "").replace(/\s+/g, " ");
          i = j;
          return val(words);
        }
        if (/^(mathrm|mathbf|mathit)$/.test(name)) { const t = arg(); return val(t.p, t.r.replace(/<\/?i>/g, "")) }
        if (GREEK[name]) return val(GREEK[name]);
        if (SYMBOL[name]) return /^[{}%$&#_∞…⋯°]$/.test(SYMBOL[name]) ? val(SYMBOL[name]) : op(SYMBOL[name]);
        if (name === "!") return null;
        if (/^[,;: ]$|^(quad|qquad)$/.test(name)) return val(" ");
        return val(name);
      }
      if (/[0-9.]/.test(c)) { const m = /^[0-9.]+/.exec(src.slice(i)); i += m[0].length; return val(m[0]) }
      if (/\p{L}/u.test(c)) { i++; return val(c, "<i>" + esc(c) + "</i>") }
      i++;
      if (c === "-") return op("−");
      if (/[=+<>]/.test(c)) return op(c);
      return val(c);
    };
    const seq = end => {
      const list = [];
      for (ws(); i < src.length && src[i] !== end; ws()) {
        if (src[i] === "^" || src[i] === "_") {
          const up = src[i++] === "^", x = arg(), last = list.pop() || val("");
          list.push(val(last.p + script(x.p, up ? SUP : SUB, up ? "^" : "_"), last.r + (up ? "<sup>" + x.r + "</sup>" : "<sub>" + x.r + "</sub>")));
          continue;
        }
        const t = item();
        if (t && (t.p || t.op)) list.push(t);
      }
      return join(list);
    };
    const all = seq(undefined);
    return [all.p, all.r];
  };
  // A formula (MathML, or pictures carrying their LaTeX), as
  // [plain, rich].
  const formulaOf = n => {
    const m = n.localName === "math" ? n : n.querySelector("math");
    return m ? mathml(m) : latex([...n.querySelectorAll("img[data-xpm-latex]")].map(i => i.getAttribute("data-xpm-latex")).join(" "));
  };

  // A formula in a line: Google puts a word joiner (U+2060) right after it.
  const joined = n => {
    for (let s = n; s && s !== panel; s = s.parentElement) {
      let x = s.nextSibling;
      while (x && !x.textContent.trim() && !x.textContent.includes("\u2060")) x = x.nextSibling;
      if (x) return x.textContent.startsWith("\u2060");
    }
    return false;
  };

  // A product tile: picture, name, price and store.
  const PRICE = /^(R\$|US\$|\$|€|£|¥|₹)\s?\d|\d\s?(€|zł|kr)$/;
  const readTile = a => {
    const text = lines(a);
    const at = text.findIndex(l => PRICE.test(l));
    return { pid: a.getAttribute("data-pid") || "", title: text[0] || "", price: at >= 0 ? text[at] : "",
      store: (at >= 0 ? text.slice(at + 1) : text.slice(1)).join(" · "), img: img(a.querySelector("img")), href: abs(a.getAttribute("href")) };
  };

  // --- Quizzes: Google's own, made a question at a time after the words -----
  // Found by their answer key; each question by its index, its options by
  // theirs, each option's own line beside it (why it's right or wrong), its
  // hint by the button that opens it. Which option is right comes from the
  // key ("1. B) …"), in any language.
  // (This answer's only: a conversation holds others, "another quiz" after
  // a quiz; never past the next answer.)
  const nextBox = boxes[boxes.indexOf(answerRoot) + 1];
  const quizRoots = new Set([...panel.querySelectorAll("[data-answer-key-container]")]
    .map(key => key.closest("[data-skip-canvas-highlight]") || key.parentElement.parentElement)
    .filter(root => answerRoot.contains(root) || root.contains(answerRoot) || ((answerRoot.compareDocumentPosition(root) & Node.DOCUMENT_POSITION_FOLLOWING)
      && !(nextBox && (nextBox.contains(root) || nextBox.compareDocumentPosition(root) & Node.DOCUMENT_POSITION_FOLLOWING)))));
  const readQuiz = root => {
    const leafText = e => e ? e.textContent.replace(/\s+/g, " ").trim() : "";
    const keyText = leafText(root.querySelector("[data-answer-key-container]"));
    const key = {};
    for (const m of keyText.matchAll(/(\d+)\.\s*([A-Z])\)/g)) key[Number(m[1]) - 1] = m[2].charCodeAt(0) - 65;
    const indices = [...new Set([...root.querySelectorAll("[data-question-index]")].map(e => Number(e.getAttribute("data-question-index"))))].sort((a, b) => a - b);
    const questions = [];
    for (const q of indices) {
      const text = leafText(root.querySelector("#qtext-" + q)).replace(/^\d+\.\s*/, "");
      const options = [...root.querySelectorAll('button[data-mcq-index][data-question-index="' + q + '"]')]
        .sort((a, b) => a.getAttribute("data-mcq-index") - b.getAttribute("data-mcq-index"))
        .map(btn => {
          const content = document.getElementById(btn.getAttribute("aria-labelledby") || "");
          const parts = content ? [...content.children] : [];
          const letter = parts.length ? leafText(parts[0]).replace(/\.$/, "") : "";
          const label = parts.length > 1 ? parts.slice(1).map(leafText).join(" ") : leafText(content);
          const holder = btn.parentElement;
          const feedback = holder ? [...holder.children].filter(c => c !== btn && !(content && c.contains(content))).map(leafText).join(" ").trim() : "";
          return { letter, text: label, feedback };
        });
      // The question's own box (its text's, up to the one holding its options).
      let box = root.querySelector("#qtext-" + q) || root;
      while (box !== root && box.parentElement && !box.querySelector('button[data-mcq-index][data-question-index="' + q + '"]')) box = box.parentElement;
      const hintButton = [...box.querySelectorAll("button[aria-controls]")].find(b => /hint/i.test(b.getAttribute("aria-controls")));
      // Its hint: the text beside its button (folded away, but there), the
      // nearest box up holding some besides the button (no styles).
      const textOf = e => [...e.querySelectorAll("*")].filter(x => !x.children.length && !/^(STYLE|SCRIPT)$/.test(x.tagName) && !x.closest("style, script, button"))
        .map(x => x.textContent.trim()).filter(Boolean).join(" ").replace(/\s+/g, " ");
      let hint = "";
      for (let up = hintButton ? hintButton.parentElement : null, i = 0; up && i < 10 && !hint; up = up.parentElement, i++) {
        if (up.querySelector("[data-mcq-index], [id^='qtext-']")) break;   // up to the question itself: too far
        hint = textOf(up);
      }
      let answer = key[q];
      if (answer === undefined) answer = options.findIndex(o => /^(Correto|Correct|Correcto|Richtig|Corretto)\b/i.test(o.feedback));
      // Only whole questions (Google writes them out a piece at a time).
      if (text && options.length >= 2 && options.every(o => o.text && o.feedback) && answer >= 0) questions.push({ text, hint, answer, options });
    }
    const counter = [...root.querySelectorAll("*")].map(e => e.children.length ? "" : leafText(e)).find(t => /^\d+\s*\/\s*\d+$/.test(t)) || "";
    const total = Number((counter.match(/\/\s*(\d+)/) || [])[1] || 0);
    const heading = root.querySelector("[role=heading], [aria-level]");
    // Being made: there, but no question whole yet.
    return { kind: "quiz", text: "", title: heading ? leafText(heading) : "", total: Math.max(total, questions.length),
             loading: !questions.length, questions };
  };

  // --- Choices: Google asking which (a colour, a style) before it goes on --
  // Its questions ([data-question]: a header, options with their radios or
  // checkboxes), and the button that sends them, under them.
  const choiceRoots = new Set([...answerRoot.querySelectorAll("[data-question]")].map(q => {
    let root = q;
    for (let up = 0; up < 6 && root.parentElement && ![...root.querySelectorAll("button")].some(b => !b.closest("[data-question]")); up++) root = root.parentElement;
    return root;
  }));
  const readChoices = root => {
    const questions = [...root.querySelectorAll("[data-question]")].map(q => ({
      text: ((q.querySelector("[data-question-header]") || {}).innerText || "").trim(),
      several: !!q.querySelector("input[type=checkbox]"),
      options: [...q.querySelectorAll("[data-question-option]")].map(o => {
        const input = o.querySelector("input");
        return (input && input.value) || o.innerText.trim();
      }).filter(Boolean)
    })).filter(q => q.options.length);
    const send = [...root.querySelectorAll("button")].filter(b => !b.closest("[data-question]")).pop();
    return { kind: "choices", text: "", questions, send: send ? send.innerText.trim() : "" };
  };

  // A finance chart (a stock's, a currency's): Google's SVG chart (axes
  // marked as regions, a polyline a line) with its period buttons (each
  // with a key: 1D, 5D, 1M…), and around it its own lines: its title, when
  // it's from, a legend, a summary table, a currency's converter. Read whole
  // (see readChart), its box found from the chart up to its buttons, the
  // table and converter beside it, and its short lines above.
  const lca = (a, b) => { const seen = new Set(); for (let x = a; x; x = x.parentElement) seen.add(x); for (let y = b; y; y = y.parentElement) if (seen.has(y)) return y; return null };
  const chartRoots = new Set([...answerRoot.querySelectorAll("svg")]
    .filter(svg => svg.querySelector("g[role=region]") && svg.querySelector("polyline") && !svg.closest("[data-ignore-copy]"))
    .map(svg => {
      let root = svg;
      while (root.parentElement && root !== answerRoot && !root.querySelector("button[key]")) root = root.parentElement;
      // (Only one near: never as far as the answer's words.)
      for (const extra of [answerRoot.querySelector("table caption"), answerRoot.querySelector("input[type=number]")]) {
        const both = extra && lca(root, extra);
        if (both && both !== answerRoot && !both.querySelector("li, p") && both.querySelectorAll("[role=heading]").length <= 1) root = both;
      }
      while (root.parentElement && root.parentElement !== answerRoot) {
        const up = root.parentElement;
        if (up.querySelector("li, p, strong, b") || up.innerText.length - root.innerText.length > 80) break;
        root = up;
      }
      return root;
    }));
  // Its parts: every line (each polyline with points, its colour, its
  // points over the chart's size, 0 to 1), the axes' labels where they
  // sit, the period buttons (the one on), the range shown, the legend, the
  // summary's rows, the converter's two sides, and its own short lines.
  const readChart = root => {
    const svg = [...root.querySelectorAll("svg")].find(x => x.querySelector("g[role=region]") && x.querySelector("polyline"));
    const box = (svg.getAttribute("viewBox") || "0 0 1 1").split(/[\s,]+/).map(Number);
    const [vx, vy, vw, vh] = box.length === 4 && box[2] > 0 && box[3] > 0 ? box : [0, 0, 1, 1];
    const seen = new Set();
    const lines = [...svg.querySelectorAll("polyline")].map(line => {
      const pts = (line.getAttribute("points") || "").trim().split(/[\s,]+/).map(Number);
      const key = pts.slice(0, 6).join(",") + pts.length;
      if (pts.length < 4 || seen.has(key)) return null;
      seen.add(key);
      const points = [];
      for (let i = 0; i + 1 < pts.length; i += 2) points.push([+((pts[i] - vx) / vw).toFixed(4), +((pts[i + 1] - vy) / vh).toFixed(4)]);
      const st = getComputedStyle(line);
      return { color: st.stroke && st.stroke !== "none" ? st.stroke : "", points };
    }).filter(Boolean);
    // (An area under a line: a filled shape in the chart.)
    const area = !!svg.querySelector("polygon, linearGradient");
    const where = (el, axis) => {
      try { const b = el.getBBox(); return axis === "x" ? +((b.x + b.width / 2 - vx) / vw).toFixed(4) : +((b.y + b.height / 2 - vy) / vh).toFixed(4) } catch (e) { return 0 }
    };
    const regions = [...svg.querySelectorAll("g[role=region]")];
    const labels = (g, axis) => g ? [...g.querySelectorAll("text")].map(t => ({ text: t.textContent.trim(), at: where(t, axis) })).filter(l => l.text) : [];
    const xRegion = regions.find(g => g.querySelector("g[role=button]")) || regions[0];
    const yRegion = regions.find(g => g !== xRegion);
    const periods = [...root.querySelectorAll("button[key]")].filter(b => b.getAttribute("key") !== "DEFAULT" && b.innerText.trim())
      .map(b => ({ key: b.getAttribute("key"), label: b.innerText.trim(), on: b.getAttribute("aria-pressed") === "true" }));
    // The range shown ("29 Oct 2026 - 27 Nov 2026"): a line of its own
    // beside the buttons, else their range button's label.
    const rangeButton = root.querySelector('button[key="DEFAULT"]');
    const rangeLine = [...root.querySelectorAll("div, span")].find(e => e.childElementCount === 0 && !e.closest("button, svg")
      && /\S\s[-–]\s\S/.test(e.textContent) && e.textContent.trim().length < 60 && /\d/.test(e.textContent));
    // (Each with its marker's shape, as drawn: a square, a square turned
    // on its corner, a round one.)
    const shapeOf = mark => {
      if (!mark) return "square";
      if (mark.tagName.toLowerCase() === "circle") return "circle";
      const turned = el => { const m = getComputedStyle(el).transform.match(/matrix\(([^,]+),\s*([^,]+)/); return m && Math.abs(parseFloat(m[2])) > 0.1 };
      const ctm = mark.getCTM && mark.getCTM();
      if ((ctm && Math.abs(ctm.b) > 0.1) || turned(mark) || turned(mark.ownerSVGElement || mark)) return "diamond";
      const w = parseFloat(mark.getAttribute("width")) || 0, rx = parseFloat(mark.getAttribute("rx")) || 0;
      return w && rx >= w / 2 ? "circle" : "square";
    };
    const legend = [...root.querySelectorAll("button[data-index]")].filter(b => b.querySelector("svg rect, svg circle"))
      .map(b => { const mark = b.querySelector("svg rect, svg circle"); return { label: b.innerText.trim(), color: getComputedStyle(mark).fill, shape: shapeOf(mark) } });
    const table = [...root.querySelectorAll("table")].find(t => t.querySelector("caption"));
    const rows = table ? [...table.querySelectorAll("tbody tr")].map(r => [...r.querySelectorAll("td")].map(c => c.innerText.trim())) : [];
    const side = input => {
      const parts = [...input.parentElement.children].filter(c => c !== input).map(c => c.innerText.trim()).filter(Boolean);
      return { symbol: parts[0] || "", name: parts[parts.length - 1] || "", value: input.value };
    };
    const inputs = [...root.querySelectorAll("input[type=number]")];
    const converter = inputs.length === 2 ? { from: side(inputs[0]), to: side(inputs[1]) } : null;
    // When it's from ("27 Nov, 18:05 BRT · Morningstar"): the line with the
    // data's disclaimer, without it.
    const noteBox = a => {
      let e = a;
      while (e.parentElement && e.parentElement !== root && e.parentElement.innerText.length < 100 && !e.parentElement.querySelector("[role=heading]")) e = e.parentElement;
      return e;
    };
    const noted = [...root.querySelectorAll("a[href*=googlefinance], a[href*=disclaimer]")].map(a => [a, noteBox(a)]);
    const note = noted.map(([a, e]) => e.innerText.replace(a.innerText, "").replace(/\s*•\s*/g, " · ")
      .replace(/^[\s·]+|[\s·]+$/g, "").replace(/\s+/g, " ").trim()).find(Boolean) || "";
    const heading = root.querySelector("[role=heading]");
    // Its own lines above the rest (a converter's "1 X is Y"): the words
    // before its first field or the chart, its title's aside.
    const lead = [];
    const stop = [inputs[0] && inputs[0].parentElement, svg, root.querySelector("button")].filter(Boolean);
    const texts = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    for (let t = texts.nextNode(); t; t = texts.nextNode()) {
      if (stop.some(x => x.compareDocumentPosition(t) & Node.DOCUMENT_POSITION_FOLLOWING)) break;
      const words = t.textContent.trim();
      if (words && !(heading && heading.contains(t)) && !noted.some(([, e]) => e.contains(t)) && t.parentElement.checkVisibility()) lead.push(words);
    }
    // Opened on a day's range (its own button on, the times across it):
    // that's 1D's, marked so.
    const rangeText = rangeLine ? rangeLine.textContent.trim() : "";
    if (!periods.some(p => p.on) && /\d{1,2}:\d{2}\s*[-–]\s*\d{1,2}:\d{2}\s*$/.test(rangeText)) {
      const day = periods.find(p => p.key === "1D");
      if (day) day.on = true;
    }
    return { kind: "chart", title: heading ? heading.innerText.trim() : "", lead, note,
             range: rangeLine ? rangeLine.textContent.trim() : rangeButton ? rangeButton.getAttribute("aria-label") || "" : "", periods, legend, lines, area,
             x: labels(xRegion, "x"), y: labels(yRegion, "y"), rows, converter,
             text: [heading ? heading.innerText.trim() : "", ...lead].filter(Boolean).join(" ") };
  };

  // A match (a sports result or fixture), as Google's card: two teams, each
  // a crest (its alt, the team's name) by the name written out, a score
  // each (or a time to come), the lines between them (where it's at, when,
  // the league), and the goals under each team. Found from two such crests
  // up, its box taking in what's its own (never the answer's words).
  const crests = [...answerRoot.querySelectorAll("img[alt]")].filter(i => {
    const alt = i.getAttribute("alt").trim();
    if (!alt || i.closest("a[aria-label], button, [data-ignore-copy]")) return false;
    for (let p = i.parentElement, k = 0; p && k < 3; p = p.parentElement, k++)
      if ([...p.querySelectorAll("div, span")].some(d => d.childElementCount === 0 && d.textContent.trim() === alt)) return true;
    return false;
  });
  const matchRoots = new Map();
  for (let i = 0; i + 1 < crests.length; i++) {
    let root = lca(crests[i], crests[i + 1]);
    if (!root || root === answerRoot || root.querySelector("li, p, strong") || root.querySelectorAll("img[alt]").length > 4) continue;
    const leaves = r => [...r.querySelectorAll("div, span")].filter(d => d.childElementCount === 0 && d.textContent.trim() && d.checkVisibility());
    if (!leaves(root).some(d => /^\d{1,3}$/.test(d.textContent.trim()) || /\d{1,2}:\d{2}/.test(d.textContent))) continue;
    while (root.parentElement && root.parentElement !== answerRoot) {
      const up = root.parentElement;
      if (up.querySelector("li, p, strong, [role=heading]") || up.innerText.length - root.innerText.length > 160) break;
      root = up;
    }
    const teams = [crests[i], crests[i + 1]].map(t => ({ name: t.getAttribute("alt").trim(), crest: img(t) }));
    const names = teams.map(t => t.name);
    const all = leaves(root);
    const scores = all.filter(d => /^\d{1,3}$/.test(d.textContent.trim()));
    const goals = all.filter(d => /\d+'/.test(d.textContent));
    // (Each goal on its team's side: by where it sits, left or right of
    // the card's middle; a team that didn't score has none.)
    const mid = root.getBoundingClientRect().left + root.getBoundingClientRect().width / 2;
    const side = g => g.getBoundingClientRect().left + g.getBoundingClientRect().width / 2 < mid ? 0 : 1;
    // (Laid out as it shows only: else by their columns, in turn.)
    const cols = [...new Set(goals.map(g => g.parentElement))];
    const sided = goals.length > 0 && new Set(goals.map(side)).size > 1 || (cols.length < 2 && goals.length > 0 && root.getBoundingClientRect().width > 0);
    matchRoots.set(root, { kind: "match", teams, scores: scores.map(d => d.textContent.trim()).slice(0, 2),
      // (A team's record, "(16-4)": under its name, by its side.)
      records: [0, 1].map(k => (all.filter(d => /^\(\d+(-\d+)+\)$/.test(d.textContent.trim()))[k] || { textContent: "" }).textContent.trim()),
      lines: all.filter(d => !names.includes(d.textContent.trim()) && !scores.includes(d) && !goals.includes(d)
        && !/^\(\d+(-\d+)+\)$/.test(d.textContent.trim())).map(d => d.textContent.trim()),
      goals: sided ? [0, 1].map(k => goals.filter(g => side(g) === k).map(g => g.textContent.trim()))
        : cols.map(c => goals.filter(g => g.parentElement === c).map(g => g.textContent.trim())),
      text: names.join(" × ") });
    i++;
  }
  // Google's weather card (an article of three sections: the conditions
  // now, the coming hours as a list, and the week's days as buttons, each
  // labelled "Mon, Cloudy, High 26°, Low 19°"), with its scene's picture
  // and its source's link. Read by that shape, in any language.
  const weatherRoots = new Map();
  for (const card of answerRoot.querySelectorAll("article")) {
    const sections = [...card.querySelectorAll("section")];
    const hourList = sections.map(s => s.querySelector("[role=list]")).find(l => l && l.querySelector("[role=listitem] img[alt]"));
    const dayButtons = [...card.querySelectorAll("button[aria-label]")].filter(b => /°/.test(b.getAttribute("aria-label")) && b.querySelector("img[alt]"));
    if (sections.length < 2 || !hourList || !dayButtons.length) continue;
    const shown = e => e.getBoundingClientRect().width > 2;
    const words = e => [...e.querySelectorAll("*")].filter(d => d.childElementCount === 0 && d.textContent.trim() && shown(d)).map(d => d.textContent.trim());
    const now = sections.find(s => !s.contains(hourList) && !dayButtons.some(b => s.contains(b))) || sections[0];
    const heads = [...now.querySelectorAll("[role=heading]")].map(words);
    // Now: "Now · São Paulo"; "23°"; "Light rain", "Feels like 25°". A day
    // picked: "Wednesday, December 2 · São Paulo"; "28°", "/20°"; "Cloudy".
    const title = heads[0] || [];
    const temps = heads.find(h => h !== title && h.length && /°$/.test(h[0])) || [];
    const said = heads.find(h => h !== title && h !== temps) || [];
    const hours = [...hourList.querySelectorAll("[role=listitem]")].map(item => {
      const w = words(item), pic = item.querySelector("img[alt]");
      return { time: w[0] || "", rain: w.find(x => /%$/.test(x)) || "", temp: [...w].reverse().find(x => /°$/.test(x)) || "",
        condition: pic ? pic.getAttribute("alt") : "", icon: img(pic) };
    }).filter(h => h.time && h.temp);
    const days = dayButtons.map(b => {
      const w = words(b), pic = b.querySelector("img[alt]"), range = w.filter(x => /°/.test(x)).map(x => x.replace(/^\//, ""));
      return { day: w[0] || "", high: range[0] || "", low: range[1] || "", condition: pic ? pic.getAttribute("alt") : "", icon: img(pic),
        on: ["aria-selected", "aria-pressed", "aria-checked"].some(a => b.getAttribute(a) === "true") };
    });
    const scene = [...card.querySelectorAll("img")].find(i => !sections.some(s => s.contains(i)) && i.getBoundingClientRect().width > 200);
    const link = [...card.querySelectorAll("a[href]")].find(a => a.innerText.trim());
    weatherRoots.set(card, { kind: "weather", label: title[0] || "", place: title[title.length - 1] || "",
      temp: temps[0] || "", low: (temps[1] || "").replace(/^\//, ""),
      icon: img(now.querySelector("img")), condition: said[0] || "", feels: said[1] || "",
      scene: scene ? img(scene) : "", hours, days,
      source: link ? { name: link.innerText.trim(), href: link.href } : null,
      text: [title.join(" "), temps.join(" "), said.join(", ")].filter(Boolean).join(" · ") });
  }
  // A graph Google draws (a function's): a sandboxed frame the page can't
  // read into. Its place kept, the island draws the function itself, its
  // formula found in the answer's words (see the graph blocks below).
  const graphFrames = [...answerRoot.querySelectorAll('iframe[src*="usercontent.goog"]')].filter(f => f.checkVisibility());
  graphFrames.forEach((f, k) => f.setAttribute("data-island-graph", String(k)));

  // A picture of the answer's named so (its alt: "Flamengo", "Flamengo
  // logo"), for a table's header (see its cells' pictures).
  const pictureNamed = name => {
    const want = String(name || "").trim().toLowerCase();
    if (!want) return "";
    const pic = [...answerRoot.querySelectorAll("img[alt]")].find(i => {
      const alt = i.getAttribute("alt").trim().toLowerCase().replace(/\s+(logo|crest|escudo|bras[aã]o)$/, "");
      return alt === want && !i.closest("a[aria-label], button") && img(i);
    });
    return pic ? img(pic) : "";
  };

  // Pictures shown in the answer where they are (a picture, a row of them:
  // see the walk), kept out of the carousel on top.
  const placed = new Set();
  // A box of big pictures and next to no words (a list item that's a row
  // of players' photos): its pictures, else none.
  const galleryPictures = n => {
    // (Two at least, or no row: looked for before its words are.)
    if (!(n instanceof HTMLElement) || n.getElementsByTagName("img").length < 2 || n === answerRoot || n.querySelector("li, p, table, [role=heading]") || n.innerText.trim().length > 40) return [];
    return [...n.querySelectorAll("img")].filter(i => !i.closest('[data-src-id], [data-ignore-copy], a[aria-label], a[data-pid], [data-artifact-type="map"], [id^="aim-img-"], [data-im]')
      && (i.naturalWidth >= 120 || i.getBoundingClientRect().width >= 80) && img(i));
  };

  const pushQuiz = root => { const quiz = readQuiz(root); if (quiz.loading || quiz.questions.length) push(quiz) };
  // Before a quiz is there at all, Google marks the box it's making it in
  // busy (its "Loading quiz…" line in it, no words of the answer): a quiz
  // in the making. Only then: the mark can stay once the quiz is in.
  // A map loads in the same kind of busy box (its skeleton grid in it): not
  // a quiz, and still not once it's failed ("Something went wrong" left in
  // it), so the page remembers the boxes it has seen a map in.
  const mapBoxes = window.__islandMapBoxes || (window.__islandMapBoxes = new WeakSet());
  for (const grid of panel.querySelectorAll("[data-map-skeleton-grid]")) { const box = grid.closest('[aria-busy]'); if (box) mapBoxes.add(box) }
  // (A graph's frame has a busy box beside it, or around it: not a quiz;
  // nor, before its frame's in, an empty one: a quiz's says it's loading.)
  const byGraph = box => !!(box.parentElement && box.parentElement.querySelector('iframe[src*="usercontent.goog"]'));
  // An empty one, shown and a graph's height, with no map in it: a graph
  // Google's still drawing (its frame comes in last, sometimes after its
  // words are done): its place held, the island drawing it from the
  // formula meanwhile (see the graphs' formulas below).
  const pushMaking = box => {
    if (quizRoots.size || mapBoxes.has(box) || byGraph(box) || box.querySelector('[data-artifact-type="map"], [id^="aim-img-"]') || box.closest('[id^="aim-img-"]')) return;
    if (box.textContent.trim()) push({ kind: "quiz", text: "", title: "", total: 0, loading: true, questions: [] });
    else if (box.checkVisibility() && box.getBoundingClientRect().height > 200) push({ kind: "graph", loading: true });
  };
  // A box skipped whole (buttons' labels, hidden ones) can hold a quiz.
  const quizzesIn = n => {
    for (const root of quizRoots) if (root !== n && n.contains(root)) pushQuiz(root);
    for (const box of n.querySelectorAll('[aria-busy="true"]')) if (![...quizRoots].some(r => r.contains(box))) pushMaking(box);
  };
  const walk = n => {
    if (n.nodeType === 3) { add(n.textContent); return }
    if (n.nodeType !== 1 || quickBoxes.has(n)) return;
    if (quizRoots.has(n)) { pushQuiz(n); return }
    if (choiceRoots.has(n)) { const choices = readChoices(n); if (choices.questions.length) push(choices); return }
    if (chartRoots.has(n)) { push(readChart(n)); return }
    if (matchRoots.has(n)) { push(matchRoots.get(n)); return }
    if (weatherRoots.has(n)) { push(weatherRoots.get(n)); return }
    if (siteCards.has(n)) { push(siteCards.get(n)); return }
    // A row of pictures in the answer's words (a list's players, say):
    // a carousel of its own, there.
    const row = galleryPictures(n);
    if (row.length >= 2) { row.forEach(i => placed.add(i)); push({ kind: "photos", photos: row.map(img) }); return }
    if (n.tagName === "IFRAME" && n.hasAttribute("data-island-graph")) {
      const r = n.getBoundingClientRect();
      push({ kind: "graph", graph: +n.getAttribute("data-island-graph"), w: Math.round(r.width), h: Math.round(r.height) });
      return;
    }
    // The page's own status lines (loading, progress, live notes): not the
    // answer ("Loading quiz…" can show a moment before or after its box is
    // marked busy).
    if (n.matches("[role=status], [role=progressbar], [aria-live]:not([aria-live=off])")) return;
    // Beside a quiz in its own box: Google's lines about making it.
    if ([...quizRoots].some(r => r.parentElement && r.parentElement.contains(n) && !r.contains(n) && !n.contains(r) && n.textContent.length < 120)) return;
    // (A graph's busy box: read as ever, its frame in it or beside it.)
    if (n.getAttribute("aria-busy") === "true" && ![...quizRoots].some(r => r.contains(n)) && !n.querySelector('iframe[src*="usercontent.goog"]')) { pushMaking(n); if (!byGraph(n)) return }
    if (/^(SCRIPT|STYLE|BUTTON|TEXTAREA|SVG)$/i.test(n.tagName) || n.hasAttribute("data-src-id")) return;
    // Dialogs (save to Drive, feedback) aren't the answer.
    if (n.matches("[role=dialog], [role=alertdialog], [aria-modal=true], dialog, g-dialog")) return;
    if (n.matches('[data-artifact-type="map"]') || (n.matches('[data-subtree~="aimm"]') && n.querySelector('[data-artifact-type="map"]'))) {
      push(readMap(n, n.matches('[data-artifact-type="map"]') ? n : n.querySelector('[data-artifact-type="map"]')));
      return;
    }
    if (placeCards.has(n)) { pushTile("places", placeCards.get(n)); return }
    if (videoCards.has(n)) { videosIn(n); return }
    // A file Google made for the request (a CSV, a PDF, a document): a link
    // to it on Google's user-content host, its name then its type as lines.
    if (n.tagName === "A" && /^https:\/\/[^/]+\.usercontent\.google\.com\//.test(abs(n.getAttribute("href"))) && !n.querySelector("img")) {
      const parts = lines(n);
      push({ kind: "file", href: abs(n.getAttribute("href")), title: parts[0] || "",
             type: parts.length > 1 ? parts[parts.length - 1].toLowerCase() : "" });
      return;
    }
    // Google's link to its help about its AI answers ("Learn more about AI
    // Mode"): its line is Google's note about them, not the answer.
    if (n.matches('a[href*="ai_overviews"], a[href*="support.google.com/websearch"]')) { if (cur) cur.note = true; return }
    if (isCite(n)) { if (cur) cur.cites.push(cite(n)); return }
    // A link in the words (a name Google links to its search, a site): its
    // words as ever, and the link kept beside them, for a copy (as
    // Google's own Copy puts it: "Rome (https://…)").
    if (n.tagName === "A" && n.getAttribute("href") && !n.matches("a[data-pid]") && !n.querySelector("img, li, p, div, table")
        && n.textContent.trim().length < 120) {
      n.childNodes.forEach(walk);
      if (cur) (cur.links = cur.links || []).push({ text: tidy(n.textContent), href: abs(n.getAttribute("href")) });
      return;
    }
    // aria-hidden marks citation chips, but also answer text waiting for its
    // reveal animation (which never runs offscreen): only small boxes are chips.
    if (n.getAttribute("aria-hidden") === "true" && !n.querySelector("li, pre, p, [role=heading]") && n.textContent.trim().length < 80) {
      n.querySelectorAll("a[aria-label]").forEach(walk);
      return;
    }
    const disp = getComputedStyle(n).display;
    // display: contents boxes read as invisible to checkVisibility; their children show.
    if (disp === "none" || (disp !== "contents" && !n.checkVisibility())) { quizzesIn(n); return }
    // A shopping carousel: real products only (an id, a name, and a price or
    // a picture; Google marks empty links this way too).
    const tiles = (n.matches("a[data-pid]") ? [n] : n.hasAttribute("data-ignore-copy") ? [...n.querySelectorAll("a[data-pid]")] : [])
      .map(readTile).filter(t => t.pid && t.title && (t.price || t.img));
    if (tiles.length) {
      for (const tile of tiles) {
        const last = blocks[blocks.length - 1];
        if ((!cur || !cur.text.trim()) && last && last.kind === "products" && last.items.some(x => x.pid === tile.pid)) continue;
        pushTile("products", tile);
      }
      return;
    }
    if (n.hasAttribute("data-ignore-copy")) { quizzesIn(n); videosIn(n); return } // labels, buttons, rows
    // A code card: language label, the code, and a disclaimer.
    // Code Google keeps folded away (the code it ran to make a file),
    // behind its "Show code": a small box with that button showing and the
    // code hidden in it. Read folded (the island has its own button).
    const hidden = n.tagName === "PRE" ? [] : [...n.querySelectorAll("pre")];
    // (Little showing in it: the button's box, not the answer around it.)
    if (hidden.length === 1 && !hidden[0].checkVisibility() && n.innerText.trim().length < 60) {
      const buttons = [...n.querySelectorAll("button")];
      const show = buttons.find(b => b.checkVisibility() && b.innerText.trim());
      if (show) {
        const pre = hidden[0];
        // (Its hidden card: the code's widest box without the button.)
        let card = pre;
        while (card.parentElement && card.parentElement !== n && !card.parentElement.contains(show)) card = card.parentElement;
        const extra = card.textContent.replace(pre.textContent, "").split(/\n|\s{2,}/).map(x => x.trim()).filter(Boolean);
        push({ kind: "code", folded: true,
               lang: extra.find(x => /^[\w+#./-]{1,15}$/.test(x) && /\w/.test(x)) || "",
               text: pre.textContent.replace(/\n+$/, ""), rich: codeColors(pre) });
        return;
      }
    }
    // (Only code that shows: folded code is read above.)
    const pres = n.tagName === "PRE" ? [n] : [...n.querySelectorAll("pre")].filter(p => p.checkVisibility());
    if (pres.length === 1 && !n.querySelector("li, [role=heading]")) {
      const pre = pres[0];
      const extra = n.innerText.replace(pre.innerText, "").split("\n").map(x => x.trim()).filter(Boolean);
      if (n === pre || extra.join(" ").length < 70) {
        push({ kind: "code", lang: extra.find(x => /^[\w+#./-]{1,15}$/.test(x) && /\w/.test(x)) || "",
          text: pre.textContent.replace(/\n+$/, ""), rich: codeColors(pre) });
        return;
      }
    }
    // An image Google made for the request: its box (id "aim-img-…"), with
    // the picture at full size embedded in the page.
    // While it's being made, a "making" block holds its place.
    if (/^aim-img-/.test(n.id || "")) {
      const pic = [...n.querySelectorAll("img")].find(i => i.naturalWidth > 0 && i.checkVisibility());
      // (Its original file, when the page links it too: it can beat the
      // embedded copy, which is recompressed.)
      const linked = [...n.querySelectorAll("img")].map(img).find(u => /^https:\/\//.test(u)) || "";
      if (pic) push({ kind: "generated", src: img(pic), original: linked, width: pic.naturalWidth, height: pic.naturalHeight });
      else push({ kind: "making" });
      return;
    }
    // A picture in the answer (a chart, a diagram): not the carousel's, a
    // source's or a chip's.
    if (n.tagName === "IMG") {
      if (!n.closest("[data-im], [data-src-id], a[aria-label]") && size(n) >= 120 && img(n)) { placed.add(n); push({ kind: "image", src: img(n), w: n.naturalWidth || n.width, h: n.naturalHeight || n.height }) }
      return;
    }
    // A table: its rows of cells (the header first, when it has one).
    if (n.tagName === "TABLE" || n.getAttribute("role") === "table" || n.getAttribute("role") === "grid") {
      // A cell's own small picture (a forecast's weather, say: its alt is
      // its words), beside its words; none a citation's.
      // (Small as it shows: its file can be a larger one.)
      const cellIcon = c => {
        const i = [...c.querySelectorAll("img")].find(x => !x.closest("a[aria-label], button") && !(x.getBoundingClientRect().width > 64));
        return i ? img(i) : "";
      };
      // Each row's cells (its words, its picture), the empty rows left out.
      const cells = [...n.querySelectorAll("tr, [role=row]")]
        .map(r => [...r.querySelectorAll("th, td, [role=cell], [role=columnheader], [role=rowheader], [role=gridcell]")]
          .filter(c => c.closest("tr, [role=row]") === r))
        .filter(r => r.some(c => cellLines(c).length));
      let rows = cells.map(r => r.map(cellLines));
      let icons = cells.map(r => r.map(cellIcon));
      // A comparison's cells each topped with their row's name ("Price",
      // then the value): the name, once, as the row's first cell (the
      // header's first left empty).
      const named = r => r.length > 1 && r.every(c => c.length > 1 && c[0] === r[0][0]);
      if (rows.some(named)) {
        icons = icons.map(r => ["", ...r]);
        rows = rows.map(r => named(r) ? [[r[0][0]], ...r.map(c => c.slice(1))] : [[], ...r]);
      }
      rows = rows.map(r => r.map(c => c.join(" · ")));
      // Its names (the header's, the first column's) with a picture of
      // their own in the answer (teams, the match card's crests): that
      // picture, reused (Google gives the table one team's crest, or
      // none). Some still without one: none for any of them, never one
      // team with and the other without.
      if (rows.length) {
        const head = icons[0].map((src, k) => src || pictureNamed(rows[0][k]));
        const named = head.slice(1).filter((src, k) => rows[0][k + 1]);
        icons[0] = named.length && named.every(Boolean) ? head : head.map(() => "");
        const first = rows.slice(1).map((r, k) => icons[k + 1][0] || pictureNamed(r[0]));
        const all = first.length && first.every(Boolean);
        rows.slice(1).forEach((r, k) => { icons[k + 1][0] = all ? first[k] : "" });
      }
      const iconed = icons.some(r => r.some(Boolean));
      if (rows.length) push({ kind: "table", rows, icons: iconed ? icons : [], header: !!n.querySelector("th, [role=columnheader]"),
        text: rows.map(r => r.join(" | ")).join("\n"), cites: [...n.querySelectorAll("a[aria-label]")].filter(isCite).map(cite) });
      else close();
      return;
    }
    // A formula: a block one (data-xpm-math-type "block", on a line of its
    // own) is its own block, one in a line (an inline one, or a block one
    // with Google's word joiner after it) joins the text. In MathML, or
    // drawn as pictures carrying their LaTeX.
    if (n.localName === "math" || n.hasAttribute("data-xpm-math-type")) {
      const [plain, rich] = formulaOf(n);
      if (!plain) return;
      if (n.getAttribute("data-xpm-math-type") === "block" && !joined(n)) push({ kind: "math", text: plain, rich });
      else { if (!cur) open("text"); cur.text += plain; cur.rich += rich }
      return;
    }
    // Bold, italics and inline code, kept in the rich text.
    if ((/^(STRONG|B|EM|I)$/.test(n.tagName) || n.tagName === "CODE" && !n.closest("pre")) && !n.querySelector("li, p, div, ul, ol, table, pre")) {
      const tag = /^(STRONG|B)$/.test(n.tagName) ? "b" : n.tagName === "CODE" ? "code" : "i";
      if (!cur) open("text");
      cur.rich += "<" + tag + ">";
      n.childNodes.forEach(walk);
      if (cur) cur.rich += "</" + tag + ">";
      return;
    }
    // A highlight, without the screen reader's "[start/end of highlight]".
    if (n.tagName === "MARK") {
      for (const c of n.childNodes) if (!(c.nodeType === 1 && /^\[.*\]$/.test(c.textContent.trim()))) walk(c);
      return;
    }
    const kind = n.getAttribute("role") === "heading" || /^H\d$/.test(n.tagName) ? "heading"
      : n.tagName === "LI" ? "item" : n.tagName === "BLOCKQUOTE" ? "quote" : null;
    const block = kind || /^(block|flex|grid|list-item|table|flow-root)$/.test(disp);
    if (kind) open(kind); else if (block) close();
    if (kind === "item") {
      // Its depth in nested lists, and its number in a numbered one.
      const list = n.parentElement;
      let level = 0;
      for (let a = list && list.parentElement; a && a !== panel; a = a.parentElement) if (/^(UL|OL)$/.test(a.tagName)) level++;
      cur.level = level;
      if (list && list.tagName === "OL") {
        const items = [...list.children].filter(c => c.tagName === "LI");
        cur.marker = ((parseInt(list.getAttribute("start"), 10) || 1) + items.indexOf(n)) + ".";
      }
    }
    n.childNodes.forEach(walk);
    if (block) close();
  };
  panel.childNodes.forEach(walk);
  close();

  // --- Tidying up --------------------------------------------------------------
  // Tiles Google interleaves with a line about each (tile, its line, tile…):
  // one carousel, each line as its tile's note.
  const noteOn = (b, text) => { const it = b.items[b.items.length - 1]; it.note = it.note ? it.note + " " + text : text };
  const key = x => x.pid || x.href || x.directions;
  for (let k = 0; k < blocks.length; k++) {
    const b = blocks[k];
    if (b.kind !== "products" && b.kind !== "places") continue;
    for (;;) {
      const next = blocks[k + 1], after = blocks[k + 2];
      if (next && next.kind === "text" && after && after.kind === b.kind) {
        noteOn(b, next.text);
        blocks.splice(k + 1, 1);
      } else if (next && next.kind === b.kind) {
        for (const item of next.items) if (!b.items.some(x => key(x) === key(item))) b.items.push(item);
        blocks.splice(k + 1, 1);
      } else if (next && next.kind === "text" && b.items.length > 1 && !(next.cites || []).length && !/[:?]\s*$/.test(next.text)
        && b.items.slice(0, -1).every(x => x.note) && !b.items[b.items.length - 1].note) {
        noteOn(b, next.text);                                                 // the last tile's line
        blocks.splice(k + 1, 1);
      } else break;
    }
  }

  const isText = b => b && b.kind === "text";
  // The map's credits, and Google's "AI can make mistakes" notes (they carry
  // a link, which would read as a source further down).
  const CREDITS = /^(Map data|Dados do mapa|Datos del mapa|Kartendaten).*©|^©\s?\d{4}|^(Terms|Termos|Términos)$/i;
  const DISCLAIMER = /^(As imagens geradas (com|por) IA|AI-generated images|Las imágenes generadas (con|por) IA|(A|As respostas da) IA (pode|podem) (cometer|conter) erros|AI (responses )?(may|can) (include|contain|make) mistakes|(La IA|Las respuestas de (la )?IA) (puede|pueden) (cometer|contener) errores)/i;
  for (let k = blocks.length - 1; k >= 0; k--) if (isText(blocks[k]) && (blocks[k].note || CREDITS.test(blocks[k].text) || DISCLAIMER.test(blocks[k].text))) blocks.splice(k, 1);
  // Trailing UI words ("Ask about", "+5", "Show more").
  while (isText(blocks[blocks.length - 1]) && blocks[blocks.length - 1].text.length < 30 && !/[.!?:)]$/.test(blocks[blocks.length - 1].text)) blocks.pop();

  // (Code Google folded away comes after its last words: set aside while
  // they're tidied, back at the end after.)
  const folded = blocks.filter(b => b.kind === "code" && b.folded);
  for (let k = blocks.length - 1; k >= 0; k--) if (blocks[k].kind === "code" && blocks[k].folded) blocks.splice(k, 1);
  // (Google's invitations to go on, its offers and questions at the end,
  // stay: the island answers them, in the same conversation.)
  blocks.push(...folded);

  const answer = blocks.filter(b => !/^(text|heading|item|quote|math)$/.test(b.kind) || b.kind === "math" || (b.text.length > 1 && !/^\+\d+$/.test(b.text)));

  // --- The photo carousel ------------------------------------------------------
  // AI Mode's carousel on top (tiles marked data-im, pictures embedded in the
  // page). Without one, other big pictures in the answer: never a source's,
  // chip's, product's, place's, the map's or a weather card's, which show on
  // their own.
  let pictures = [...panel.querySelectorAll("[data-im] img")];
  if (!pictures.length) pictures = [...panel.querySelectorAll("img")]
    .filter(i => !placed.has(i) && !i.closest('[data-src-id], [data-ignore-copy], a[aria-label], a[data-pid], [data-artifact-type="map"], [id^="aim-img-"]')
      && ![...placeCards.keys(), ...weatherRoots.keys()].some(card => card.contains(i)));
  // Loaded ones only, by their own size (a tile shows a tiny blurred stand-in
  // at full size while its photo loads).
  const images = [...new Set(pictures.filter(i => (i.naturalWidth || 0) >= 120).map(img).filter(Boolean))].slice(0, 10);
  // How many photos the carousel will have, for the island to hold their
  // places from the start: Google sets out the carousel's tiles empty
  // (presized) with the answer's words, its photos going in a moment later.
  const presized = [...panel.querySelectorAll("[data-is-server-presized-tile]")]
    .filter(t => !t.querySelector("a[data-pid], a[href*='/maps/dir/']") && !t.closest('[data-artifact-type="map"]'));
  const imageSlots = Math.min(10, Math.max(images.length, panel.querySelectorAll("[data-im]").length, presized.length));

  // Each graph's function: the first "y = …" or "f(x) = …" in the
  // answer's words (its formulas read as text), else in what was asked.
  const graphs = blocks.filter(b => b.kind === "graph");
  if (graphs.length) {
    const said = blocks.map(b => b.text || "").join("\n").replace(/\u2060/g, "");
    // (After its "=", only what a formula is made of: numbers, x, signs,
    // powers, brackets, constants and functions; the words after it left.)
    const piece = /^\s*(?:\d+(?:[.,]\d+)?|x|[²³⁴⁵⁶⁷⁸⁹¹⁰⁻]+|[-+−–*/·×^()√π|]|sen|sin|cos|tan|tg|log|ln|sqrt|abs|pi|e(?![a-zà-ú]))/i;
    const found = [...said.matchAll(/(?:^|[^\w])(y|f\s*\(\s*x\s*\))\s*=/gi)].map(m => {
      let rest = said.slice(m.index + m[0].length), formula = "";
      for (let t = piece.exec(rest); t; t = piece.exec(rest)) { formula += t[0]; rest = rest.slice(t[0].length) }
      return /x/i.test(formula) ? formula.trim() : "";
    }).filter(Boolean);
    graphs.forEach((g, i) => { g.formula = found[i] || found[0] || "" });
  }

  // Google's own failure ("Something went wrong and an AI response wasn't
  // generated"): the answer a single short line in italics, nothing else.
  // (Only once Google's done: a line in italics can start an answer.)
  const failure = answerDone && blocks.length === 1 && blocks[0].kind === "text" && !(blocks[0].cites || []).length
    && /^<i>[^<]{8,140}<\/i>$/.test((blocks[0].rich || "").trim()) ? blocks[0].text.trim() : "";
  if (failure) return JSON.stringify({ state: "failed", message: failure, turns, threads, url: location.href });

  // An image being made: its box without a picture yet, or Google's
  // "Generating image…" line (see makingLine).
  const making = [...panel.querySelectorAll('[id^="aim-img-"]')].some(box => ![...box.querySelectorAll("img")].some(i => i.naturalWidth > 0));
  const line = makingLine();
  return JSON.stringify({
    generating: making || !!line ? (line ? line.textContent.trim() : "…") : "",
    state: answer.length ? "ok" : answerDone ? "unreadable" : "none",
    turns,
    asked: askedFor(answerRoot),
    threads,
    loaded: document.readyState === "complete",
    // Google adds the answer's feedback buttons only once it's written.
    done: answerDone,
    length: answer.reduce((n, b) => n + b.text.length, 0),
    blocks: answer,
    sources,
    links: links.slice(0, 2),
    images,
    imageSlots,
  });
})()
