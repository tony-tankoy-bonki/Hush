const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");

const SRC = fs.readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8");
const hush = require("../../InstaHush/Resources/hush.js");

const windows = [];
test.after(() => windows.forEach((w) => w.close()));

function page(body, settings, url = "https://www.instagram.com/") {
  const dom = new JSDOM(`<!doctype html><html><head></head><body>${body}</body></html>`, {
    url, runScripts: "outside-only", pretendToBeVisual: true,
  });
  dom.window.__instahush = settings || {};
  dom.window.eval(SRC.replace("typeof module !== \"undefined\" && module.exports", "false"));
  windows.push(dom.window);
  return dom.window;
}
const tick = () => new Promise((r) => setTimeout(r, 50));
const hidden = (el) => el.classList.contains("__ih-hidden");

test("path rules", () => {
  for (const p of ["/reels/", "/reels/abc/", "/someone/reels/", "/explore/"]) assert.ok(hush.shouldBlockPath(p, {}), p);
  for (const p of ["/", "/someone/", "/p/abc/", "/direct/inbox/", "/explore/search/"]) assert.ok(!hush.shouldBlockPath(p, {}), p);
  assert.ok(!hush.shouldBlockPath("/reels/", { hideReels: false }));
  assert.ok(!hush.shouldBlockPath("/reel/abc/", {}));
  assert.ok(hush.shouldBlockPath("/reel/abc/", { allowSingleReels: false }));
});

test("hides suggested posts and reel posts, limits feed", async () => {
  const posts = Array.from({ length: 6 }, (_, i) => `<article id="a${i}"><span>post ${i}</span></article>`).join("");
  const w = page(
    `<main>${posts}<article id="sug"><span>Suggested for you</span></article><article id="reel"><a href="/reel/x/">r</a></article></main>`,
    { limitFeed: true, feedLimit: 3 }
  );
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(hidden($("sug")));
  assert.ok(hidden($("reel")));
  assert.ok(!hidden($("a2")));
  assert.ok(hidden($("a3")));
  assert.ok(w.document.getElementById("__ih-endcard"));
});

test("CSS hides reels and explore links", () => {
  const w = page("<nav><a href='/reels/'>R</a></nav>");
  const css = w.document.getElementById("__ih-style").textContent;
  assert.match(css, /a\[href="\/reels\/"\]/);
  assert.match(css, /a\[href="\/explore\/"\]/);
});

test("pushState to blocked path is ignored", () => {
  const w = page("<main></main>");
  w.history.pushState({}, "", "/reels/");
  assert.equal(w.location.pathname, "/");
  w.history.pushState({}, "", "/someone/");
  assert.equal(w.location.pathname, "/someone/");
});

test("live settings update", async () => {
  const w = page("<main><article id='s'><span>Suggested for you</span></article></main>", {});
  await tick();
  assert.ok(hidden(w.document.getElementById("s")));
  w.__instahushApply({ hideSuggested: false });
  assert.ok(!hidden(w.document.getElementById("s")));
});

test("hidden tab links leave no empty slot in the tab bar", async () => {
  const w = page(`<div role="tablist" id="bar">
    <div id="s1"><span><a href="/">Home</a></span></div>
    <div id="s2"><span><a href="/explore/">Explore</a></span></div>
    <div id="s3"><span><a href="/reels/">Reels</a></span></div>
    <div id="s4"><span><a href="/direct/inbox/">DM</a></span></div>
    <div id="s5"><span><a href="/me/">Me</a></span></div></div>`);
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(hidden($("s2")));
  assert.ok(hidden($("s3")));
  assert.ok(!hidden($("s1")) && !hidden($("s4")) && !hidden($("s5")));
  assert.ok(!hidden($("bar")));
});

test("single reel plays once and swiping to the next goes back", async () => {
  const w = page("<main><video id='v' loop></video></main>", {}, "https://www.instagram.com/reel/abc/");
  await tick();
  const v = w.document.getElementById("v");
  assert.equal(v.loop, false);
  let backs = 0;
  w.history.back = () => { backs++; };
  Object.defineProperty(w.history, "length", { value: 3, configurable: true });
  w.history.pushState({}, "", "/reels/next/");
  assert.equal(backs, 1);
  assert.equal(w.location.pathname, "/reel/abc/");
  v.dispatchEvent(new w.Event("ended"));
  assert.equal(backs, 2);
});

test("ads stay by default; hidden only if hideAds is set (no switch in the app)", async () => {
  const w = page(`<main><article id="ad"><header><span>brand</span><span>Sponsored</span></header></article>
    <article id="ok"><span>friend</span><span>Adventure time</span></article></main>`, { hideAds: true });
  assert.equal(hush.DEFAULTS.hideAds, false);
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(hidden($("ad")));
  assert.ok(!hidden($("ok")));
  w.__instahushApply({ hideAds: false });
  assert.ok(!hidden($("ad")));
});

test("For you posts from accounts you don't follow are hidden; header says Following", async () => {
  const w = page(`<header><span>For you</span></header><main>
    <article id="friend"><span>friend</span></article>
    <article id="stranger"><span>stranger</span><button>Follow</button></article></main>`, {});
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(!hidden($("friend")));
  assert.ok(hidden($("stranger")));
  assert.match(w.document.querySelector("header span").textContent, /Following/);
});

test("empty feed shows the all-caught-up screen after a moment, not on the login page", async () => {
  const w = page(`<main><div><span>More accounts</span><div>a</div></div></main>`, {});
  await tick();
  assert.equal(w.document.getElementById("__ih-empty"), null); // not straight away
  await new Promise((r) => setTimeout(r, 1700));
  assert.ok(w.document.getElementById("__ih-empty"));
  const out = page(`<main><a href="/accounts/login/">Log in</a></main>`, {});
  await new Promise((r) => setTimeout(r, 1700));
  assert.equal(out.document.getElementById("__ih-empty"), null);
});

test("switching sections fades the page in, same page does not", async () => {
  const w = page("<main></main>");
  const html = w.document.documentElement;
  w.history.replaceState({}, "", "/?variant=following");
  assert.ok(!html.classList.contains("__ih-nav"), "same path, no fade");
  w.history.pushState({}, "", "/direct/inbox/");
  assert.ok(html.classList.contains("__ih-nav"));
  await new Promise((r) => setTimeout(r, hush.FADE_MS + 300));
  assert.ok(!html.classList.contains("__ih-nav"), "class cleared afterwards");
  w.history.pushState({}, "", "/reels/");
  assert.ok(!html.classList.contains("__ih-nav"), "blocked path, no fade");
  assert.match(hush.buildCSS(hush.DEFAULTS), /prefers-reduced-motion: no-preference[\s\S]*__ih-nav main/);
});

test("the tab for the current page is marked active", async () => {
  const bar = `<nav><div id="r"><div><a id="home" href="/"><svg></svg></a></div><div><a href="/explore/"><svg></svg></a></div>
    <div><a href="/reels/"><svg></svg></a></div><div><a id="dm" href="/direct/inbox/"><svg></svg></a></div>
    <div><a id="me" href="/tony/"><svg></svg></a></div></div></nav>`;
  const w = page(`<main></main>${bar}`, {});
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok($("r").classList.contains("__ih-navrow"));
  assert.ok($("home").classList.contains("__ih-active"));
  assert.ok(!$("dm").classList.contains("__ih-active"));
  w.history.pushState({}, "", "/direct/t/123/");
  await tick();
  assert.ok($("dm").classList.contains("__ih-active"));
  assert.ok(!$("home").classList.contains("__ih-active"));
  assert.match(hush.buildCSS(hush.DEFAULTS), /__ih-active svg \{ color: #5856D6/);
});

test("empty space left above the first post is collapsed, real content stays", async () => {
  const w = page(`<main><div id="wrap">
      <div id="tray"><div style="height:200px"></div></div>
      <div id="sugg"><span>Suggested for you</span><a href="/x/">x</a></div>
      <div id="spinner"><svg></svg></div>
      <div id="posts"><article id="p1"><span>friend</span></article><div id="after"></div></article></div>
    </div></main>`, {});
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(hidden($("tray")), "empty block above the first post collapses");
  assert.ok(!hidden($("spinner")), "something visible stays");
  assert.ok(!hidden($("p1")));
  assert.ok(!hidden($("after")), "nothing after the first post is touched");
});
