// Opening a page from the app (search, Activity, lists, Home tab) without a
// full reload: tony's recording (19 Dec) showed Instagram's logo screen on
// every tap from search and again on the way back.
const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");

const windows = [];
test.after(() => windows.forEach((w) => w.close()));

function page(body, url = "https://www.instagram.com/?variant=following") {
  const dom = new JSDOM(`<!doctype html><html><head><title>Instagram</title></head><body>${body}</body></html>`, {
    url, runScripts: "outside-only", pretendToBeVisual: true,
  });
  dom.window.__instahush = {};
  dom.window.eval(SRC.replace("typeof module !== \"undefined\" && module.exports", "false"));
  windows.push(dom.window);
  return dom.window;
}

const FEED = `<main><div id="feed">You're all caught up with the people you follow today</div></main>
  <div class="tabs"><a id="home" href="/">Home</a><a href="/direct/inbox/">DM</a><a href="/me/">Me</a></div>`;

test("a link Instagram drew for the page is tapped, not loaded", () => {
  const w = page(FEED, "https://www.instagram.com/neymarjr/");
  let clicked = 0;
  w.document.getElementById("home").addEventListener("click", (e) => { clicked++; e.preventDefault(); });
  assert.strictEqual(w.__instahushGo("/"), "clicked");
  assert.strictEqual(clicked, 1);
});

test("same page does nothing; other sites and blocked pages load as before", () => {
  const w = page(FEED);
  assert.strictEqual(w.__instahushGo("/?variant=following"), "same");
  assert.strictEqual(w.__instahushGo("//evil.example/"), "missing");
  assert.strictEqual(w.__instahushGo("https://evil.example/"), "missing");
  assert.strictEqual(w.__instahushGo("/reels/"), "missing");
  assert.strictEqual(w.__instahushGo(null), "missing");
});

test("no link: the address changes in place and Instagram's router is told", () => {
  const w = page(FEED);
  let pops = 0;
  w.addEventListener("popstate", () => pops++);
  const before = w.history.length;
  assert.strictEqual(w.__instahushGo("/neymarjr/"), "routed");
  assert.strictEqual(w.location.pathname, "/neymarjr/");
  assert.strictEqual(w.history.length, before + 1);
  assert.ok(pops >= 1);
});

test("router drew the new page: the check says ok", () => {
  const w = page(FEED);
  w.__instahushGo("/neymarjr/");
  const main = w.document.querySelector("main");
  main.innerHTML = "<header><h2>neymarjr</h2></header><div>6,145 posts 239m followers</div>";
  w.document.title = "Neymar Jr (@neymarjr) • Instagram photos and videos";
  assert.strictEqual(w.__instahushGoCheck(false), "ok");
  assert.strictEqual(w.__instahushGoCheck(true), "ok", "nothing left to check");
});

test("router started but title not yet named: waits, then content is enough", () => {
  const w = page(FEED);
  w.__instahushGo("/?variant=favorites");
  w.document.querySelector("main").innerHTML = "<div>Favourites feed with some posts in it</div>";
  assert.strictEqual(w.__instahushGoCheck(false), "waiting");
  assert.strictEqual(w.__instahushGoCheck(true), "ok");
});

test("Hush's own element in the page coming and going is not a page change", () => {
  const w = page(FEED);
  w.__instahushGo("/neymarjr/");
  const card = w.document.createElement("div");
  card.id = "__ih-own";
  w.document.querySelector("main").appendChild(card);
  assert.notStrictEqual(w.__instahushGoCheck(false), "ok");
});

test("router ignored it: waits (Instagram may keep the old page while loading), then loads in full once", () => {
  const w = page(FEED);
  w.__instahushGo("/neymarjr/");
  assert.strictEqual(w.__instahushGoCheck(false), "waiting");
  assert.strictEqual(w.__instahushGoCheck(false), "waiting");
  // (jsdom can't navigate; the full load itself is WebKit's.)
  assert.strictEqual(w.__instahushGoCheck(true), "reloaded");
  assert.strictEqual(w.__instahushGoCheck(true), "ok", "only once");
});

test("profile to profile redrawn in the same boxes still counts as opened", () => {
  const w = page(`<main><div id="p">alice profile 10 posts 20 followers</div></main>`, "https://www.instagram.com/alice/");
  w.document.title = "Alice (@alice) • Instagram photos and videos";
  w.__instahushGo("/neymarjr/");
  w.document.getElementById("p").textContent = "neymarjr profile 6,145 posts 239m followers";
  w.document.title = "Neymar Jr (@neymarjr) • Instagram photos and videos";
  assert.strictEqual(w.__instahushGoCheck(false), "ok");
});

test("an unread count in the title is not a new page", () => {
  const w = page(`<div id="chats">Inbox with chats listed here</div>`, "https://www.instagram.com/direct/inbox/");
  w.document.title = "Inbox • Direct";
  w.__instahushGo("/direct/t/123/");
  w.document.title = "(2) Inbox • Direct";
  assert.strictEqual(w.__instahushGoCheck(false), "waiting");
});

test("a tapped link that did nothing is checked too", () => {
  const w = page(FEED, "https://www.instagram.com/neymarjr/");
  w.document.getElementById("home").addEventListener("click", (e) => e.preventDefault());
  assert.strictEqual(w.__instahushGo("/"), "clicked");
  // Still on the profile: the link went nowhere, so the page loads in full.
  assert.strictEqual(w.__instahushGoCheck(false), "waiting");
  assert.strictEqual(w.__instahushGoCheck(true), "reloaded");
});

test("a tapped link that worked is left alone", () => {
  const w = page(FEED, "https://www.instagram.com/neymarjr/");
  w.document.getElementById("home").addEventListener("click", (e) => { e.preventDefault(); w.history.pushState({}, "", "/"); });
  assert.strictEqual(w.__instahushGo("/"), "clicked");
  w.document.querySelector("main").innerHTML = "<div>the feed is drawn here with posts</div>";
  assert.strictEqual(w.__instahushGoCheck(true), "ok");
});

test("you went elsewhere meanwhile: nothing more is done", () => {
  const w = page(FEED);
  w.__instahushGo("/neymarjr/");
  w.history.pushState(null, "", "/direct/inbox/");
  assert.strictEqual(w.__instahushGoCheck(true), "ok");
});

test("links inside posts and dialogs are never tapped for the app", () => {
  const w = page(`<main><article><a id="inpost" href="/neymarjr/">n</a></article><div>Lots of feed text here for the test</div></main>`);
  let clicked = 0;
  w.document.getElementById("inpost").addEventListener("click", (e) => { clicked++; e.preventDefault(); });
  assert.strictEqual(w.__instahushGo("/neymarjr/"), "routed");
  assert.strictEqual(clicked, 0);
});
