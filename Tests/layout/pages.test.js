// Every logged-in screen in Tests/fixtures/pages/, loaded with hush.js as the
// app runs it (native mode, the fixed settings: Reels, Explore and suggestions
// hidden, Stories shown, a friend's reel plays once), at iPhone SE and Pro Max.
// For each screen:
//  - no link to the Reels feed, a profile's Reels tab, Explore or Explore people
//    is visible;
//  - Instagram's bottom bar is hidden (the app draws its own), and on the feed
//    its header row is hidden while its + and heart keep real boxes (the Hush
//    bar's + and heart tap them);
//  - what the screen is for stays visible (DMs and what friends share, the
//    profile grid, Follow Back, the search box, the post);
//  - the screen starts at the top, with no gap under the Hush bar;
//  - no console errors.
// The fixtures are hand-built with made-up names; see Tests/fixtures/README.md
// for which parts match the real site and which are guesses.
//
//   BROWSER=chromium node --test Tests/layout/pages.test.js
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const FIXTURES = path.join(__dirname, "../fixtures/pages");
const ENGINE = process.env.BROWSER || "webkit";
const TOP_SLACK = 16; // px; the gaps reported so far were 40-130px

const DEVICES = [
  { id: "se", width: 375, height: 667 },
  { id: "promax", width: 430, height: 932 },
];

const fx = (name) => `[data-fixture="${name}"]`;
// first: what must sit at y=0 (empty: nothing at all may be painted, the
// feed is Instagram's empty page). visible / hidden: data-fixture names (or CSS
// selectors starting with # or [). feedHeader: Instagram's feed header with +
// and heart is on this page. bar: Instagram's bottom bar is on this page.
const SCREENS = [
  { id: "home-feed", url: "/", first: fx("stories-tray"), feedHeader: true, bar: true, noReelPosts: true,
    visible: ["stories-tray", "story-own", "story-pal", "post-1", "post-2", "post-3"],
    hidden: ["suggested-carousel", "post-suggested", "post-reel"] },
  // Feeds left empty by hiding: Instagram's own empty page, ready once settled.
  { id: "feed-suggested-strip", url: "/", empty: true, waitFor: "html.__ih-ready", feedHeader: true, bar: true,
    hidden: ["strip", "rows"] },
  { id: "feed-following-empty", url: "/?variant=following", empty: true, waitFor: "html.__ih-ready", feedHeader: true, bar: true,
    hidden: ["rows"] },
  { id: "notifications", url: "/notifications/", first: fx("top-bar"), bar: true,
    visible: ["act-like", "act-follow-back", "follow-back-btn", "act-mention", "act-following", "act-follow-back-2"],
    hidden: ["suggestions", "see-all"] },
  { id: "dm-inbox", url: "/direct/inbox/", first: fx("top-bar"), bar: true,
    visible: ["new-message", "notes", "thread-pal", "thread-sam", "thread-kit", "thread-group", "thread-lou", "thread-dot"],
    gone: ["notif-dialog"] },
  { id: "dm-chat", url: "/direct/t/340282366841700001/", first: fx("chat-header"),
    visible: ["chat-header", "msg-text", "shared-reel", "shared-post", "shared-story", "shared-reel-single", "msg-mine", "composer"] },
  // Your own profile (tony, 19 Dec, Profile v2): Instagram's top row (gear,
  // name, +) goes; the profile starts right under the Hush bar.
  { id: "profile-own", url: "/tester/", first: fx("profile-header"), bar: true,
    visible: ["profile-header", "counts", "highlights", "tab-posts", "tab-tagged", "grid"],
    hidden: ["tab-profile-reels", "top-bar"] },
  { id: "profile-other", url: "/sam/", first: fx("top-bar"), bar: true,
    visible: ["profile-header", "profile-actions", "message-btn", "tab-posts", "tab-tagged", "grid"],
    hidden: ["tab-profile-reels", "profile-suggested", "use-app-banner"] },
  { id: "search", url: "/explore/search/", first: fx("search-bar"), bar: true,
    visible: ["search-box", "recent-sam", "recent-pal"] },
  { id: "post-detail", url: "/p/Fx2bbb/", first: fx("top-bar"), bar: true,
    visible: ["post-main", "more-posts"] },
];
const sel = (s) => (/^[#[]/.test(s) ? s : fx(s));

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function open(screen, dev) {
  const html = fs.readFileSync(path.join(FIXTURES, screen.id + ".html"), "utf8");
  const ctx = await browser.newContext({ viewport: { width: dev.width, height: dev.height }, colorScheme: "dark" });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  // The app's prelude: default settings, native bars.
  await page.addInitScript("window.__instahush = {}; window.__instahushNative = true;");
  // Instagram closes its dialogs on Not Now; the static fixture can't.
  await page.addInitScript(() => document.addEventListener("click", (e) => {
    const d = e.target.closest && e.target.closest("[role=dialog]");
    if (d && /^not now$/i.test(e.target.textContent.trim())) d.remove();
  }, true));
  await page.addInitScript(SRC);
  const errors = [];
  page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
  page.on("pageerror", (e) => errors.push(String(e)));
  await page.goto("https://www.instagram.com" + screen.url, { waitUntil: "domcontentloaded" });
  if (screen.waitFor) await page.waitForSelector(screen.waitFor, { timeout: 5000, state: "attached" });
  await page.waitForTimeout(400);
  // Let a few scans run, including ones after the page changes.
  for (let k = 0; k < 2; k++) {
    await page.evaluate(() => document.body.appendChild(document.createElement("i")));
    await page.waitForTimeout(150);
  }
  return { ctx, page, errors };
}

// Runs in the page.
function state(args) {
  const { visible, hidden, gone, first } = args;
  const hiddenBy = (el) => {
    for (let x = el; x && x.nodeType === 1; x = x.parentElement) {
      const cs = getComputedStyle(x);
      if (cs.display === "none" || Number(cs.opacity) === 0) return true;
    }
    return getComputedStyle(el).visibility !== "visible";
  };
  const shown = (el) => {
    if (!el || hiddenBy(el)) return false;
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  };
  const q = (s) => document.querySelector(s);
  const vis = {}, hid = {}, gn = {};
  for (const s of visible) vis[s] = shown(q(s));
  for (const s of hidden) hid[s] = !q(s) || !shown(q(s));
  for (const s of gone) gn[s] = !q(s);

  // Links to hidden pages that are still on screen.
  const BLOCKED = [/^\/reels\/?$/, /^\/reels\//, /^\/[^/]+\/reels\/?$/, /^\/explore\/?$/, /^\/explore\/people/];
  const badLinks = [...document.querySelectorAll("a[href]")].filter((a) => {
    const p = new URL(a.getAttribute("href"), location.href).pathname;
    return BLOCKED.some((re) => re.test(p)) && shown(a);
  }).map((a) => a.getAttribute("href"));
  const reelPosts = [...document.querySelectorAll("article")].filter((a) => a.querySelector('a[href^="/reel/"]') && shown(a)).length;

  // Topmost painted thing: images, icons, inputs, text, boxes with a background.
  let top = Infinity, topWhat = "nothing";
  const consider = (t, what) => { if (t < top) { top = t; topWhat = what; } };
  for (const el of document.body.querySelectorAll("img, svg, video, input, button, textarea")) {
    if (el.parentElement && el.parentElement.closest("svg")) continue;
    if (!shown(el)) continue;
    const r = el.getBoundingClientRect();
    if (r.bottom > 0) consider(Math.max(r.top, 0), el.tagName.toLowerCase());
  }
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  for (let n; (n = walker.nextNode());) {
    const el = n.parentElement;
    if (!n.textContent.trim() || !el || el.closest("script, style") || hiddenBy(el)) continue;
    const range = document.createRange();
    range.selectNodeContents(n);
    const r = range.getBoundingClientRect();
    if (r.height > 0 && r.bottom > 0) consider(Math.max(r.top, 0), `"${n.textContent.trim().slice(0, 20)}"`);
  }
  for (const el of document.body.querySelectorAll("*")) {
    const cs = getComputedStyle(el);
    if (cs.backgroundColor === "rgba(0, 0, 0, 0)" || cs.backgroundColor === "transparent") continue;
    if (!shown(el)) continue;
    const r = el.getBoundingClientRect();
    if (r.bottom > 0) consider(Math.max(r.top, 0), el.tagName.toLowerCase() + (el.dataset.fixture ? `[${el.dataset.fixture}]` : ""));
  }
  const f = first && q(first);
  const firstTop = f && shown(f) ? f.getBoundingClientRect().top : null;

  // Instagram's feed header: invisible, but + and heart keep real boxes.
  const box = (el) => {
    if (!el) return null;
    for (let x = el; x && x.nodeType === 1; x = x.parentElement) if (getComputedStyle(x).display === "none") return { none: true };
    const r = el.getBoundingClientRect();
    return { w: r.width, h: r.height };
  };
  const header = q('[data-fixture="ig-header"]');
  const igHeader = header ? {
    seen: shown(header) && header.getBoundingClientRect().bottom > 0,
    plus: box(q('[data-fixture="ig-plus"]')),
    heart: box(q('[data-fixture="ig-heart"]')),
  } : null;
  const bar = q('[data-fixture="bottom-bar"]');
  const barShown = bar ? shown(bar) : null;
  return { vis, hid, gn, badLinks, reelPosts, top, topWhat, firstTop, igHeader, barShown,
    loggedIn: document.documentElement.classList.contains("__ih-in") };
}

for (const screen of SCREENS) {
  for (const dev of DEVICES) {
    test(`${screen.id} (${dev.id}): hidden things hidden, important things shown, no top gap`, async () => {
      const { ctx, page, errors } = await open(screen, dev);
      try {
        const s = await page.evaluate(state, {
          visible: (screen.visible || []).map(sel), hidden: (screen.hidden || []).map(sel),
          gone: (screen.gone || []).map(sel), first: screen.first,
        });
        const label = `${screen.id} (${dev.id})`;
        assert.deepEqual(errors, [], `${label}: console errors`);
        assert.deepEqual(s.badLinks, [], `${label}: links to Reels or Explore on screen`);
        if (screen.noReelPosts) assert.equal(s.reelPosts, 0, `${label}: a reel post shows in the feed`);
        for (const [k, v] of Object.entries(s.vis)) assert.ok(v, `${label}: ${k} should be visible`);
        for (const [k, v] of Object.entries(s.hid)) assert.ok(v, `${label}: ${k} should be hidden`);
        for (const [k, v] of Object.entries(s.gn)) assert.ok(v, `${label}: ${k} should be gone`);
        if (screen.bar) {
          assert.ok(s.loggedIn, `${label}: page not seen as logged in`);
          assert.equal(s.barShown, false, `${label}: Instagram's bottom bar shows under the app's own`);
        }
        if (screen.feedHeader) {
          assert.ok(s.igHeader, `${label}: fixture has no Instagram header`);
          assert.equal(s.igHeader.seen, false, `${label}: Instagram's header row shows under the Hush bar`);
          for (const k of ["plus", "heart"]) {
            const b = s.igHeader[k];
            assert.ok(b && !b.none && b.w > 0 && b.h > 0, `${label}: Instagram's ${k} has no box (${JSON.stringify(b)}), so the Hush bar's ${k} can't use it`);
          }
        }
        if (screen.empty) {
          assert.equal(s.topWhat, "nothing", `${label}: an empty feed shows nothing of Instagram's hidden blocks, but ${s.topWhat} is painted at ${Math.round(s.top)}px`);
          assert.equal(await page.$("#__ih-empty"), null, `${label}: no card of Hush's`);
          return;
        }
        assert.ok(s.firstTop !== null, `${label}: ${screen.first} not visible`);
        assert.ok(Math.abs(s.firstTop) <= 0.5, `${label}: ${screen.first} should start at y=0, is at ${s.firstTop}`);
        assert.ok(s.top <= TOP_SLACK, `${label}: gap at the top, first painted thing (${s.topWhat}) is ${Math.round(s.top)}px down`);
      } finally {
        await ctx.close();
      }
    });
  }
}

// Search shows a recent hashtag, and tapping it opens /explore/tags/NAME/, a
// page Hush blocks (shouldBlockPath treats all of /explore/ but search as
// Explore). A link that leads nowhere should not be offered.
test.todo("BUG: search shows a hashtag link (/explore/tags/...) that opens a page Hush blocks");
