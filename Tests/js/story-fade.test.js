// Opening a story (tony's recording, 19 Dec: "looks flashy"; he picked
// "Soft fade in"). The feed used to cut to Instagram's black frame with a
// spinner, then the story popped in. Now the page stays hidden until the story
// can be shown (or a short wait passes) and fades in; closing fades back in.
const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");

const SRC = fs
  .readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8")
  .replace('typeof module !== "undefined" && module.exports', "false");

const windows = [];
test.after(() => windows.forEach((w) => w.close()));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

const PAGE = `<!doctype html><html><head></head><body><main><article><img src="data:,"></article></main></body></html>`;

async function load(url, native = true) {
  const dom = new JSDOM(PAGE, { url, runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window;
  w.__instahush = {};
  w.__instahushNative = native;
  w.eval(SRC);
  windows.push(w);
  await wait(50);
  return w;
}
const has = (w, c) => w.document.documentElement.classList.contains(c);
const css = (w) => w.document.getElementById("__ih-style").textContent;

test("story fade: opening a story hides the page at once (no black frame or spinner), then fades it in", async () => {
  const w = await load("https://www.instagram.com/");
  w.history.pushState(null, "", "/stories/maya.k/3141592653/");
  assert.ok(has(w, "__ih-story-wait"), "hidden in the same tick as the route change");
  await wait(520);
  assert.ok(!has(w, "__ih-story-wait"), "never hidden longer than the wait");
  assert.ok(has(w, "__ih-story-pop"), "fading in");
  await wait(400);
  assert.ok(!has(w, "__ih-story-pop"), "the fade class goes once it has played");
});

test("story fade: shows as soon as the story's video has a frame", async () => {
  const w = await load("https://www.instagram.com/");
  w.history.pushState(null, "", "/stories/maya.k/3141592653/");
  const v = w.document.createElement("video");
  Object.defineProperty(v, "readyState", { value: 4 });
  v.getBoundingClientRect = () => ({ width: w.innerWidth, height: 600, top: 0, left: 0, right: w.innerWidth, bottom: 600 });
  w.document.body.appendChild(v);
  await wait(90);
  assert.ok(!has(w, "__ih-story-wait"));
  assert.ok(has(w, "__ih-story-pop"));
});

test("story fade: a feed post still on the page doesn't count as the story", async () => {
  const w = await load("https://www.instagram.com/");
  const img = w.document.querySelector("article img");
  Object.defineProperty(img, "complete", { value: true });
  Object.defineProperty(img, "naturalWidth", { value: 1080 });
  img.getBoundingClientRect = () => ({ width: w.innerWidth, height: 600, top: 0, left: 0, right: w.innerWidth, bottom: 600 });
  w.history.pushState(null, "", "/stories/maya.k/3141592653/");
  await wait(90);
  assert.ok(has(w, "__ih-story-wait"), "still waiting for the story itself");
});

test("story fade: closing the story fades the feed back in", async () => {
  const w = await load("https://www.instagram.com/");
  w.history.pushState(null, "", "/stories/maya.k/3141592653/");
  w.history.back();
  await wait(30);
  assert.ok(!has(w, "__ih-story-wait"), "never left hidden");
  assert.ok(has(w, "__ih-story-back"));
  await wait(320);
  assert.ok(!has(w, "__ih-story-back"));
});

test("story fade: moving to the next story, or loading straight into one, never hides the page", async () => {
  const w = await load("https://www.instagram.com/stories/maya.k/1/");
  assert.ok(!has(w, "__ih-story-wait"), "loaded on a story (the moon covers that)");
  w.history.pushState(null, "", "/stories/sam/2/");
  assert.ok(!has(w, "__ih-story-wait"), "story to story");
});

test("story fade: Reduce Motion fades without the grow; outside the app nothing changes", async () => {
  const w = await load("https://www.instagram.com/");
  assert.match(css(w), /prefers-reduced-motion: reduce\) \{ html\.__ih-story-pop body \{ animation-name: __ihFadeIn; \}/);
  const plain = await load("https://www.instagram.com/", false);
  plain.history.pushState(null, "", "/stories/maya.k/3141592653/");
  assert.ok(!has(plain, "__ih-story-wait"));
  assert.doesNotMatch(css(plain), /__ih-story/);
});
