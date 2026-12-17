// tony's real home feed: "For you" header, a "More accounts" list and For-you posts
// from accounts he doesn't follow. With suggestions hidden it must read "Following",
// hide all of that, and show one "You're all caught up" screen (never while loading
// or when logged out). Fixture is a hand-built approximation of his screen recording.
const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");
const { EMPTY_DELAY_MS } = require("../../InstaHush/Resources/hush.js");

const SRC = fs
  .readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8")
  .replace('typeof module !== "undefined" && module.exports', "false");
const FIX = fs.readFileSync(path.join(__dirname, "fixtures/home-foryou.html"), "utf8");

const windows = [];
test.after(() => windows.forEach((w) => w.close()));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const AFTER_DELAY = EMPTY_DELAY_MS + 200;

function load(html = FIX, settings = {}, url = "https://www.instagram.com/") {
  const dom = new JSDOM(html, { url, runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window;
  w.__instahush = settings;
  w.eval(SRC);
  windows.push(w);
  return w;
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
const q = (w, sel) => w.document.querySelector(sel);

test("header 'For you' reads 'Following' with suggestions hidden", async () => {
  const w = load();
  await wait(50);
  assert.match(q(w, '[data-fixture="feed-switcher"]').textContent, /^Following$/);
});

test("header keeps 'For you' when suggestions are shown", async () => {
  const w = load(FIX, { hideSuggested: false });
  await wait(50);
  assert.match(q(w, '[data-fixture="feed-switcher"]').textContent, /For you/);
});

test("'More accounts' list and For-you posts from strangers are hidden; header and tab bar stay", async () => {
  const w = load();
  await wait(50);
  assert.ok(isHidden(q(w, '[data-fixture="more-accounts"]')));
  assert.ok(isHidden(q(w, '[data-fixture="foryou-1"]')), "Follow as div[role=button]");
  assert.ok(isHidden(q(w, '[data-fixture="foryou-2"]')), "Follow as <button>");
  assert.ok(!isHidden(q(w, '[data-fixture="feed-header"]')));
  assert.ok(!isHidden(q(w, '[data-fixture="bottom-nav"] a[href="/"]')));
  assert.ok(!isHidden(q(w, '[data-fixture="bottom-nav"] a[href="/direct/inbox/"]')));
});

test("caught-up screen waits while the feed may still be loading, then shows once", async () => {
  const w = load();
  await wait(50);
  assert.equal(q(w, "#__ih-empty"), null, "must not flash before the delay");
  await wait(AFTER_DELAY);
  const cards = w.document.querySelectorAll("#__ih-empty");
  assert.equal(cards.length, 1);
  assert.match(cards[0].textContent, /all caught up/i);
  assert.ok(cards[0].querySelector('a[href="/direct/inbox/"]'), "Messages link");
  assert.ok(cards[0].querySelector('a[href="/"]'), "Refresh link");
});

test("caught-up screen goes away when a post from someone you follow arrives", async () => {
  const w = load();
  await wait(AFTER_DELAY);
  assert.ok(q(w, "#__ih-empty"));
  const a = w.document.createElement("article");
  a.innerHTML = '<a href="/friend/"><span>friend</span></a><a href="/p/F1/"><img alt="Photo by friend"></a>';
  q(w, '[data-fixture="feed"]').appendChild(a);
  await wait(100);
  assert.equal(q(w, "#__ih-empty"), null);
  assert.ok(!isHidden(a));
});

test("no caught-up screen when the feed has posts from people you follow", async () => {
  const html = FIX.replace('<div data-fixture="feed">',
    '<div data-fixture="feed"><article data-fixture="friend"><a href="/friend/"><span>friend</span></a></article>');
  const w = load(html);
  await wait(AFTER_DELAY);
  assert.equal(q(w, "#__ih-empty"), null);
  assert.ok(!isHidden(q(w, '[data-fixture="friend"]')));
});

test("no caught-up screen on the login page", async () => {
  const w = load(`<!doctype html><html><head></head><body><main>
    <form><input name="username"><input name="password" type="password"><button>Log in</button></form>
    <a href="/accounts/emailsignup/">Sign up</a></main></body></html>`);
  await wait(AFTER_DELAY);
  assert.equal(q(w, "#__ih-empty"), null);
});

test("no caught-up screen and no hiding of Follow buttons off the home feed", async () => {
  const w = load(FIX, {}, "https://www.instagram.com/stranger_one/");
  await wait(AFTER_DELAY);
  assert.equal(q(w, "#__ih-empty"), null);
  assert.ok(!isHidden(q(w, '[data-fixture="foryou-2"] button')));
});
