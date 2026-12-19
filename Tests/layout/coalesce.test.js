// Scrolling the feed changes the page many times a frame. Once the page is
// ready, hush.js scans at most once a frame (requestAnimationFrame, which runs
// before the paint), so a reel added mid-scroll is still hidden before it is
// drawn, and a change made while the frame is being drawn is scanned at once.
// A tab out of sight (__instahushPause) is still in order when it comes back.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";
const { post, feedPage: page } = require("./pages");

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function load() {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, colorScheme: "dark" });
  const p = await ctx.newPage();
  const html = page(`<div id="feed">${post("p1", "pal")}</div>`);
  await p.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await p.addInitScript(`window.__instahush = {}; window.__instahushNative = true;`);
  await p.addInitScript(SRC);
  const errors = [];
  p.on("pageerror", (e) => errors.push(String(e)));
  await p.goto("https://www.instagram.com/");
  await p.waitForFunction(() => document.documentElement.classList.contains("__ih-ready"));
  return { ctx, page: p, errors };
}

// Adds reels in separate tasks over a few frames (so hush.js is in its frame
// loop), then checks right before the next paint, from a rAF asked for after
// the last change, and from inside a frame (changes made by a rAF callback).
const SCROLL = `(async () => {
  const feed = document.getElementById("feed");
  const reel = (id) => { const a = document.createElement("article"); a.id = id; a.style.height = "300px";
    a.innerHTML = '<a href="/reel/' + id + '/"><span>reel</span></a>'; return a; };
  const plain = (id) => { const a = document.createElement("article"); a.id = id; a.style.height = "300px";
    a.innerHTML = '<a href="/pal/"><span>pal</span></a>'; return a; };
  const shown = (id) => !document.getElementById(id).classList.contains("__ih-hidden") &&
    getComputedStyle(document.getElementById(id)).display !== "none";
  const task = () => new Promise((r) => setTimeout(r, 0));
  const frame = () => new Promise((r) => requestAnimationFrame(() => r()));
  const out = { painted: [], plainHidden: [] };
  let n = 0;
  for (let f = 0; f < 6; f++) {
    const ids = [];
    for (let k = 0; k < 4; k++) { const id = "r" + n++; feed.appendChild(reel(id)); ids.push(id); await task(); }
    const pid = "q" + n++; feed.appendChild(plain(pid));
    await new Promise((r) => requestAnimationFrame(() => {
      for (const id of ids) if (shown(id)) out.painted.push(id + " (frame " + f + ")");
      if (!shown(pid)) out.plainHidden.push(pid);
      // Added while the frame is drawn: must be handled before this paint too.
      const late = "z" + n++; feed.appendChild(reel(late));
      Promise.resolve().then(() => { if (shown(late)) out.painted.push(late + " (in frame " + f + ")"); r(); });
    }));
  }
  await frame();
  return out;
})()`;

test("after ready: reels added mid-scroll are hidden before every paint, posts stay", async () => {
  const { ctx, page: p, errors } = await load();
  const out = await p.evaluate(SCROLL);
  assert.deepEqual(out.painted, [], "no reel reached a paint");
  assert.deepEqual(out.plainHidden, [], "ordinary posts stay");
  assert.deepEqual(errors, []);
  await ctx.close();
});

test("paused (tab out of sight): changes are still handled, by the next frame or resume", async () => {
  const { ctx, page: p, errors } = await load();
  const before = await p.evaluate(() => {
    window.__instahushPause();
    const a = document.createElement("article"); a.id = "rz";
    a.innerHTML = '<a href="/reel/rz/"><span>reel</span></a>';
    document.getElementById("feed").appendChild(a);
    return new Promise((r) => Promise.resolve().then(() => {
      const sync = a.classList.contains("__ih-hidden");
      requestAnimationFrame(() => r({ sync, frame: a.classList.contains("__ih-hidden") }));
    }));
  });
  assert.equal(before.sync, false, "not scanned right away while paused");
  assert.equal(before.frame, true, "scanned before the next frame is drawn");
  const after = await p.evaluate(() => {
    const a = document.createElement("article"); a.id = "ry";
    a.innerHTML = '<a href="/reel/ry/"><span>reel</span></a>';
    document.getElementById("feed").appendChild(a);
    const res = window.__instahushResume();
    return { res, hidden: a.classList.contains("__ih-hidden") };
  });
  assert.deepEqual(after, { res: "scanned", hidden: true });
  assert.deepEqual(errors, []);
  await ctx.close();
});
