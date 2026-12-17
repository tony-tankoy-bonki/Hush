// Things friends send you in DMs (people who don't use InstaHush) must still open,
// with every hiding option on. Fixtures are hand-built approximations of Instagram
// mobile web; replace with saved real HTML when possible.
const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");
const hush = require("../../InstaHush/Resources/hush.js");

const SRC = fs
  .readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8")
  .replace('typeof module !== "undefined" && module.exports', "false");

// Everything that hides something is on. allowSingleReels keeps its default (on).
const ALL_ON = {
  hideReels: true, hideExplore: true, hideSuggested: true,
  limitFeed: true, feedLimit: 1, hideStories: true, followingFeed: true,
};

const windows = [];
test.after(() => windows.forEach((w) => w.close()));
const tick = () => new Promise((r) => setTimeout(r, 50));

async function load(fixture, url, settings = ALL_ON) {
  const html = fs.readFileSync(path.join(__dirname, "fixtures", fixture), "utf8");
  const dom = new JSDOM(html, { url, runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window;
  w.__instahush = settings;
  let redirectedTo = null;
  try {
    Object.defineProperty(w.location, "replace", { value: (u) => { redirectedTo = u; }, configurable: true });
  } catch (e) { /* older jsdom: redirect checks fall back to shouldBlockPath */ }
  w.eval(SRC);
  windows.push(w);
  await tick();
  return { w, redirected: () => redirectedTo };
}

function isHidden(el) {
  assert.ok(el, "element not found");
  const win = el.ownerDocument.defaultView;
  for (let n = el; n && n.nodeType === 1; n = n.parentElement) {
    if (n.classList.contains("__ih-hidden")) return true;
    if (win.getComputedStyle(n).display === "none") return true;
  }
  return false;
}
const q = (w, sel) => {
  const el = w.document.querySelector(sel);
  assert.ok(el, "selector not found: " + sel);
  return el;
};
function tapIsBlocked(w, el) {
  const e = new w.MouseEvent("click", { bubbles: true, cancelable: true });
  el.dispatchEvent(e);
  return e.defaultPrevented;
}

const DM = "https://www.instagram.com/direct/t/1234567890/";
const SHARED = ["msg-reel", "msg-reel-feedlink", "msg-post", "msg-carousel", "msg-story", "msg-story-reply"];

// ---------- In the DM thread ----------

test("dm: every shared reel, post and story is visible with all hiding on", async () => {
  const { w } = await load("dm-thread.html", DM);
  for (const id of SHARED) {
    const link = q(w, `[data-fixture="${id}"] a[href]`);
    assert.ok(!isHidden(link), `${id} (${link.getAttribute("href")}) is hidden`);
  }
});

test("dm: text messages and the composer are untouched", async () => {
  const { w } = await load("dm-thread.html", DM);
  assert.ok(!isHidden(q(w, '[data-fixture="msg-text-1"]')));
  assert.ok(!isHidden(q(w, '[data-fixture="msg-story-reply"] [dir="auto"]')));
  assert.ok(!isHidden(q(w, '[data-fixture="composer"] [role="textbox"]')));
  assert.equal(w.document.getElementById("__ih-endcard"), null, "feed cap must not touch DMs");
});

test("dm: tapping any shared item is allowed", async () => {
  const { w } = await load("dm-thread.html", DM);
  for (const id of SHARED) {
    const link = q(w, `[data-fixture="${id}"] a[href]`);
    assert.equal(tapIsBlocked(w, link), false, `${id} (${link.getAttribute("href")}) was blocked`);
  }
});

test("dm: a reel shared as a /reels/ID/ link opens as that single reel", async () => {
  const { w } = await load("dm-thread.html", DM);
  assert.equal(q(w, '[data-fixture="msg-reel-feedlink"] a').getAttribute("href"), "/reel/DEF456/");
});

test("dm: shared reel tapped before the page scan runs still opens", async () => {
  const html = fs.readFileSync(path.join(__dirname, "fixtures", "dm-thread.html"), "utf8");
  const dom = new JSDOM(html, { url: DM, runScripts: "outside-only" });
  windows.push(dom.window);
  dom.window.__instahush = ALL_ON;
  dom.window.eval(SRC); // no tick: the scan hasn't run yet
  const link = dom.window.document.querySelector('[data-fixture="msg-reel-feedlink"] a');
  assert.equal(tapIsBlocked(dom.window, link), false);
  assert.equal(link.getAttribute("href"), "/reel/DEF456/");
});

test("dm: with 'block reels sent to me' on, shared reels are hidden but posts and stories are not", async () => {
  const { w } = await load("dm-thread.html", DM, { ...ALL_ON, allowSingleReels: false });
  assert.ok(isHidden(q(w, '[data-fixture="msg-reel"] a')));
  assert.ok(!isHidden(q(w, '[data-fixture="msg-post"] a')));
  assert.ok(!isHidden(q(w, '[data-fixture="msg-story"] a')));
  assert.ok(!isHidden(q(w, '[data-fixture="msg-reel"] .xavatar')), "the message row itself stays");
});

// ---------- Opening what was shared ----------

test("reel page: a shared reel opens and plays, it is not hidden or redirected", async () => {
  const { w, redirected } = await load("reel.html", "https://www.instagram.com/reel/abc/");
  assert.equal(redirected(), null);
  assert.ok(!isHidden(q(w, '[data-fixture="the-reel"]')));
  assert.ok(!isHidden(q(w, '[data-fixture="player"] video')));
});

test("reel page: suggested reels under it are hidden, and you can't swipe into the Reels feed", async () => {
  const { w } = await load("reel.html", "https://www.instagram.com/reel/abc/");
  assert.ok(isHidden(q(w, '[data-fixture="more-reels"]')));
  w.history.pushState({}, "", "/reels/NEXT1/");
  assert.equal(w.location.pathname, "/reel/abc/");
});

test("story page: a story sent in DMs opens with Hide Stories on", async () => {
  const { w, redirected } = await load("story.html", "https://www.instagram.com/stories/someone/3141592653/");
  assert.equal(redirected(), null);
  assert.ok(!isHidden(q(w, '[data-fixture="story-media"] video')));
  assert.ok(!isHidden(q(w, '[data-fixture="story-header"]')));
  assert.ok(!isHidden(q(w, '[data-fixture="story-reply"] [role="textbox"]')), "you can reply to it");
});

test("story page: going back to the feed brings the stories tray rule back", async () => {
  const { w } = await load("story.html", "https://www.instagram.com/stories/someone/3141592653/");
  assert.ok(w.document.documentElement.classList.contains("__ih-viewing-story"));
  w.history.pushState({}, "", "/");
  await tick();
  assert.ok(!w.document.documentElement.classList.contains("__ih-viewing-story"));
});

test("post page: a shared post opens with all hiding on", async () => {
  // A plain post page is one article; the feed cap and Reels rules must not hide it.
  const dom = new JSDOM(
    `<!doctype html><html><head></head><body><main><article id="p"><a href="/someone/">someone</a>
     <img alt="Photo by someone" src="data:,"><a href="/p/xyz/"><time>2h</time></a></article></main></body></html>`,
    { url: "https://www.instagram.com/p/xyz/", runScripts: "outside-only", pretendToBeVisual: true });
  windows.push(dom.window);
  dom.window.__instahush = ALL_ON;
  dom.window.eval(SRC);
  await tick();
  assert.ok(!isHidden(dom.window.document.getElementById("p")));
});

// ---------- Path rules (same as the app's URLBlocker) ----------

test("paths: shared items are never blocked with all hiding on", () => {
  for (const p of ["/reel/abc/", "/p/xyz/", "/stories/someone/3141592653/", "/stories/testuser/2718281828/",
                   "/direct/inbox/", "/direct/t/1234567890/"]) {
    assert.equal(hush.shouldBlockPath(p, ALL_ON), false, p);
  }
  assert.equal(hush.shouldBlockPath("/reels/DEF456/", ALL_ON), true, "the Reels feed itself stays blocked");
});

// ---------- Ads ----------

test("reel page: a friend's shared reel that is a paid partnership still shows (Hide Ads is for the feed)", async () => {
  const { w } = await load("reel.html", "https://www.instagram.com/reel/abc/", { ...ALL_ON, hideAds: true });
  assert.ok(!isHidden(q(w, '[data-fixture="the-reel"]')));
});
