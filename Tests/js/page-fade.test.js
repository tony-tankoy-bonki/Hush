// Opening a profile from search and going Back (tony's recording, 19 Dec):
// the screen went blank, the profile drew in pieces, and Back sat blank for
// most of a second before "You're all caught up" popped in. He picked
// "Soft fade": the page stays hidden until the next one is drawn (or a short
// wait passes), then fades in; a feed that was caught up shows its card at once.
const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");

const SRC = fs
  .readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8")
  .replace('typeof module !== "undefined" && module.exports', "false");
const hush = require("../../Hush/Resources/hush.js");

const windows = [];
test.after(() => windows.forEach((w) => w.close()));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

async function load(url, { native = true, sheet, body = `<main><div id="feed"></div></main>` } = {}) {
  const dom = new JSDOM(`<!doctype html><html><head></head><body>${body}</body></html>`,
    { url, runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window;
  w.__instahush = {};
  if (sheet) w.__instahushSheet = sheet;
  w.__instahushNative = native;
  w.eval(SRC);
  windows.push(w);
  await wait(50);
  return w;
}
const has = (w, c) => w.document.documentElement.classList.contains(c);
const drawProfile = (w) => {
  w.document.querySelector("main").innerHTML =
    `<header><span>vopla.fr</span></header><section><span>16 posts 74 followers 1 following</span><p>Cherchez le plat, pas le resto.</p></section>`;
};

test("page fade: opening a profile hides the page at once, then fades in as soon as it is drawn", async () => {
  const w = await load("https://www.instagram.com/");
  w.history.pushState(null, "", "/vopla.fr/");
  assert.ok(has(w, "__ih-page-wait"), "hidden in the same tick as the route change: no blank or old feed");
  await wait(60);
  assert.ok(has(w, "__ih-page-wait"), "still hidden while Instagram hasn't drawn the profile");
  drawProfile(w);
  await wait(60);
  assert.ok(!has(w, "__ih-page-wait"));
  assert.ok(has(w, "__ih-page-in"), "fading in");
  await wait(hush.PAGE_FADE_IN + 120);
  assert.ok(!has(w, "__ih-page-in"), "the fade class goes once it has played");
});

test("page fade: never hidden longer than the short wait", async () => {
  const w = await load("https://www.instagram.com/");
  w.history.pushState(null, "", "/vopla.fr/");
  await wait(hush.PAGE_WAIT_MAX + 80);
  assert.ok(!has(w, "__ih-page-wait"));
});

test("page fade: Back to a caught-up Home shows the card at once, not after a blank second", async () => {
  const w = await load("https://www.instagram.com/");
  await wait(hush.EMPTY_FLOOR_MS + 400);
  w.__instahushResume();
  assert.ok(w.document.getElementById("__ih-empty"), "caught up first");
  const feed = w.document.querySelector("main").innerHTML;
  w.history.pushState(null, "", "/vopla.fr/");
  drawProfile(w);
  await wait(hush.PAGE_FADE_IN + 150);
  assert.equal(w.document.getElementById("__ih-empty"), null, "no card over the profile");
  w.history.back();
  await wait(5); // popstate
  w.document.querySelector("main").innerHTML = feed;
  await wait(120);
  assert.ok(w.document.getElementById("__ih-empty"), "card back within a frame or two");
  assert.ok(!has(w, "__ih-page-wait"), "and Home is already fading in, well before the wait runs out");
});

test("page fade: stories, chats and sheets are left alone", async () => {
  const w = await load("https://www.instagram.com/");
  w.history.pushState(null, "", "/stories/maya.k/3141592653/");
  assert.ok(!has(w, "__ih-page-wait"), "stories have their own fade");
  const d = await load("https://www.instagram.com/direct/inbox/");
  d.history.pushState(null, "", "/direct/t/1234/");
  assert.ok(!has(d, "__ih-page-wait"), "chat to chat");
  d.history.pushState(null, "", "/maya.k/");
  assert.ok(!has(d, "__ih-page-wait"), "leaving a chat keeps its own swipe");
  const s = await load("https://www.instagram.com/notifications/", { sheet: "activity" });
  s.history.pushState(null, "", "/maya.k/");
  assert.ok(!has(s, "__ih-page-wait"), "not inside a sheet");
  const q = await load("https://www.instagram.com/");
  q.history.replaceState(null, "", "/?variant=following");
  assert.ok(!has(q, "__ih-page-wait"), "same page, other feed: no fade");
  const off = await load("https://www.instagram.com/", { native: false });
  off.history.pushState(null, "", "/maya.k/");
  assert.ok(!has(off, "__ih-page-wait"), "only in the app");
});

test("page fade: the fade is opacity only with Reduce Motion", () => {
  const css = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
  assert.match(css, /prefers-reduced-motion: reduce\) \{ html\.__ih-page-in\.__ih-page-grow body \{ animation-name: __ihFadeIn/);
});

test("page fade: Back to Home without a caught-up card fades in once Home is drawn", async () => {
  const w = await load("https://www.instagram.com/");
  w.history.pushState(null, "", "/vopla.fr/");
  drawProfile(w);
  await wait(hush.PAGE_FADE_IN + 150);
  w.history.back();
  await wait(5); // popstate
  w.document.querySelector("main").innerHTML = `<div><span>maya.k shared a new photo from the weekend</span></div>`;
  await wait(90);
  assert.ok(!has(w, "__ih-page-wait"), "shown as soon as Home is drawn, not after the full wait");
});
