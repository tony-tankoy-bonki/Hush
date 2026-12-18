// Remote rules (data only), sturdier selectors, the style tag at document
// start, and the resume hook for kept-alive tabs.
const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const hush = require("../../Hush/Resources/hush.js");
const BUNDLED = path.join(__dirname, "../../Hush/Resources/rules.json");
const PUBLISHED = path.join(__dirname, "../../docs/rules.json");

const windows = [];
test.after(() => windows.forEach((w) => w.close()));

function page(body, { settings = {}, rules, url = "https://www.instagram.com/", before } = {}) {
  const dom = new JSDOM(`<!doctype html><html><head></head><body>${body}</body></html>`, {
    url, runScripts: "outside-only", pretendToBeVisual: true,
  });
  const w = dom.window;
  w.__instahush = settings;
  if (rules !== undefined) w.__instahushRules = rules;
  if (before) before(w);
  w.eval(SRC.replace("typeof module !== \"undefined\" && module.exports", "false"));
  windows.push(w);
  return w;
}
const tick = (ms = 50) => new Promise((r) => setTimeout(r, ms));
const hidden = (el) => !!el.closest(".__ih-hidden");
const doc = new JSDOM("<!doctype html><html><body></body></html>").window.document;
const v = (rules) => hush.validateRules(rules, doc);

// ---- validation ----

test("rules: anything but version 1 is ignored whole", () => {
  for (const r of [null, undefined, "x", 1, [], {}, { version: 2, hideSelectors: ["[data-x]"] }, { version: "1", hideSelectors: ["[data-x]"] }]) {
    const out = v(r);
    assert.deepEqual([out.hideSelectors, out.hideHeadings, out.blockPaths], [[], [], []], JSON.stringify(r));
  }
});

test("rules: good rules are kept (headings lower-cased, duplicates once)", () => {
  const out = v({
    version: 1,
    hideSelectors: ['div[data-testid="suggested"]', "a[href^='/threads/'] > span", "section:has(> h2[dir])", 'div[data-testid="suggested"]'],
    hideHeadings: ["Popular right now", "  Trending   reels ", "popular right now"],
    blockPaths: ["/threads/", "/Explore/tags/"],
  });
  assert.deepEqual(out.hideSelectors, ['div[data-testid="suggested"]', "a[href^='/threads/'] > span", "section:has(> h2[dir])"]);
  assert.deepEqual(out.hideHeadings, ["popular right now", "trending reels"]);
  assert.deepEqual(out.blockPaths, ["/threads/", "/explore/tags/"]);
  assert.equal(out.rejected, 0);
});

test("rules: bad selectors are dropped one by one, the good one stays", () => {
  const bad = [
    "a[data-x] { color: red }", "a[data-x]}", "{[data-x]", "<script>[data-x]", "[data-x]; body", "@import [data-x]",
    "[data-x" , "[data-x='a]", "a[data-x]))", "a..b[data-x]", "[data-x]:nope(", "a[data-x] /* c */", "[data-x]\\7b",
    "[data-x]\n.y", "x".repeat(196) + "[a=b]", "", "   ", 42, null, {}, ["[data-x]"],
    "div", "*", "section > span", // nothing specific: would take whole regions
  ];
  const out = v({ version: 1, hideSelectors: [...bad, "[data-ok]"] });
  assert.deepEqual(out.hideSelectors, ["[data-ok]"]);
  assert.equal(out.rejected, bad.length);
});

test("rules: selectors aimed at the page, DMs or text boxes are refused", () => {
  const attempts = [
    "main.x", "body .x", "html .x", ":root .x", "div:has(main) .x", "[role=main]", "[role='main'] > div", '[role="row"] .x',
    "[role=grid] .x", "a[href*='/direct/']", "a[href='/direct/inbox/']", "div[data-x] textarea", "[contenteditable]",
    "div.x, main", ".__ih-tabbar", "#__ih-empty", "input.x", ":scope .x",
  ];
  const out = v({ version: 1, hideSelectors: attempts });
  assert.deepEqual(out.hideSelectors, []);
  assert.equal(out.rejected, attempts.length);
});

test("rules: limits (50 selectors, 200 chars, 30 headings, 60 chars, 20 paths)", () => {
  const sels = Array.from({ length: 60 }, (_, i) => `[data-n="${i}"]`);
  const out = v({
    version: 1,
    hideSelectors: [...sels, `[data-long="${"y".repeat(186)}"]`],
    hideHeadings: [...Array.from({ length: 35 }, (_, i) => `heading number ${i}`)],
    blockPaths: Array.from({ length: 25 }, (_, i) => `/blocked${i}/`),
  });
  assert.equal(out.hideSelectors.length, 50);
  assert.equal(out.hideSelectors[49], '[data-n="49"]');
  assert.equal(out.hideHeadings.length, 30);
  assert.equal(out.blockPaths.length, 20);
  assert.equal(out.rejected, 10 + 1 + 5 + 5);
  assert.equal(v({ version: 1, hideSelectors: [`[a="${"y".repeat(194)}"]`] }).hideSelectors.length, 1, "200 chars is fine");
  assert.equal(v({ version: 1, hideSelectors: [`[a="${"y".repeat(195)}"]`] }).hideSelectors.length, 0, "201 is not");
  assert.equal(v({ version: 1, hideHeadings: ["ab " + "c".repeat(57)] }).hideHeadings.length, 1, "60 chars is fine");
  assert.equal(v({ version: 1, hideHeadings: ["ab " + "c".repeat(58)] }).hideHeadings.length, 0, "61 is not");
});

test("rules: headings must be short phrases of two words or more", () => {
  const out = v({ version: 1, hideHeadings: ["Like", "Follow", "Following", "ok", "", 7, null, "<b>suggested</b> now", "Suggested reels"] });
  assert.deepEqual(out.hideHeadings, ["suggested reels"]);
  assert.equal(out.rejected, 8);
});

test("rules: block paths are plain prefixes, never home, DMs, login, a single reel or post", () => {
  const bad = ["reels/", "/reels/?x=1", "/reels/#a", "/re els/", "/réels/", "https://x/", "//evil/", "/../", "/",
    "/direct/", "/direct/inbox/", "/d", "/dir", "/accounts/login/", "/challenge/", "/reel/", "/reel", "/p/", "/p",
    "/stories/", "/stories/someone/", 3, null, "/" + "a".repeat(100)];
  // At most 20 entries are read, so check them in batches.
  for (let i = 0; i < bad.length; i += 10) {
    const batch = bad.slice(i, i + 10);
    const out = v({ version: 1, blockPaths: [...batch, "/reels/"] });
    assert.deepEqual(out.blockPaths, ["/reels/"], JSON.stringify(batch));
    assert.equal(out.rejected, batch.length);
  }
});

test("rules: a field that isn't a list is ignored, the rest still applies", () => {
  const out = v({ version: 1, hideSelectors: "[data-x]", hideHeadings: { a: 1 }, blockPaths: ["/threads/"] });
  assert.deepEqual(out.hideSelectors, []);
  assert.deepEqual(out.hideHeadings, []);
  assert.deepEqual(out.blockPaths, ["/threads/"]);
});

test("rules: the bundled and the published rules.json are identical and fully valid", () => {
  const a = fs.readFileSync(BUNDLED, "utf8");
  assert.equal(a, fs.readFileSync(PUBLISHED, "utf8"));
  const json = JSON.parse(a);
  assert.equal(json.version, 1);
  const out = v(json);
  assert.equal(out.rejected, 0, "every bundled rule passes validation");
  assert.deepEqual(Object.keys(json).sort(), ["blockPaths", "hideHeadings", "hideSelectors", "version"]);
});

// ---- applying rules ----

const RULES = {
  version: 1,
  hideSelectors: ['div[data-promo="1"]'],
  hideHeadings: ["Popular right now"],
  blockPaths: ["/threads/"],
};

test("rules applied: selector, heading block and path are hidden, the rest stays", async () => {
  const w = page(`<main>
    <div id="promo" data-promo="1"><span>Try this</span></div>
    <div id="pop"><div><span>Popular right now</span></div><a href="/x/"><img alt=""></a><a href="/y/"><img alt=""></a></div>
    <article id="post"><a href="/friend/"><span>friend</span></a><span>Lovely day</span></article>
    <nav><a id="th" href="/threads/">Threads</a></nav></main>`, { rules: RULES });
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(hidden($("promo")), "remote selector");
  assert.ok(hidden($("pop")), "remote heading's block");
  assert.ok(!hidden($("post")), "posts stay");
  const css = w.document.getElementById("__ih-style").textContent;
  assert.match(css, /html:not\(\.__ih-chat\) :is\(div\[data-promo="1"\]\):not\(body, main/, "selector in the CSS, guarded");
  assert.match(css, /html:not\(\.__ih-chat\) a\[href\^="\/threads\/"\]/, "links to a blocked path hidden");
  w.history.pushState({}, "", "/threads/abc/");
  assert.equal(w.location.pathname, "/", "blocked path never opens");
  // Built-in rules still work alongside.
  w.history.pushState({}, "", "/reels/");
  assert.equal(w.location.pathname, "/");
});

test("rules applied: built-in rules stay when remote rules are missing or broken", async () => {
  for (const rules of [undefined, null, "nope", { version: 9 }, { version: 1, hideSelectors: ["main"] }]) {
    const w = page(`<main><article id="s"><span>Suggested for you</span></article><a href="/reels/">r</a></main>`, { rules });
    await tick();
    assert.ok(hidden(w.document.getElementById("s")), JSON.stringify(rules));
    assert.match(w.document.getElementById("__ih-style").textContent, /a\[href="\/reels\/"\]/);
  }
});

test("rules applied: a rule can never hide main, the page around it, a post list or the inbox link", async () => {
  // Every element here carries data-x, which a valid rule targets.
  const w = page(`<div id="wrap" data-x="1"><main id="main" data-x="1">
      <div id="col" data-x="1"><article id="post"><span>friend</span></article></div>
      <div id="small" data-x="1"><span>promo</span></div>
    </main>
    <div id="bar" data-x="1"><a href="/">h</a><a href="/direct/inbox/">dm</a></div>
    <div id="box" data-x="1"><textarea></textarea></div></div>`, { rules: { version: 1, hideSelectors: ["[data-x]"] } });
  await tick();
  const $ = (id) => w.document.getElementById(id);
  for (const id of ["wrap", "main", "col", "post", "bar", "box"]) assert.ok(!hidden($(id)), id + " kept");
  assert.ok(hidden($("small")), "a small block is hidden");
  assert.ok(!w.document.body.classList.contains("__ih-hidden"));
});

test("rules applied: nothing is hidden in DMs, not even what a rule names", async () => {
  const thread = `<main><div role="grid"><div role="row" id="row" data-x="1"><span>Popular right now</span></div>
    <div role="row"><div id="msg" data-x="1"><span>hey</span></div></div></div><div id="other" data-x="1">x</div></main>`;
  for (const url of ["https://www.instagram.com/direct/t/123/", "https://www.instagram.com/direct/inbox/"]) {
    const w = page(thread, { url, rules: { version: 1, hideSelectors: ["[data-x]"], hideHeadings: ["Popular right now"] } });
    await tick();
    for (const id of ["row", "msg", "other"]) assert.ok(!hidden(w.document.getElementById(id)), url + " " + id);
    assert.ok(w.document.documentElement.classList.contains("__ih-chat"), "CSS rules switched off in chats");
  }
  // Outside a chat page, chat-like rows ([role=row]/[role=grid]) are still never hidden.
  const w = page(thread, { rules: { version: 1, hideSelectors: ["[data-x]"] } });
  await tick();
  assert.ok(!hidden(w.document.getElementById("row")) && !hidden(w.document.getElementById("msg")));
  assert.ok(hidden(w.document.getElementById("other")));
});

test("rules applied: a selector matching far too much is dropped from the CSS for the session", async () => {
  const many = Array.from({ length: 40 }, (_, i) => `<div data-c="1"><span>item ${i}</span></div>`).join("");
  const w = page(`<main>${many}<div id="ok" data-ok="1">x</div></main>`, { rules: { version: 1, hideSelectors: ["[data-c]", "[data-ok]"] } });
  await tick();
  const css = w.document.getElementById("__ih-style").textContent;
  assert.doesNotMatch(css, /data-c/, "too broad: taken out of the CSS");
  assert.match(css, /data-ok/, "the other rule stays");
  assert.equal(w.document.querySelectorAll("[data-c].__ih-hidden").length, 0);
  assert.ok(hidden(w.document.getElementById("ok")));
});

test("rules applied: rules arriving later (__instahushSetRules) apply and can be taken back", async () => {
  const w = page(`<main><div id="promo" data-promo="1">x</div><article id="p"><span>post</span></article></main>`);
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(!hidden($("promo")));
  const res = w.__instahushSetRules({ version: 1, hideSelectors: ['div[data-promo="1"]', "main"], blockPaths: ["/threads/"] });
  assert.deepEqual(res, { hideSelectors: 1, hideHeadings: 0, blockPaths: 1, rejected: 1 });
  assert.ok(hidden($("promo")));
  w.__instahushSetRules(null);
  assert.ok(!hidden($("promo")));
  assert.doesNotMatch(w.document.getElementById("__ih-style").textContent, /data-promo/);
});

test("rules applied: a heading in a caption is not a heading", async () => {
  const w = page(`<main><article id="cap"><span>friend</span><span>Popular right now at the beach, so fun</span></article></main>`,
    { rules: RULES });
  await tick();
  assert.ok(!hidden(w.document.getElementById("cap")));
});

// ---- sturdier selectors ----

test("selectors: a caption that mentions a label doesn't hide a friend's post", async () => {
  const w = page(`<main>
    <article id="a"><a href="/friend/"><span>friend</span></a><span>follow more accounts like this one</span></article>
    <article id="b"><a href="/pal/"><span>pal</span></a><span>no suggested posts here, just me</span></article>
    <article id="s"><div><span>Suggested for you</span></div><span>someone</span></article></main>`);
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(!hidden($("a")) && !hidden($("b")), "captions are not labels");
  assert.ok(hidden($("s")), "a real label still hides its post");
});

test("selectors: a Follow control is found by role and text, whatever its markup", async () => {
  const w = page(`<main>
    <article id="btn"><span>x</span><button>Follow</button></article>
    <article id="rb"><span>x</span><div role="button"><div>Follow</div></div></article>
    <article id="ln"><span>x</span><a role="link" href="#"><span><span>Follow</span></span></a></article>
    <article id="tab"><span>x</span><div tabindex="0">Follow</div></article>
    <article id="cap"><span>x</span><span>Follow</span><span>your dreams</span></article>
    <article id="fing"><span>x</span><button>Following</button></article></main>`);
  await tick();
  const $ = (id) => w.document.getElementById(id);
  for (const id of ["btn", "rb", "ln", "tab"]) assert.ok(hidden($(id)), id);
  assert.ok(!hidden($("cap")), "the word Follow in plain text is not a button");
  assert.ok(!hidden($("fing")), "accounts you follow stay");
});

test("selectors: the 'Suggested posts' header is found by text, whatever its tag", async () => {
  for (const tag of ["div", "p", "h2", "span"]) {
    const w = page(`<main><article id="a1"><span>one</span></article><div><${tag}>Suggested posts</${tag}></div>
      <article id="a2"><span>two</span></article></main>`);
    await tick();
    assert.ok(!hidden(w.document.getElementById("a1")), tag);
    assert.ok(hidden(w.document.getElementById("a2")), tag);
  }
});

test("selectors: sponsored label found as text in any tag (hideAds is internal config)", async () => {
  const w = page(`<main><article id="ad"><a href="/brand/"><span>brand</span></a><p><b>Sponsored</b></p></article>
    <article id="ok"><span>friend</span><span>I was sponsored once</span></article></main>`, { settings: { hideAds: true } });
  await tick();
  assert.ok(hidden(w.document.getElementById("ad")));
  assert.ok(!hidden(w.document.getElementById("ok")));
});

test("selectors: hush.js never names one of Instagram's generated class names", () => {
  // Our own classes all start with __ih-; Instagram's look like x1n2onr6.
  const strings = SRC.match(/"[^"\n]*"|'[^'\n]*'/g) || [];
  const foreign = [];
  for (const s of strings) {
    for (const m of s.matchAll(/\.([a-zA-Z_][\w-]*)/g)) {
      if (/^__ih-/.test(m[1])) continue;
      if (/instagram\.com/.test(s) && /^(instagram|com)$/.test(m[1])) continue; // a host name, not a class
      foreign.push(s);
    }
  }
  assert.deepEqual(foreign, []);
  assert.ok(!/x1[a-z0-9]{5,}/.test(SRC), "no generated class names anywhere");
});

// ---- the style tag at document start ----

test("first paint: with no <head> yet, the CSS goes into <html> at once, then moves into <head>", async () => {
  let head;
  const w = page(`<main><a id="r" href="/reels/">Reels</a></main>`, {
    before: (win) => { head = win.document.head; head.remove(); },
  });
  const style = w.document.getElementById("__ih-style");
  assert.ok(style, "inserted synchronously when the script runs");
  assert.equal(style.parentNode, w.document.documentElement);
  assert.match(style.textContent, /a\[href="\/reels\/"\]/);
  w.document.documentElement.insertBefore(head, w.document.body);
  await tick();
  assert.equal(style.parentNode, w.document.head, "moved into <head> once it exists");
  assert.equal(w.document.querySelectorAll("#__ih-style").length, 1);
});

test("first paint: the CSS is in before the page's first element even exists in <body>", () => {
  const dom = new JSDOM(`<!doctype html><html><head></head></html>`, { url: "https://www.instagram.com/direct/t/1/", runScripts: "outside-only" });
  const w = dom.window;
  windows.push(w);
  w.document.body && w.document.body.remove();
  w.__instahush = {};
  w.eval(SRC.replace("typeof module !== \"undefined\" && module.exports", "false"));
  assert.ok(w.document.getElementById("__ih-style"));
  assert.ok(w.document.documentElement.classList.contains("__ih-chat"), "chat class set before any CSS applies");
});

test("first paint: last time logged in, the logged-in look holds while the page loads, then the page decides", async () => {
  const header = `<header><div><a href="#"><svg aria-label="Create"></svg></a><a href="/notifications/"><svg aria-label="Notifications"></svg></a></div></header><main></main>`;
  const w = page(header, { before: (win) => { win.__instahushNative = true; win.sessionStorage.setItem("__ih_in", "1"); } });
  const html = w.document.documentElement;
  assert.ok(html.classList.contains("__ih-in"), "logged-in look before any tab bar is seen");
  await tick();
  assert.ok(html.classList.contains("__ih-in"), "still while the page settles");
  await tick(1300);
  assert.ok(!html.classList.contains("__ih-in"), "no tab bar after loading: the page decides");

  const out = page(`<main><a href="/accounts/login/">Log in</a></main>`, { before: (win) => { win.__instahushNative = true; win.sessionStorage.setItem("__ih_in", "1"); } });
  await tick();
  assert.ok(!out.document.documentElement.classList.contains("__ih-in"), "a login page drops it at once");
  assert.equal(out.sessionStorage.getItem("__ih_in"), "0");

  const hint = page(header, { before: (win) => { win.__instahushNative = true; win.__instahushLoggedIn = true; } });
  assert.ok(hint.document.documentElement.classList.contains("__ih-in"), "the app's hint works too");
  const fresh = page(header, { before: (win) => { win.__instahushNative = true; } });
  assert.ok(!fresh.document.documentElement.classList.contains("__ih-in"), "nothing remembered: nothing assumed");
});

// ---- tabs kept alive ----

test("resume: one scan when a tab comes back, so what changed while hidden is handled at once", async () => {
  const w = page(`<main><article id="a"><span>post</span></article></main>`);
  await tick();
  assert.equal(typeof w.__instahushResume, "function");
  w.__instahushPause();
  // Changed while away; no observer turn yet.
  const art = w.document.createElement("article");
  art.innerHTML = "<span>Suggested for you</span>";
  w.document.querySelector("main").appendChild(art);
  assert.equal(w.__instahushResume(), "scanned");
  assert.ok(hidden(art), "handled synchronously on resume");
  assert.ok(!hidden(w.document.getElementById("a")));
});

test("fixed experience: DEFAULTS are the one calm setup the app always passes", () => {
  assert.deepEqual(
    { ...hush.DEFAULTS },
    { hideReels: true, allowSingleReels: true, hideExplore: true, hideSuggested: true, limitFeed: false,
      feedLimit: 20, hideStories: false, followingFeed: true, hideAds: false });
  // A reel a friend sends plays alone, the Reels feed and Explore never open,
  // DMs and profiles do.
  assert.ok(!hush.shouldBlockPath("/reel/abc/", {}));
  for (const p of ["/reels/", "/reels/abc/", "/someone/reels/", "/explore/"]) assert.ok(hush.shouldBlockPath(p, {}), p);
  for (const p of ["/", "/direct/inbox/", "/direct/t/1/", "/someone/", "/p/abc/", "/stories/someone/1/"]) assert.ok(!hush.shouldBlockPath(p, {}), p);
});
