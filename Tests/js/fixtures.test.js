// Runs hush.js against hand-built pages shaped like logged-in Instagram mobile web.
// The fixtures are approximations (we can't fetch real logged-in HTML in CI).
// Replace them with saved real pages when possible: Safari Web Inspector > Copy outerHTML.
const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");

const SRC = fs
  .readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8")
  .replace('typeof module !== "undefined" && module.exports', "false");

const URLS = {
  "home.html": "https://www.instagram.com/",
  "profile.html": "https://www.instagram.com/someuser/",
  "dm-thread.html": "https://www.instagram.com/direct/t/1234567890/",
};
const ALL_OFF = {
  hideReels: false, hideExplore: false, hideSuggested: false,
  limitFeed: false, hideStories: false, followingFeed: false,
};

const windows = [];
test.after(() => windows.forEach((w) => w.close()));

const tick = () => new Promise((r) => setTimeout(r, 50));

async function load(fixture, settings, { runs = 1 } = {}) {
  const html = fs.readFileSync(path.join(__dirname, "fixtures", fixture), "utf8");
  const dom = new JSDOM(html, { url: URLS[fixture], runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window;
  if (settings !== undefined) w.__instahush = settings;
  for (let i = 0; i < runs; i++) w.eval(SRC);
  windows.push(w);
  await tick();
  return w;
}

// Hidden if the element or any ancestor has __ih-hidden or computes to display:none.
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
const navLink = (w, href) => q(w, `[data-fixture="bottom-nav"] a[href="${href}"]`);
const post = (w, n) => q(w, `[data-fixture-post="${n}"]`);

// ---------- Home feed ----------

test("home: Reels and Explore nav links hidden by default", async () => {
  const w = await load("home.html", {});
  assert.ok(isHidden(navLink(w, "/reels/")));
  assert.ok(isHidden(navLink(w, "/explore/")));
});

test("home: Home, Direct, Create and profile stay visible", async () => {
  const w = await load("home.html", {});
  assert.ok(!isHidden(navLink(w, "/")));
  assert.ok(!isHidden(navLink(w, "/direct/inbox/")));
  assert.ok(!isHidden(navLink(w, "/testuser/")));
  assert.ok(!isHidden(q(w, '[data-fixture="bottom-nav"] svg[aria-label="New post"]')));
});

test("home: 'Suggested for you' carousel hidden", async () => {
  const w = await load("home.html", {});
  assert.ok(isHidden(q(w, '[data-fixture="suggested-for-you"]')));
});

test("home: Reel posts in the feed hidden", async () => {
  const w = await load("home.html", {});
  assert.ok(isHidden(q(w, '[data-fixture="feed-reel"]')));
});

test("home: feed capped at feedLimit with one end card after the last visible post", async () => {
  const w = await load("home.html", { limitFeed: true, feedLimit: 20 });
  assert.ok(!isHidden(post(w, 1)));
  assert.ok(!isHidden(post(w, 20)));
  assert.ok(isHidden(post(w, 21)));
  assert.ok(isHidden(post(w, 30)));
  const cards = w.document.querySelectorAll("#__ih-endcard");
  assert.equal(cards.length, 1);
  assert.equal(cards[0].previousElementSibling, post(w, 20));
  assert.match(cards[0].textContent, /caught up/i);
});

test("home: the feed-reel and suggested items don't count toward the feed limit", async () => {
  const w = await load("home.html", { limitFeed: true, feedLimit: 5 });
  for (let i = 1; i <= 5; i++) assert.ok(!isHidden(post(w, i)), "post " + i);
  assert.ok(isHidden(post(w, 6)));
});

test("home: stories tray visible by default, hidden with hideStories", async () => {
  let w = await load("home.html", {});
  assert.ok(!isHidden(q(w, 'a[href="/stories/alice/"]')));
  w = await load("home.html", { hideStories: true });
  assert.ok(isHidden(q(w, 'a[href="/stories/alice/"]')));
});

test("home: everything visible with all toggles off, no end card", async () => {
  const w = await load("home.html", ALL_OFF);
  assert.ok(!isHidden(navLink(w, "/reels/")));
  assert.ok(!isHidden(navLink(w, "/explore/")));
  assert.ok(!isHidden(q(w, '[data-fixture="suggested-for-you"]')));
  assert.ok(!isHidden(q(w, '[data-fixture="feed-reel"]')));
  assert.ok(!isHidden(post(w, 30)));
  assert.equal(w.document.getElementById("__ih-endcard"), null);
});

test("home: each toggle works on its own", async () => {
  let w = await load("home.html", { ...ALL_OFF, hideReels: true });
  assert.ok(isHidden(navLink(w, "/reels/")));
  assert.ok(!isHidden(navLink(w, "/explore/")));
  assert.ok(!isHidden(q(w, '[data-fixture="suggested-for-you"]')));

  w = await load("home.html", { ...ALL_OFF, hideExplore: true });
  assert.ok(isHidden(navLink(w, "/explore/")));
  assert.ok(!isHidden(navLink(w, "/reels/")));

  w = await load("home.html", { ...ALL_OFF, hideSuggested: true });
  assert.ok(isHidden(q(w, '[data-fixture="suggested-for-you"]')));
  assert.ok(!isHidden(navLink(w, "/reels/")));
  assert.ok(!isHidden(post(w, 30)));

  w = await load("home.html", { ...ALL_OFF, limitFeed: true, feedLimit: 10 });
  assert.ok(isHidden(post(w, 11)));
  assert.ok(!isHidden(navLink(w, "/reels/")));
});

// Real Instagram puts unlabeled posts under a single "Suggested posts" header.
test("home: posts under the 'Suggested posts' header hidden even without the feed cap", async () => {
  const w = await load("home.html", { limitFeed: false });
  for (const el of w.document.querySelectorAll('[data-fixture-suggested="1"]')) assert.ok(isHidden(el));
  assert.ok(isHidden(q(w, '[data-fixture="suggested-posts-header"]')));
  assert.ok(!isHidden(post(w, 30)));
});

test("home: feed is not capped by default", async () => {
  const w = await load("home.html", {});
  assert.ok(!isHidden(post(w, 30)));
  assert.equal(w.document.getElementById("__ih-endcard"), null);
});

test("home: running the script twice keeps one style tag and one end card", async () => {
  const w = await load("home.html", { limitFeed: true }, { runs: 2 });
  assert.equal(w.document.querySelectorAll("#__ih-style").length, 1);
  assert.ok(w.document.querySelectorAll("#__ih-endcard").length <= 1);
});

test("home: content added later (infinite scroll) is handled", async () => {
  const w = await load("home.html", { limitFeed: true, feedLimit: 20 });
  const feed = q(w, '[data-fixture="feed"]');
  const late = w.document.createElement("article");
  late.id = "late";
  late.innerHTML = "<span>late post</span>";
  feed.appendChild(late);
  const lateSug = w.document.createElement("div");
  lateSug.id = "late-sug";
  lateSug.innerHTML = "<div><span>Suggested for you</span></div><div>acct</div>";
  feed.appendChild(lateSug);
  await tick();
  assert.ok(isHidden(w.document.getElementById("late")));
  assert.ok(isHidden(w.document.getElementById("late-sug")));
  assert.equal(w.document.querySelectorAll("#__ih-endcard").length, 1);
});

test("home: live update turns hiding off and back on", async () => {
  const w = await load("home.html", { limitFeed: true });
  w.__instahushApply(ALL_OFF);
  await tick();
  assert.ok(!isHidden(navLink(w, "/reels/")));
  assert.ok(!isHidden(q(w, '[data-fixture="suggested-for-you"]')));
  assert.ok(!isHidden(post(w, 30)));
  assert.equal(w.document.getElementById("__ih-endcard"), null);
  w.__instahushApply({ limitFeed: true });
  await tick();
  assert.ok(isHidden(navLink(w, "/reels/")));
  assert.ok(isHidden(post(w, 30)));
});

test("home: tapping a Reels link is cancelled, tapping a post is not", async () => {
  const w = await load("home.html", {});
  const tap = (el) => {
    const e = new w.MouseEvent("click", { bubbles: true, cancelable: true });
    el.dispatchEvent(e);
    return e.defaultPrevented;
  };
  assert.equal(tap(navLink(w, "/reels/")), true);
  assert.equal(tap(navLink(w, "/explore/")), true);
  assert.equal(tap(q(w, 'a[href="/p/POST1/"]')), false);
});

// ---------- Profile ----------

test("profile: Reels tab hidden, Posts and Tagged tabs visible", async () => {
  const w = await load("profile.html", {});
  assert.ok(isHidden(q(w, 'a[role="tab"][href="/someuser/reels/"]')));
  assert.ok(!isHidden(q(w, 'a[role="tab"][href="/someuser/"]')));
  assert.ok(!isHidden(q(w, 'a[role="tab"][href="/someuser/tagged/"]')));
});

test("profile: suggested accounts hidden, grid posts visible, no feed cap", async () => {
  const w = await load("profile.html", { feedLimit: 1 });
  assert.ok(isHidden(q(w, 'a[href="/similar_one/"]')));
  assert.ok(!isHidden(q(w, 'a[href="/p/G6/"]')));
  assert.equal(w.document.getElementById("__ih-endcard"), null);
});

// ---------- Direct messages ----------

test("dm: a reel someone sent still shows by default (allowSingleReels)", async () => {
  const w = await load("dm-thread.html", {});
  assert.ok(!isHidden(q(w, '[data-fixture="msg-reel"] a[href="/reel/abc/"]')));
  assert.ok(!isHidden(q(w, '[data-fixture="msg-post"]')));
});

test("dm: shared reel hidden when allowSingleReels is off, message row kept", async () => {
  const w = await load("dm-thread.html", { allowSingleReels: false });
  assert.ok(isHidden(q(w, '[data-fixture="msg-reel"] a[href="/reel/abc/"]')));
  assert.ok(!isHidden(q(w, '[data-fixture="msg-post"]')));
});

// ---------- Navigation ----------

test("opening a blocked page directly redirects home", async () => {
  const dom = new JSDOM("<!doctype html><html><head></head><body><main></main></body></html>", {
    url: "https://www.instagram.com/reels/", runScripts: "outside-only",
  });
  windows.push(dom.window);
  let replaced = null;
  // jsdom doesn't navigate; record the replace call instead.
  const loc = dom.window.location;
  try {
    Object.defineProperty(loc, "replace", { value: (u) => { replaced = u; }, configurable: true });
  } catch (e) {
    return; // location.replace not overridable in this jsdom version; covered by XCTest instead
  }
  dom.window.eval(SRC);
  assert.equal(replaced, "/");
});

test("replaceState to a blocked page lands on home instead", async () => {
  const w = await load("home.html", {});
  w.history.pushState({}, "", "/someuser/");
  w.history.replaceState({}, "", "/explore/");
  assert.equal(w.location.pathname, "/");
});

// ---------- Tab bar slots (layout itself is checked in a real browser in Tests/layout) ----------

test("home: hidden tabs take their whole slot with them, so no empty gap is left", async () => {
  const w = await load("home.html", {});
  const slotOf = (href) => navLink(w, href).parentElement;
  assert.ok(slotOf("/reels/").classList.contains("__ih-hidden"));
  assert.ok(slotOf("/explore/").classList.contains("__ih-hidden"));
  assert.ok(!slotOf("/").classList.contains("__ih-hidden"));
  assert.ok(slotOf("/").parentElement.classList.contains("__ih-navrow"));
});

test("home: tab bar slots come back when the toggles are turned off", async () => {
  const w = await load("home.html", {});
  w.__instahushApply(ALL_OFF);
  await tick();
  assert.ok(!navLink(w, "/reels/").parentElement.classList.contains("__ih-hidden"));
  assert.equal(w.document.querySelectorAll(".__ih-navrow").length, 0);
});

test("dm: a shared reel never collapses the message row as if it were a tab", async () => {
  const w = await load("dm-thread.html", { allowSingleReels: false });
  assert.ok(!isHidden(q(w, '[data-fixture="msg-reel"] .xavatar')));
});

// ---------- Ads ----------

test("home: sponsored posts hidden; a post that only mentions 'sponsored' in its caption is not", async () => {
  const w = await load("home.html", { hideAds: true });
  assert.ok(isHidden(q(w, '[data-fixture="ad-sponsored"]')));
  assert.ok(!isHidden(q(w, '[data-fixture="caption-mentions-ad"]')));
});

test("home: ads show again with Hide Ads off", async () => {
  const w = await load("home.html", { hideAds: false });
  assert.ok(!isHidden(q(w, '[data-fixture="ad-sponsored"]')));
});
