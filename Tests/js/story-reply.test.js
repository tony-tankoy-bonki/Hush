// A story you opened (tony, 19 Dec, mockup A): the app's tab bar steps aside
// (TabsModel.viewingStory) and Instagram's reply row becomes Hush's filled
// "Reply to name…" pill. Hand-built approximation of the story reply row.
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
const tick = () => new Promise((r) => setTimeout(r, 50));

const ROW = `<!doctype html><html><head></head><body><section>
  <div id="media"><video aria-label="Story by maya.k"></video></div>
  <form id="row"><div id="frame" style="border: 1.5px solid rgb(199,199,204); border-radius: 22px">
    <div><textarea id="box" placeholder="Send message"></textarea></div></div>
    <button id="like"><svg aria-label="Like"></svg></button><button id="send"><svg aria-label="Share"></svg></button>
  </form></section></body></html>`;

async function load(url, native = true, html = ROW) {
  const dom = new JSDOM(html, { url, runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window;
  w.__instahush = {};
  w.__instahushNative = native;
  w.eval(SRC);
  windows.push(w);
  await tick();
  return w;
}
const $ = (w, id) => w.document.getElementById(id);
const css = (w) => w.document.getElementById("__ih-style").textContent;

test("story reply: the outlined frame becomes Hush's pill", async () => {
  const w = await load("https://www.instagram.com/stories/maya.k/3141592653/");
  assert.ok($(w, "frame").classList.contains("__ih-replypill"));
  assert.ok(!$(w, "box").classList.contains("__ih-replypill"), "only one element is the pill");
  assert.match(css(w), /\.__ih-replypill \{ border: none !important;/);
});

test("story reply: the box says who you're replying to", async () => {
  const w = await load("https://www.instagram.com/stories/maya.k/3141592653/");
  assert.equal($(w, "box").getAttribute("placeholder"), "Reply to maya.k\u2026");
});

test("story reply: heart, send and the story itself are untouched", async () => {
  const w = await load("https://www.instagram.com/stories/maya.k/3141592653/");
  for (const id of ["like", "send", "media", "row"]) assert.equal($(w, id).className, "", id);
});

test("story reply: a highlight keeps Instagram's own wording", async () => {
  const w = await load("https://www.instagram.com/stories/highlights/1789/");
  assert.equal($(w, "box").getAttribute("placeholder"), "Send message");
  assert.ok($(w, "frame").classList.contains("__ih-replypill"));
});

test("story reply: a contenteditable box with no frame is styled itself", async () => {
  const w = await load("https://www.instagram.com/stories/someone/1/", true,
    `<!doctype html><html><head></head><body><div><div id="box" role="textbox" contenteditable="true" aria-label="Reply to someone..."></div></div></body></html>`);
  assert.ok($(w, "box").classList.contains("__ih-replypill"));
});

test("story reply: chats and the feed are never touched", async () => {
  for (const url of ["https://www.instagram.com/direct/t/123/", "https://www.instagram.com/"]) {
    const w = await load(url);
    assert.ok(!w.document.querySelector(".__ih-replypill"), url);
    assert.equal($(w, "box").getAttribute("placeholder"), "Send message", url);
  }
});

test("story reply: without the app's tab bar nothing changes", async () => {
  const w = await load("https://www.instagram.com/stories/maya.k/3141592653/", false);
  assert.ok(!w.document.querySelector(".__ih-replypill"));
  assert.doesNotMatch(css(w), /__ih-replypill/);
});
