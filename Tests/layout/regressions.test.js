// Regression tests for bugs tony reported (see Tests/REGRESSIONS.md) that no
// other test covered. Same loading pattern as feedgap.test.js: Instagram's real
// logged-in shape, served locally, with hush.js injected as the app does.
// HUSH_JS points the tests at another copy of hush.js (e.g. from the commit
// before a fix) to check that each one fails there.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(process.env.HUSH_JS || path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";

const post = (id, user) => `<article id="${id}" style="height:620px"><div class="hd" style="height:54px;display:flex;align-items:center">` +
  `<a href="/${user}/"><img alt="" style="width:32px;height:32px;border-radius:50%;background:#555"></a><a href="/${user}/"><span>${user}</span></a></div>` +
  `<img alt="" style="width:100%;height:400px;background:#333"><div><span>Liked by pal</span></div></article>`;
// Real logged-in shape (checked on tony's account): section > nav(45) > div(45)
// > fixed header with the + (<a href="#">) and heart, then main, then the
// bottom tab bar. `mainStyle` lets a test add what Instagram puts on main.
const page = (feed, mainStyle = "") => `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{margin:0;font:14px -apple-system,system-ui,sans-serif;background:#000;color:#fff} svg{width:24px;height:24px}</style></head><body>
<div id="root"><section>
<nav style="position:relative;height:45px"><div style="position:relative;height:45px">
<header style="position:fixed;top:0;left:0;right:0;height:44px;display:flex;z-index:1"><div style="display:flex;flex:1;align-items:center;justify-content:space-between;height:44px">
<h1><div><div role="button">Following</div></div></h1>
<div style="display:flex;height:48px"><a href="#" role="link" id="plus"><svg aria-label="Create"></svg></a><a href="/notifications/" role="link" id="heart"><svg aria-label="Notifications"></svg></a></div>
</div></header></div></nav>
<main role="main" style="${mainStyle}">${feed}</main>
<div id="barbox" style="position:fixed;bottom:0;left:0;right:0;height:50px;display:flex">
<a href="/"><svg aria-label="Home"></svg></a><a href="/direct/inbox/"><svg aria-label="Direct"></svg></a><a href="/tester/"><img alt="" style="width:26px;height:26px"></a></div>
</section></div></body></html>`;
const FEED = `<div>${post("p1", "tonybxy")}${post("p2", "pal")}</div>`;

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function load(html, { settings = {}, url = "https://www.instagram.com/", native = true, init = "" } = {}) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, colorScheme: "dark", hasTouch: true });
  const p = await ctx.newPage();
  await p.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  if (init) await p.addInitScript(init);
  await p.addInitScript(`window.__instahush = ${JSON.stringify(settings)}; window.__instahushNative = ${native};`);
  await p.addInitScript(SRC);
  const errors = [];
  p.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
  await p.goto(url);
  return { ctx, page: p, errors };
}
async function settle(p) {
  await p.waitForTimeout(400);
  for (let k = 0; k < 2; k++) {
    await p.evaluate(() => document.body.appendChild(document.createElement("i")));
    await p.waitForTimeout(200);
  }
}
// The page reports "logged in" to the app through this handler; the app then
// shows its own tab bar. Messages sent to it are kept in window.__sent.
const FAKE_APP = `window.__sent = []; window.webkit = { messageHandlers: { hush: { postMessage: (m) => window.__sent.push(m) } } };`;

test("tony's account (17 Dec, c1bf006 + a438ef8): the Hush bar's + sends Instagram a full tap and never jumps to /#", async () => {
  const { ctx, page: p } = await load(page(FEED), { init: FAKE_APP });
  await settle(p);
  const got = await p.evaluate(() => {
    const seen = [];
    const plus = document.getElementById("plus");
    for (const t of ["pointerdown", "pointerup", "mousedown", "mouseup", "touchstart", "touchend", "click"]) plus.addEventListener(t, () => seen.push(t));
    const result = window.__instahushAction("create");
    // Only where the engine can actually build a touch (desktop WebKit has the
    // constructors but throws without a touch screen).
    let touch = false;
    try { new TouchEvent("touchstart", { touches: [new Touch({ identifier: 9, target: plus })] }); touch = true; } catch (e) {}
    return { result, seen, touch };
  });
  assert.equal(got.result, "clicked");
  // Instagram's + menu doesn't open on a bare click(): it needs the presses too.
  for (const t of ["pointerdown", "mousedown", "pointerup", "mouseup", "click"]) assert.ok(got.seen.includes(t), t + " sent: " + got.seen);
  assert.equal(got.seen[got.seen.length - 1], "click", "click comes last");
  // Instagram's touch path opens the photo picker (where the engine has touch events).
  if (got.touch) for (const t of ["touchstart", "touchend"]) assert.ok(got.seen.includes(t), t + " sent: " + got.seen);
  await p.waitForTimeout(100);
  assert.ok(!(await p.evaluate(() => location.href)).endsWith("#"), "no jump to /# (an extra Back step)");
  await ctx.close();
});

test("tony's account (17 Dec, a438ef8): no room kept under the feed for Instagram's hidden bottom bar", async () => {
  // Instagram keeps a margin under main for its bottom bar; the app hides that bar.
  const { ctx, page: p } = await load(page(FEED, "margin-bottom:50px"), { init: FAKE_APP });
  await settle(p);
  assert.ok(await p.$eval("#barbox", (e) => e.getBoundingClientRect().height === 0), "Instagram's bar is hidden in the app");
  assert.equal(await p.$eval("main", (e) => getComputedStyle(e).marginBottom), "0px");
  const extra = await p.evaluate(() => document.scrollingElement.scrollHeight - (document.querySelector("main").getBoundingClientRect().bottom + scrollY));
  assert.ok(extra <= 1, "the page ends at the last post, no empty scroll: " + extra + "px");
  await ctx.close();
});

test("tony's account (17 Dec, a438ef8): the caught-up screen's Messages button opens the app's Messages tab", async () => {
  const { ctx, page: p } = await load(page("<div></div>"), { url: "https://www.instagram.com/?variant=following", init: FAKE_APP });
  await p.waitForSelector("#__ih-empty a.__ih-btn", { timeout: 5000 });
  await p.click("#__ih-empty a.__ih-btn");
  await p.waitForTimeout(200);
  assert.deepEqual(await p.evaluate(() => window.__sent.filter((m) => m.openTab)), [{ openTab: "messages" }]);
  assert.equal(await p.evaluate(() => location.pathname), "/", "Home tab stays on the feed (no chat list inside Home)");
  await ctx.close();
});

test("first phone install (17 Dec, 0beeeee): a 'Suggested for you' strip in a feed without <article>s never blanks the feed", async () => {
  const div = (i) => `<div class="post" style="height:600px"><a href="/pal${i}/">pal${i}</a><img alt="" style="display:block;width:100%;height:400px;background:#333"></div>`;
  const html = `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"></head><body style="margin:0">
    <div id="root"><div id="feed">${div(1)}${div(2)}<div id="sugg" style="height:220px"><span>Suggested for you</span><div style="height:180px"></div></div>${div(3)}</div></div></body></html>`;
  const { ctx, page: p } = await load(html, { native: false });
  await settle(p);
  assert.equal(await p.$eval("#sugg", (e) => e.getBoundingClientRect().height), 0, "the strip is hidden");
  assert.ok((await p.$eval("#feed", (e) => e.getBoundingClientRect().height)) >= 1800, "the posts around it stay");
  await ctx.close();
});

test("first phone install (17 Dec, 0beeeee): a reel post that Instagram adds (e.g. back on a tab) is hidden before it can paint", async () => {
  const { ctx, page: p } = await load(page(FEED));
  await settle(p);
  const hiddenBeforePaint = await p.evaluate(async () => {
    document.querySelector("main > div").insertAdjacentHTML("beforeend",
      '<article id="late" style="height:620px"><a href="/reel/abc/"><img alt="" style="width:100%;height:400px"></a></article>');
    await Promise.resolve(); // page scripts' microtasks only: no frame has been drawn yet
    return document.getElementById("late").getBoundingClientRect().height === 0;
  });
  assert.ok(hiddenBeforePaint, "hidden in the same task it was added");
  await ctx.close();
});
