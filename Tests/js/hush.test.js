const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const hush = require("../../Hush/Resources/hush.js");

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

test("hides suggested posts and reel posts, never caps the feed", async () => {
  const posts = Array.from({ length: 6 }, (_, i) => `<article id="a${i}"><span>post ${i}</span></article>`).join("");
  const w = page(
    `<main>${posts}<article id="sug"><span>Suggested for you</span></article><article id="reel"><a href="/reel/x/">r</a></article></main>`,
    { limitFeed: true, feedLimit: 3 } // retired settings the app may still send: ignored
  );
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(hidden($("sug")));
  assert.ok(hidden($("reel")));
  assert.ok(!hidden($("a2")));
  assert.ok(!hidden($("a5")));
  assert.equal(w.document.querySelector("[id^='__ih-'][id$='card'], #__ih-empty"), null, "no card of Hush's own");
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

const isReady = (w) => w.document.documentElement.classList.contains("__ih-ready");

test("an empty feed lifts the moon once the page has settled, not straight away, with no card", async () => {
  const w = page(`<main><div><span>More accounts</span><div>a</div></div></main>`, {});
  await tick();
  assert.ok(!isReady(w), "not straight away");
  await new Promise((r) => setTimeout(r, 1700));
  assert.ok(!isReady(w), "not before the page has had time to bring its posts");
  await new Promise((r) => setTimeout(r, hush.FEED_FLOOR_MS - 1700 + 400));
  assert.ok(isReady(w), "ready once the empty feed has settled");
  assert.doesNotMatch(w.document.body.textContent, /caught up/i, "Instagram's own page, no card of Hush's");
  assert.equal(w.document.getElementById("__ih-empty"), null);
});

// tony's phone (18 Dec): "You're all caught up", then his own post arrived.
test("an empty feed keeps the moon while a spinner shows; the post that arrives lifts it", async () => {
  const w = page(`<main><div id="feed"></div><svg id="spin" aria-label="Loading..." style="width:20px;height:20px"></svg></main>`, {});
  // jsdom lays nothing out: the spinner is on screen.
  w.document.getElementById("spin").getClientRects = () => [{ width: 20, height: 20 }];
  await tick();
  // A post arrives at 3s, while the spinner was up: the moon waited for it.
  await new Promise((r) => setTimeout(r, hush.FEED_FLOOR_MS + 500));
  w.__instahushResume();
  assert.ok(!isReady(w), "still loading: the moon stays");
  const art = w.document.createElement("article");
  art.innerHTML = "<span>tonybxy</span><span>Starting from 0</span>";
  w.document.getElementById("spin").remove();
  w.document.getElementById("feed").appendChild(art);
  w.__instahushResume();
  await tick();
  assert.ok(isReady(w), "the post lifts the moon");
  assert.equal(w.document.getElementById("__ih-empty"), null);
});

// Review (19 Dec): a spinner that never goes away must not keep a timer
// running for as long as the empty feed is open (battery).
test("an empty feed with a spinner that never goes away: ready by FEED_MAX_MS, then no more timers", async () => {
  const w = page(`<main><div id="feed"></div><svg id="spin" aria-label="Loading..." style="width:20px;height:20px"></svg></main>`, {});
  w.document.getElementById("spin").getClientRects = () => [{ width: 20, height: 20 }];
  await tick();
  await new Promise((r) => setTimeout(r, hush.FEED_MAX_MS + 600));
  assert.ok(isReady(w), "the moon lifts, never stuck");
  await new Promise((r) => setTimeout(r, 1500));
  assert.ok(!w.document.__ihFeedTimer, "no timer left waiting on the feed");
});

test("empty space left above the first post is collapsed, real content stays", async () => {
  const w = page(`<main><div id="wrap">
      <div id="spacer" style="height:3000px"></div>
      <div id="tray"><div style="height:200px"><a href="/stories/pal/1/"></a></div></div>
      <div id="sugg"><span>Suggested for you</span><a href="/x/">x</a></div>
      <div id="spinner"><svg></svg></div>
      <div id="posts"><article id="p1"><span>friend</span></article><div id="after"></div></article></div>
    </div></main>`, { hideStories: true });
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(hidden($("tray")), "stories tray left empty by hiding collapses");
  assert.ok(hidden($("spacer")), "at the top of the feed an empty block above the first post collapses (IMG_0480 gap)");
  assert.ok(!hidden($("spinner")), "something visible stays");
  assert.ok(!hidden($("p1")));
  assert.ok(!hidden($("after")), "nothing after the first post is touched");
});

test("once scrolled, a bare spacer (recycled feed) is never collapsed, or the feed would jump", async () => {
  const w = page(`<main><div id="list"><article id="p5"><span>friend</span></article></div></main>`, {});
  await tick();
  Object.defineProperty(w, "scrollY", { configurable: true, get: () => 3100 });
  const sp = w.document.createElement("div");
  sp.id = "spacer";
  w.document.getElementById("list").prepend(sp);
  await tick();
  assert.ok(!hidden(sp));
});

test("pauseMedia stops playing videos when the app leaves a tab", () => {
  const dom = new JSDOM(`<video id="a"></video><video id="b"></video><audio id="c"></audio>`);
  let paused = 0;
  for (const el of dom.window.document.querySelectorAll("video, audio")) {
    Object.defineProperty(el, "paused", { configurable: true, value: el.id === "b" });
    el.pause = () => { paused++; };
  }
  assert.equal(hush.pauseMedia(dom.window.document), 2);
  assert.equal(paused, 2, "only the ones playing");
});

test("a stories tray that starts empty and fills in later is shown (Hide Stories off)", async () => {
  const w = page(`<main><div id="tray"><div class="ph"></div></div><article id="p1"><span>friend</span></article></main>`, {});
  await tick();
  w.document.querySelector("#tray .ph").innerHTML = '<a href="/stories/pal/1/"><img alt=""></a>';
  await tick();
  assert.ok(!hidden(w.document.getElementById("tray")), "tray visible once it has stories");
});

// Modeled on the logged-in Following feed from tony's screen recording (17 Dec):
// a header with Following, + and heart; no posts; a list of accounts to follow;
// the bottom tab bar (Home, Messages, profile picture).
const FOLLOWING_PAGE = (rows) => `
  <div id="root"><div>
    <div id="top"><a href="/"><span>Following</span></a><a id="plus" href="/create/"><svg></svg></a><a id="heart" href="/notifications/"><svg></svg></a></div>
    <main><div id="list">
      ${Array.from({ length: rows }, (_, i) => `<div class="row" id="row${i}"><a href="/user${i}/"><img alt=""></a>
        <div><a href="/user${i}/"><span>user${i}</span></a><span>Name ${i}</span><span>Followed by friend</span></div>
        <button>Follow</button></div>`).join("")}
    </div></main>
    <div id="bar"><div><a id="home" href="/"><svg></svg></a></div><div><a id="dm" href="/direct/inbox/"><svg></svg></a></div>
      <div><a id="me" href="/tonybxy/"><img alt=""></a></div></div>
  </div></div>`;

test("Following feed with only accounts to follow: rows hidden, header and bar kept, ready once settled", async () => {
  const w = page(FOLLOWING_PAGE(8), {}, "https://www.instagram.com/?variant=following");
  await tick();
  const $ = (id) => w.document.getElementById(id);
  for (let i = 0; i < 8; i++) assert.ok(hidden($("row" + i)), "row " + i);
  for (const id of ["top", "plus", "heart", "list", "bar", "home", "dm", "me"]) assert.ok(!hidden($(id)), id + " stays");
  await new Promise((r) => setTimeout(r, hush.FEED_FLOOR_MS + 400));
  assert.ok(isReady(w), "the moon lifts once the feed stays empty");
  for (const id of ["top", "plus", "heart", "bar", "home", "dm", "me"]) assert.ok(!hidden($(id)), id + " still stays");
  assert.equal($("__ih-empty"), null, "no card over Instagram's page");
});

test("a single account row is hidden without taking the page with it", async () => {
  const w = page(FOLLOWING_PAGE(1), {}, "https://www.instagram.com/");
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok(hidden($("row0")) || hidden($("list")));
  for (const id of ["top", "bar", "home", "dm"]) assert.ok(!hidden($(id)), id + " stays");
  assert.ok(!hidden(w.document.querySelector("main")));
});

test("Follow rows are left alone off the feed and when suggestions are shown", async () => {
  const a = page(FOLLOWING_PAGE(3), {}, "https://www.instagram.com/tonybxy/followers/");
  const b = page(FOLLOWING_PAGE(3), { hideSuggested: false });
  await tick();
  assert.ok(!hidden(a.document.getElementById("row0")));
  assert.ok(!hidden(b.document.getElementById("row0")));
});

test("the current tab is marked on every page, even where nothing was hidden", async () => {
  const w = page(FOLLOWING_PAGE(2), {});
  await tick();
  const $ = (id) => w.document.getElementById(id);
  const on = (id) => $(id).classList.contains("__ih-active");
  assert.ok($("bar").classList.contains("__ih-tabbar"));
  assert.ok(on("home") && !on("dm") && !on("me"));
  assert.ok(!$("top").classList.contains("__ih-tabbar"), "the header is not the tab bar");
  w.history.pushState({}, "", "/direct/inbox/");
  await tick();
  assert.ok(on("dm") && !on("home"));
  w.history.pushState({}, "", "/direct/t/123/");
  await tick();
  assert.ok(on("dm"));
  w.history.pushState({}, "", "/tonybxy/");
  await tick();
  assert.ok(on("me") && !on("dm"));
  assert.match(hush.buildCSS(hush.DEFAULTS), /__ih-tabbar a\.__ih-active svg \{ color: #5856D6/);
});

test("Hush no longer fades the page itself (the app cross-fades instead)", () => {
  assert.doesNotMatch(hush.buildCSS(hush.DEFAULTS), /animation/);
});

test("app tab bar: page reports login and profile, hides Instagram's bar only when logged in", async () => {
  const sent = [];
  const w = page(FOLLOWING_PAGE(2), {});
  await tick();
  // Without the app's own bar, Instagram's stays.
  assert.ok(!w.document.querySelector("#bar").matches("html.__ih-in .__ih-tabbar") ||
    !/__ih-tabbox \{ display: none/.test(w.document.getElementById("__ih-style").textContent));
  const st = hush.pageState(w.document);
  assert.equal(st.loggedIn, true);
  assert.equal(st.loggedOut, false);
  assert.equal(st.profile, "/tonybxy/");

  const dom = new JSDOM(`<!doctype html><html><head></head><body>${FOLLOWING_PAGE(2)}</body></html>`,
    { url: "https://www.instagram.com/", runScripts: "outside-only", pretendToBeVisual: true });
  const n = dom.window;
  windows.push(n);
  n.__instahush = {};
  n.__instahushNative = true;
  n.webkit = { messageHandlers: { hush: { postMessage: (m) => sent.push(m) } } };
  n.eval(SRC.replace("typeof module !== \"undefined\" && module.exports", "false"));
  await tick();
  assert.ok(n.document.documentElement.classList.contains("__ih-in"));
  assert.match(n.document.getElementById("__ih-style").textContent, /html\.__ih-in \.__ih-tabbar, html\.__ih-in \.__ih-tabbox \{ display: none/);
  assert.equal(sent.length, 1, "sent once, not on every scan");
  assert.equal(sent[0].profile, "/tonybxy/");
  n.__instahushApply({ hideStories: true });
  assert.match(n.document.getElementById("__ih-style").textContent, /__ih-tabbox \{ display: none/, "kept after a settings change");
});

test("logged-out page: no profile, reported as logged out, Instagram's bar stays", () => {
  const w = page(`<main><a href="/accounts/login/">Log in</a></main>
    <div id="bar"><div><a href="/"><svg></svg></a></div><div><a href="/direct/inbox/"><svg></svg></a></div><div><a href="/accounts/login/"><svg></svg></a></div></div>`, {});
  const st = hush.pageState(w.document);
  assert.equal(st.loggedIn, false);
  assert.equal(st.loggedOut, true);
  assert.equal(st.profile, "");
  assert.ok(!w.document.documentElement.classList.contains("__ih-in"));
});

test("logged-out tab bar (links through the login page) still gets the indigo tab", async () => {
  const w = page(`<main><a href="/accounts/login/">Log in</a></main>
    <div id="bar"><div><a id="home" href="/"><svg></svg></a></div>
      <div><a id="dm" href="/accounts/login/?next=%2Fdirect%2Finbox%2F"><svg></svg></a></div>
      <div><a id="me" href="/accounts/login/?next=%2Fprofile%2F"><svg></svg></a></div></div>`, {});
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok($("bar").classList.contains("__ih-tabbar"));
  assert.ok($("home").classList.contains("__ih-active"));
  assert.ok(!$("dm").classList.contains("__ih-active"));
});

test("unknown tab bar shape: falls back to the bar Hush evened out", async () => {
  const w = page(`<main></main><nav><div id="row"><div><a id="home" href="/"><svg></svg></a></div>
    <div><a href="/explore/"><svg></svg></a></div><div><a href="/reels/"><svg></svg></a></div>
    <div><a href="/inbox-somewhere/"><svg></svg></a></div></div></nav>`, {});
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.ok($("row").classList.contains("__ih-tabbar"));
  assert.ok($("home").classList.contains("__ih-active"));
});

test("app tab bar: preview flag (CI screenshots) gives the logged-in look", async () => {
  const dom = new JSDOM(`<!doctype html><html><head></head><body><main><a href="/accounts/login/">Log in</a></main></body></html>`,
    { url: "https://www.instagram.com/", runScripts: "outside-only", pretendToBeVisual: true });
  const n = dom.window;
  windows.push(n);
  n.__instahush = {}; n.__instahushNative = true; n.__instahushPreview = true;
  n.eval(SRC.replace("typeof module !== \"undefined\" && module.exports", "false"));
  await tick();
  assert.ok(n.document.documentElement.classList.contains("__ih-in"));
});

test("fresh logged-in load: the whole app root is never taken for the tab bar (blank page bug)", async () => {
  // Found on tony's account: the app root had few links and no height yet, so it
  // was marked as the tab bar and hidden, leaving a blank screen.
  const w = page(`<div id="mount"><header><a href="/">Instagram</a></header><main><div>Loading</div></main>
    <div id="bar"><a href="/explore/">e</a><a href="/direct/inbox/">d</a><a href="/me/">p</a></div></div>`, {});
  await tick();
  for (const id of ["mount"]) {
    const el = w.document.getElementById(id);
    assert.ok(!el.classList.contains("__ih-tabbar") && !el.classList.contains("__ih-tabbox"), id + " not taken as the tab bar");
  }
  assert.ok(!w.document.querySelector("main").closest(".__ih-tabbar, .__ih-tabbox, .__ih-hidden"), "page content never inside a hidden bar");
});

test("only runs on instagram.com and its subdomains", () => {
  for (const url of ["https://example.com/", "https://notinstagram.com/", "https://instagram.com.evil.example/", "https://www.facebook.com/"]) {
    const w = page("<main><article id='s'><span>Suggested for you</span></article></main>", {}, url);
    assert.equal(w.document.getElementById("__ih-style"), null, url + ": no style");
    assert.equal(typeof w.__instahushApply, "undefined", url + ": no hooks");
  }
  for (const url of ["https://instagram.com/", "https://www.instagram.com/", "https://help.instagram.com/"]) {
    const w = page("<main></main>", {}, url);
    assert.ok(w.document.getElementById("__ih-style"), url + ": style injected");
    assert.equal(typeof w.__instahushApply, "function", url);
  }
});

test("the style tag is only rewritten when the CSS changes", async () => {
  const w = page("<main><article><span>post</span></article></main>", {});
  await tick();
  const style = w.document.getElementById("__ih-style");
  const records = [];
  new w.MutationObserver((m) => records.push(...m)).observe(style, { childList: true, characterData: true, subtree: true });
  w.document.querySelector("main").appendChild(w.document.createElement("div"));
  await tick();
  w.__instahushApply({});
  await tick();
  assert.equal(records.length, 0, "unchanged CSS is not written again");
  w.__instahushApply({ hideStories: true });
  await tick();
  assert.ok(records.length > 0, "changed CSS is written");
  assert.match(style.textContent, /a\[href\^="\/stories\/"\]/);
});

test("typing in a text box doesn't rescan the page", async () => {
  const w = page(`<main><div contenteditable="true" id="ed"><p>hi</p></div><textarea id="ta"></textarea><input id="in"></main>`, {});
  await tick();
  const d = w.document;
  let calls = 0;
  const orig = d.querySelectorAll;
  d.querySelectorAll = function () { calls++; return orig.apply(this, arguments); };
  d.querySelector("#ed p").firstChild.data = "hello"; // characterData inside the editor
  const p = d.createElement("p"); p.textContent = "second line";
  d.getElementById("ed").appendChild(p); // childList inside the editor
  d.getElementById("ta").textContent = "draft";
  await tick();
  assert.equal(calls, 0, "no scan while typing");
  d.querySelector("main").appendChild(d.createElement("div"));
  await tick();
  assert.ok(calls > 0, "other page changes still scan");
});

test("activity bar is left alone outside the app and on other pages", async () => {
  const body = `<div id="head"><a href="/" aria-label="Back"><svg aria-label="Back"></svg></a><h1>Notifications</h1></div><main></main>`;
  const web = page(body, {}, "https://www.instagram.com/notifications/");
  const other = page(body, { nativeTabs: true }, "https://www.instagram.com/someone/");
  await tick();
  assert.ok(!web.document.getElementById("head").classList.contains("__ih-activityhead"));
  assert.ok(!other.document.getElementById("head").classList.contains("__ih-activityhead"));
});

function nativePage(body, url = "https://www.instagram.com/") {
  const dom = new JSDOM(`<!doctype html><html><head></head><body>${body}</body></html>`, {
    url, runScripts: "outside-only", pretendToBeVisual: true,
  });
  const sent = [];
  dom.window.__instahush = {};
  dom.window.__instahushNative = true;
  dom.window.webkit = { messageHandlers: { hush: { postMessage: (m) => sent.push(m) } } };
  dom.window.eval(SRC.replace("typeof module !== \"undefined\" && module.exports", "false"));
  windows.push(dom.window);
  return { w: dom.window, sent };
}

test("app photo picker: a file input asks the app instead of opening WebKit's menu", async () => {
  const { w, sent } = nativePage(`<form><input type="file" id="f" accept="image/jpeg,video/mp4" multiple><label for="f" id="l">Pick</label></form>`);
  const input = w.document.getElementById("f");
  input.click();
  assert.deepEqual(JSON.parse(JSON.stringify(sent.pop())), { pick: { accept: "image/jpeg,video/mp4", multiple: true } });
  w.document.getElementById("l").click();
  assert.ok(sent.pop().pick, "label tap asks too");
  // The chosen photo comes back in pieces and lands in the input, with a change event.
  let got = null, changed = 0;
  Object.defineProperty(input, "files", { configurable: true, get: () => got, set: (v) => { got = v; } });
  input.addEventListener("change", () => changed++);
  w.DataTransfer = function () { const list = []; this.items = { add: (f) => list.push(f) }; this.files = list; };
  const P = w.__instahushPicked;
  P.file(0, "photo1.jpg", "image/jpeg");
  P.add(0, Buffer.from("hel").toString("base64"));
  P.add(0, Buffer.from("lo!").toString("base64"));
  assert.equal(P.finish(), "done");
  assert.equal(changed, 1);
  assert.equal(got.length, 1);
  assert.equal(got[0].name, "photo1.jpg");
  assert.equal(got[0].type, "image/jpeg");
  assert.equal(got[0].size, 6);
});

test("app photo picker: off in a browser, and other inputs click as usual", () => {
  const w = page(`<input type="file" id="f">`);
  assert.equal(w.__instahushPicked, undefined);
  const { w: n, sent } = nativePage(`<input type="checkbox" id="c">`);
  n.document.getElementById("c").click();
  assert.ok(n.document.getElementById("c").checked);
  assert.equal(sent.filter((m) => m.pick).length, 0);
});



// tony's recording (19 Dec 15:38): on his profile's Following list, the
// "Suggested for you | See all" row was taken for a tab bar slot (See all goes
// to /explore/people/), so the whole list was turned into a row of columns.
const FOLLOW_LIST_PAGE = (n, m) => `<main><div id="list">
  <div id="search"><input placeholder="Search"></div>
  ${Array.from({ length: n }, (_, i) => `<div id="mine${i}"><a href="/friend${i}/"><img></a>
    <div><a href="/friend${i}/"><span>friend${i}</span></a><span>Friend ${i}</span></div>
    <div role="button" tabindex="0"><div>Following</div></div></div>`).join("")}
  <div id="sughead"><span>Suggested for you</span><a href="/explore/people/">See all</a></div>
  ${Array.from({ length: m }, (_, i) => `<div id="sug${i}"><a href="/other${i}/"><img></a>
    <div><a href="/other${i}/"><span>other${i}</span></a><span>Other ${i}</span><span>Followed by friend0</span></div>
    <div role="button" tabindex="0"><div>Follow</div></div></div>`).join("")}
</div></main>`;

test("tony (19 Dec): the Following list is never turned into columns; its suggestions go", async () => {
  for (const path of ["/tonybxy/following/", "/tonybxy/followers/"]) {
    const w = page(FOLLOW_LIST_PAGE(4, 3), {}, "https://www.instagram.com" + path);
    await tick();
    const $ = (id) => w.document.getElementById(id);
    assert.equal(w.document.querySelectorAll(".__ih-navrow").length, 0, path + ": no list made a nav row");
    for (let i = 0; i < 4; i++) assert.ok(!hidden($("mine" + i)), path + ": account " + i + " stays");
    for (const id of ["list", "search"]) assert.ok(!hidden($(id)), path + ": " + id + " stays");
    assert.ok(hidden($("sughead")), path + ": Suggested heading hidden");
    for (let i = 0; i < 3; i++) assert.ok(hidden($("sug" + i)), path + ": suggestion " + i + " hidden");
  }
});

test("tony (19 Dec): with suggestions shown, the Following list keeps them and stays a list", async () => {
  const w = page(FOLLOW_LIST_PAGE(4, 3), { hideSuggested: false }, "https://www.instagram.com/tonybxy/following/");
  await tick();
  const $ = (id) => w.document.getElementById(id);
  assert.equal(w.document.querySelectorAll(".__ih-navrow").length, 0);
  for (let i = 0; i < 3; i++) assert.ok(!hidden($("sug" + i)));
});

test("tony (19 Dec): Followers, Following and Likes open in the app's sheet, like Activity", async () => {
  const links = `<a id="fr" href="/tonybxy/followers/">248 followers</a><a id="fg" href="/tonybxy/following/">193 following</a>
    <a id="mu" href="/maya/followers/mutualOnly">Followed by</a><a id="lk" href="/p/ABC123/liked_by/">12 likes</a>
    <a id="lk2" href="/maya/p/ABC123/liked_by/">12 likes</a><a id="pr" href="/maya/">maya</a><a id="po" href="/p/ABC123/">post</a>
    <a id="ex" href="/explore/following/">x</a>`;
  const { w, sent } = nativePage(links, "https://www.instagram.com/tonybxy/");
  await tick();
  sent.length = 0;
  const click = (id) => {
    const e = new w.MouseEvent("click", { bubbles: true, cancelable: true });
    w.document.getElementById(id).dispatchEvent(e);
    return e.defaultPrevented;
  };
  for (const [id, href] of [["fr", "/tonybxy/followers/"], ["fg", "/tonybxy/following/"], ["mu", "/maya/followers/mutualOnly"],
    ["lk", "/p/ABC123/liked_by/"], ["lk2", "/maya/p/ABC123/liked_by/"]]) {
    assert.equal(click(id), true, id + " stays put");
    assert.equal(sent.pop().openList, "https://www.instagram.com" + href);
  }
  for (const id of ["pr", "po", "ex"]) {
    click(id);
    assert.ok(!sent.some((m) => m.openList), id + " is not a list");
  }
});

test("tony (19 Dec): inside a sheet, list links stay in the page", async () => {
  const dom = new JSDOM(`<!doctype html><html><head></head><body><a id="fg" href="/tonybxy/following/">Following</a></body></html>`,
    { url: "https://www.instagram.com/tonybxy/followers/", runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window, sent = [];
  w.__instahush = {}; w.__instahushNative = true; w.__instahushSheet = "list";
  w.webkit = { messageHandlers: { hush: { postMessage: (m) => sent.push(m) } } };
  w.eval(SRC.replace("typeof module !== \"undefined\" && module.exports", "false"));
  windows.push(w);
  await tick();
  assert.ok(w.document.documentElement.classList.contains("__ih-sheet"));
  const e = new w.MouseEvent("click", { bubbles: true, cancelable: true });
  w.document.getElementById("fg").dispatchEvent(e);
  assert.ok(!sent.some((m) => m.openList));
});
