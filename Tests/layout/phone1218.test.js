// tony's phone test of build-50201073582-1 (18 Dec 2026, IMG_0484-0489):
// - Signed-out welcome page ("Open Instagram", "Log In or Sign Up") must read
//   as signed out, so the app shows no +, heart, settings or tab bar.
// - "Use the app" banner sat just above Instagram's (hidden) bottom bar and
//   stayed visible on the caught-up screen and profiles.
// - The comment box floated above an empty strip (room kept for that bar).
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";

const BAR = `<div id="barbox" style="position:fixed;bottom:0;left:0;right:0;height:50px;display:flex">
<a href="/"><svg aria-label="Home"></svg></a><a href="/direct/inbox/"><svg aria-label="Direct"></svg></a><a href="/tester/"><img alt="" style="width:26px;height:26px"></a></div>`;
const doc = (body) => `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{margin:0;font:14px -apple-system,system-ui,sans-serif;background:#000;color:#fff} svg{width:24px;height:24px}</style></head>
<body><div id="root"><section>${body}</section></div></body></html>`;

// Hand-built from IMG_0484 (made-up structure, real wording).
const LANDING = doc(`<main role="main" style="height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center">
  <div><span>English (UK)</span></div>
  <div><span>Share everyday moments with your close friends.</span></div>
  <a href="https://apps.apple.com/app/instagram/id389801252" role="link"><div>Open Instagram</div></a>
  <div><div role="button" tabindex="0"><span>Log In</span></div><span> or </span><div role="button" tabindex="0"><span>Sign Up</span></div></div>
  <div><span>from</span><span>Meta</span></div></main>`);

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function load(html, url) {
  const ctx = await browser.newContext({ viewport: { width: 402, height: 720 }, colorScheme: "dark" });
  const p = await ctx.newPage();
  await p.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await p.addInitScript(`window.__sent = []; window.webkit = { messageHandlers: { hush: { postMessage: (m) => window.__sent.push(m) } } };
    window.__instahush = {}; window.__instahushNative = true;`);
  await p.addInitScript(SRC);
  await p.goto(url);
  await p.waitForTimeout(400);
  return { ctx, page: p };
}
const lastState = (p) => p.evaluate(() => {
  const s = window.__sent.filter((m) => m && typeof m === "object" && "loggedOut" in m);
  return s.length ? s[s.length - 1] : null;
});

test("signed-out welcome page reads as signed out (no Hush buttons or tab bar)", async () => {
  const { ctx, page: p } = await load(LANDING, "https://www.instagram.com/");
  const st = await lastState(p);
  assert.ok(st, "state reported to the app");
  assert.equal(st.loggedOut, true);
  assert.equal(st.loggedIn, false);
  assert.equal(await p.evaluate(() => document.documentElement.classList.contains("__ih-in")), false);
  await ctx.close();
});

test("a signed-in page that happens to say 'Log in' somewhere stays signed in", async () => {
  const html = doc(`<main role="main"><article style="height:400px"><span>pal</span><span>Log in</span></article></main>${BAR}`);
  const { ctx, page: p } = await load(html, "https://www.instagram.com/");
  const st = await lastState(p);
  assert.equal(st.loggedIn, true);
  assert.equal(st.loggedOut, false);
  await ctx.close();
});

for (const where of ["https://www.instagram.com/", "https://www.instagram.com/tester/"]) {
  test(`"Use the app" banner above Instagram's bottom bar is hidden (${where})`, async () => {
    const html = doc(`<main role="main" style="height:900px"><article style="height:300px"><span>tester</span></article></main>
      <div id="banner" style="position:fixed;left:0;right:0;bottom:50px;height:64px;display:flex;align-items:center;justify-content:center">
        <a href="https://apps.apple.com/app/instagram/id389801252"><span>Use the app</span></a><div role="button" aria-label="Close">✕</div></div>${BAR}`);
    const { ctx, page: p } = await load(html, where);
    assert.equal(await p.$eval("#banner", (e) => e.getBoundingClientRect().height), 0, "banner hidden");
    await p.evaluate(() => document.body.appendChild(document.createElement("i")));
    await p.waitForTimeout(250);
    assert.equal(await p.$eval("#banner", (e) => e.getBoundingClientRect().height), 0, "stays hidden");
    await ctx.close();
  });
}

test("comment box sits on the bottom, not above an empty strip", async () => {
  const html = doc(`<main role="main" style="height:600px"><div><h1>Comments</h1><span>No comments yet.</span></div></main>
    <div id="composer" style="position:fixed;left:0;right:0;bottom:50px;height:56px;display:flex">
      <img alt="" style="width:32px;height:32px"><textarea placeholder="Add a comment…"></textarea></div>${BAR}`);
  const { ctx, page: p } = await load(html, "https://www.instagram.com/p/abc/comments/");
  const r = await p.$eval("#composer", (e) => ({ bottom: e.getBoundingClientRect().bottom, vh: innerHeight }));
  assert.equal(Math.round(r.bottom), r.vh, "composer at the very bottom");
  await ctx.close();
});

test("a composer already at the bottom is left alone", async () => {
  const html = doc(`<main role="main" style="height:600px"></main>
    <div id="composer" style="position:fixed;left:0;right:0;bottom:0;height:56px"><textarea></textarea></div>${BAR}`);
  const { ctx, page: p } = await load(html, "https://www.instagram.com/p/abc/comments/");
  assert.equal(await p.$eval("#composer", (e) => e.classList.contains("__ih-bottom0")), false);
  await ctx.close();
});
