// tony's phone (18 Dec): logged out of Instagram and back in, Hush showed a
// signed-out PROFILE (/tonybxy/, "0 followers 0 following") under Instagram's
// sheet "See full profile in the app / Use the app to see more about tonybxy.
// / Open Instagram / Sign up": no login form, no tab bar, stuck. Signed out on
// such a page, hush.js hides the sheet and goes to the login form, once.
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

const PROFILE = `<main role="main"><header style="display:flex;gap:12px;padding:12px">
    <img alt="tonybxy's profile picture" style="width:77px;height:77px">
    <div><h2>tonybxy</h2><span>Tony</span>
    <ul><li><span>0</span> followers</li><li><span>0</span> following</li></ul></div></header>
  <div style="height:600px"></div></main>`;
// The sheet, hand-built from the phone's screenshot (made-up structure, real wording).
const SHEET = `<div id="sheet" style="position:fixed;inset:0;background:rgba(0,0,0,.6)">
  <div role="dialog" style="position:absolute;left:0;right:0;bottom:0;height:300px;background:#262626">
    <div><span>See full profile in the app</span></div>
    <div><span>Use the app to see more about tonybxy.</span></div>
    <a href="https://apps.apple.com/app/instagram/id389801252"><div>Open Instagram</div></a>
    <div role="button" tabindex="0"><span>Sign up</span></div></div></div>`;
// Signed out, Instagram's own top row: "Log in" / "Sign up".
const SIGNED_OUT_ROW = `<div style="display:flex;justify-content:space-between;height:44px">
  <a href="/accounts/login/?next=%2Ftonybxy%2F"><div>Log in</div></a><a href="/accounts/emailsignup/">Sign up</a></div>`;

const SIGNED_OUT_PROFILE = doc(SIGNED_OUT_ROW + PROFILE + SHEET);
// The sheet alone: no login link, its buttons are plain buttons.
const SHEET_ONLY_PROFILE = doc(PROFILE + SHEET);
const LOGIN = doc(`<main role="main"><form><input name="username"><input name="password" type="password">
  <button type="submit">Log in</button></form><a href="/accounts/emailsignup/">Sign up</a></main>`);
const LANDING = doc(`<main role="main" style="height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center">
  <div><span>Share everyday moments with your close friends.</span></div>
  <a href="https://apps.apple.com/app/instagram/id389801252" role="link"><div>Open Instagram</div></a>
  <div><div role="button" tabindex="0"><span>Log In</span></div><span> or </span><div role="button" tabindex="0"><span>Sign Up</span></div></div>
  <div><span>from</span><span>Meta</span></div></main>`);
const SIGNED_IN_PROFILE = doc(`<main role="main"><header style="display:flex;gap:12px;padding:12px">
    <img alt="" style="width:77px;height:77px"><div><h2>pal</h2>
    <span>Sign up for my newsletter / log in</span><div><span>Log in</span></div><div><span>Sign up</span></div>
    <ul><li><span>12</span> followers</li><li><span>40</span> following</li></ul></div></header>
  <article style="height:400px"><span>pal</span><span>New post. Log in to my site to read more.</span></article></main>${BAR}`);

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

// pages: path -> html. The login page is served (or held, so the page that
// asked for it stays to be looked at). Every page load is recorded.
async function open(pages, { holdLogin = false, init = "" } = {}) {
  const ctx = await browser.newContext({ viewport: { width: 402, height: 720 }, colorScheme: "dark" });
  const p = await ctx.newPage();
  const loads = [];
  await p.route("https://www.instagram.com/**", (r) => {
    const u = new URL(r.request().url());
    if (r.request().isNavigationRequest()) loads.push(u.pathname + u.search);
    // 204: the browser keeps the page it is on.
    if (u.pathname === "/accounts/login/" && holdLogin) return r.fulfill({ status: 204, body: "" });
    const html = pages[u.pathname] || (u.pathname === "/accounts/login/" ? LOGIN : null);
    return html ? r.fulfill({ status: 200, contentType: "text/html", body: html }) : r.fulfill({ status: 404, body: "" });
  });
  await p.addInitScript(`window.__sent = []; window.webkit = { messageHandlers: { hush: { postMessage: (m) => window.__sent.push(m) } } };
    window.__instahush = {}; window.__instahushNative = true; ${init}`);
  await p.addInitScript(SRC);
  return { ctx, page: p, loads };
}
const LOGIN_LOAD = "/accounts/login/?next=%2F";
const lastState = (p) => p.evaluate(() => {
  const s = window.__sent.filter((m) => m && typeof m === "object" && "loggedOut" in m);
  return s.length ? s[s.length - 1] : null;
});

for (const [name, html] of [["with Instagram's Log in / Sign up row", SIGNED_OUT_PROFILE], ["the sheet alone", SHEET_ONLY_PROFILE]]) {
  test(`signed-out profile under the "See full profile in the app" sheet goes to the login form (${name})`, async () => {
    const { ctx, page: p, loads } = await open({ "/tonybxy/": html }, { holdLogin: true });
    // (The redirect cuts the load short: wait for the page to arrive, not to finish.)
    await p.goto("https://www.instagram.com/tonybxy/", { waitUntil: "commit" });
    await p.waitForTimeout(700);
    assert.deepEqual(loads, ["/tonybxy/", LOGIN_LOAD], "one trip to the login form");
    assert.equal(await p.$eval("#sheet", (e) => e.getBoundingClientRect().height), 0, "the sheet is hidden");
    const st = await lastState(p);
    assert.equal(st.loggedOut, true, "reported signed out");
    assert.equal(st.loggedIn, false);
    await ctx.close();
  });
}

test("the redirect lands on the login form and stays there", async () => {
  const { ctx, page: p, loads } = await open({ "/tonybxy/": SIGNED_OUT_PROFILE });
  await Promise.all([p.waitForURL("**/accounts/login/?next=%2F"), p.goto("https://www.instagram.com/tonybxy/")]);
  await p.waitForTimeout(500);
  assert.deepEqual(loads, ["/tonybxy/", LOGIN_LOAD]);
  assert.equal(new URL(p.url()).pathname, "/accounts/login/");
  await ctx.close();
});

test("loop guard: the same signed-out page again within 10s is not sent to the login form twice", async () => {
  const { ctx, page: p, loads } = await open({ "/tonybxy/": SIGNED_OUT_PROFILE });
  await Promise.all([p.waitForURL("**/accounts/login/?next=%2F"), p.goto("https://www.instagram.com/tonybxy/")]);
  await p.goto("https://www.instagram.com/tonybxy/");
  await p.waitForTimeout(600);
  assert.deepEqual(loads, ["/tonybxy/", LOGIN_LOAD, "/tonybxy/"], "no second redirect");
  assert.equal(new URL(p.url()).pathname, "/tonybxy/");
  assert.equal(await p.$eval("#sheet", (e) => e.getBoundingClientRect().height), 0, "the sheet stays hidden");
  await ctx.close();
});

test("signed in, a profile whose bio says 'Sign up for my newsletter / log in' stays put", async () => {
  const { ctx, page: p, loads } = await open({ "/pal/": SIGNED_IN_PROFILE });
  await p.goto("https://www.instagram.com/pal/");
  await p.waitForTimeout(500);
  assert.deepEqual(loads, ["/pal/"]);
  const st = await lastState(p);
  assert.equal(st.loggedIn, true);
  assert.equal(st.loggedOut, false);
  await ctx.close();
});

test("signed in, a 'See full profile in the app' line in a post is left alone", async () => {
  const html = doc(`<main role="main"><article style="height:400px"><span>pal</span>
    <div><span>See full profile in the app</span></div></article></main>${BAR}`);
  const { ctx, page: p, loads } = await open({ "/": html });
  await p.goto("https://www.instagram.com/");
  await p.waitForTimeout(500);
  assert.deepEqual(loads, ["/"]);
  assert.equal((await lastState(p)).loggedIn, true);
  await ctx.close();
});

test("the login form itself is never redirected", async () => {
  const { ctx, page: p, loads } = await open({});
  await p.goto("https://www.instagram.com/accounts/login/");
  await p.waitForTimeout(500);
  assert.deepEqual(loads, ["/accounts/login/"]);
  assert.equal((await lastState(p)).loggedOut, true);
  await ctx.close();
});

test("a challenge page is never redirected", async () => {
  const html = doc(SIGNED_OUT_ROW + `<main role="main"><h2>Help us confirm it's you</h2><div style="height:300px"></div></main>`);
  const { ctx, page: p, loads } = await open({ "/challenge/abc/": html });
  await p.goto("https://www.instagram.com/challenge/abc/");
  await p.waitForTimeout(500);
  assert.deepEqual(loads, ["/challenge/abc/"]);
  await ctx.close();
});

test("a signed-out page that already shows a login form is not redirected (login in progress)", async () => {
  const html = doc(PROFILE.replace("</main>", `<form><input name="username"><input name="password" type="password"></form></main>`));
  const { ctx, page: p, loads } = await open({ "/tonybxy/": html });
  await p.goto("https://www.instagram.com/tonybxy/");
  await p.waitForTimeout(500);
  assert.deepEqual(loads, ["/tonybxy/"]);
  await ctx.close();
});

test("the welcome page ('/' with Log In and Sign Up) is not redirected", async () => {
  const { ctx, page: p, loads } = await open({ "/": LANDING });
  await p.goto("https://www.instagram.com/");
  await p.waitForTimeout(500);
  assert.deepEqual(loads, ["/"]);
  assert.equal((await lastState(p)).loggedOut, true);
  await ctx.close();
});

test("the Activity sheet's web view never redirects (the app drops it when signed out)", async () => {
  const { ctx, page: p, loads } = await open({ "/notifications/": SIGNED_OUT_PROFILE }, { init: 'window.__instahushSheet = "activity";' });
  await p.goto("https://www.instagram.com/notifications/");
  await p.waitForTimeout(500);
  assert.deepEqual(loads, ["/notifications/"]);
  await ctx.close();
});
