// tony's phone (18 Dec, screen recording 18:03): after logging out, Instagram
// showed its saved-profile chooser ("tonybxy / Continue / Use another profile
// / Create new account / Meta") at "/" with Hush's signed-in bar and tab bar
// still up, then Meta's "Log in to your Meta Account" password page, which
// Hush's old "You're all caught up" card covered a second later: no way to
// sign in. Neither page has a login link or a name="password" box.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";

const doc = (body) => `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{margin:0;font:14px -apple-system,system-ui,sans-serif;background:#000;color:#fff} svg{width:24px;height:24px}</style></head>
<body><div id="root"><section>${body}</section></div></body></html>`;
const BAR = `<div style="position:fixed;bottom:0;left:0;right:0;height:50px;display:flex">
<a href="/"><svg aria-label="Home"></svg></a><a href="/direct/inbox/"><svg aria-label="Direct"></svg></a><a href="/tester/"><img alt="" style="width:26px;height:26px"></a></div>`;

// Hand-built from the recording's stills (made-up structure, real wording).
const CHOOSER = doc(`<main role="main" style="display:flex;flex-direction:column;align-items:center;padding-top:40px">
  <svg aria-label="Instagram"></svg>
  <img alt="tonybxy's profile picture" style="width:108px;height:108px;border-radius:50%">
  <span>tonybxy</span>
  <div role="button" tabindex="0" style="width:90%;height:28px;background:#0064e0"><div>Continue</div></div>
  <div role="button" tabindex="0"><span>Use another profile</span></div>
  <div style="height:80px"></div>
  <div role="button" tabindex="0" style="width:90%;border:1px solid #0064e0"><span>Create new account</span></div>
  <div><span>Meta</span></div></main>`);
const META_PASSWORD = doc(`<main role="main" style="padding:12px">
  <div role="button" tabindex="0" aria-label="Back"><svg></svg></div>
  <h2>Log in to your Meta Account</h2>
  <span>Log in to use your profiles, including tonybxy.</span>
  <div><span>Meta Account</span><span>tonybxy</span><img alt="" style="width:24px;height:24px"></div>
  <input type="password" name="pass" aria-label="Password">
  <div role="button" tabindex="0"><span>Log in</span></div>
  <div role="button" tabindex="0"><span>Try another way</span></div></main>`);
// The same page before its form is drawn: only the title.
const META_TITLE_ONLY = doc(`<main role="main" style="padding:12px"><h2>Log in to your Meta Account</h2>
  <div style="height:40px;background:#222"></div></main>`);
const EMPTY_FEED = doc(`<main role="main"><div style="height:600px"></div></main>${BAR}`);
const CHANGE_PASSWORD = doc(`<main role="main"><h2>Change password</h2>
  <input type="password" name="cppOldPassword"><input type="password" name="cppNewPassword"></main>`);

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

// Signed in last time (the app's hint), like right after tapping Log out.
async function open(pages) {
  const ctx = await browser.newContext({ viewport: { width: 402, height: 720 }, colorScheme: "dark" });
  const p = await ctx.newPage();
  const loads = [];
  await p.route("https://www.instagram.com/**", (r) => {
    const u = new URL(r.request().url());
    if (r.request().isNavigationRequest()) loads.push(u.pathname + u.search);
    const html = pages[u.pathname];
    return html ? r.fulfill({ status: 200, contentType: "text/html", body: html }) : r.fulfill({ status: 404, body: "" });
  });
  await p.addInitScript(`window.__sent = []; window.webkit = { messageHandlers: { hush: { postMessage: (m) => window.__sent.push(m) } } };
    window.__instahush = {}; window.__instahushNative = true; window.__instahushLoggedIn = true;`);
  await p.addInitScript(SRC);
  return { ctx, page: p, loads };
}
const lastState = (p) => p.evaluate(() => {
  const s = window.__sent.filter((m) => m && typeof m === "object" && "loggedOut" in m);
  return s.length ? s[s.length - 1] : null;
});
const signedInLook = (p) => p.evaluate(() => document.documentElement.classList.contains("__ih-in"));

for (const [name, html] of [["the saved-profile chooser", CHOOSER], ["Meta's password page", META_PASSWORD], ["Meta's password page before its form", META_TITLE_ONLY]]) {
  test(`${name} at "/" reads as signed out, Instagram's own page shown`, async () => {
    const { ctx, page: p, loads } = await open({ "/": html });
    await p.goto("https://www.instagram.com/");
    await p.waitForTimeout(3600); // past an empty feed's settle (2.5s floor)
    const st = await lastState(p);
    assert.equal(st && st.loggedOut, true, "reported signed out, so the app drops its tab bar and signed-in buttons");
    assert.equal(st.loggedIn, false);
    assert.equal(await p.$("#__ih-empty"), null, "nothing of Hush's over it");
    assert.equal(await signedInLook(p), false, "Instagram's own page shows, not the signed-in look");
    assert.equal(st.signIn, true, "a way in: the app never reloads over it");
    assert.deepEqual(loads, ["/"], "a way in already: not sent anywhere else");
    await ctx.close();
  });
}

test("signed in with an empty feed, the moon still lifts once it has settled", async () => {
  const { ctx, page: p } = await open({ "/": EMPTY_FEED });
  await p.goto("https://www.instagram.com/");
  await p.waitForTimeout(3600);
  assert.equal((await lastState(p)).loggedIn, true);
  assert.ok(await p.evaluate(() => window.__sent.some((m) => m && m.ready === true)), "ready sent to the app");
  assert.equal(await p.$("#__ih-empty"), null, "no card of Hush's");
  await ctx.close();
});

test("signed in, the change-password page is not taken for a sign-in form", async () => {
  const { ctx, page: p, loads } = await open({ "/accounts/password/change/": CHANGE_PASSWORD });
  await p.goto("https://www.instagram.com/accounts/password/change/");
  await p.waitForTimeout(500);
  const st = await lastState(p);
  assert.equal(st && st.loggedOut, false);
  assert.deepEqual(loads, ["/accounts/password/change/"]);
  await ctx.close();
});

// tony's phone (18 Dec 20:30): signed in on Meta's password page, then landed
// back on the login screen. A signed-out page on the way (any path, no app
// sheet) must never be sent to the login form: only the app sheet's dead end is.
test("a signed-out step while signing in (no app sheet) is never sent to the login form", async () => {
  const step = doc(`<main role="main"><h2>Check your notifications</h2>
    <a href="/accounts/login/"><span>Log in another way</span></a><div style="height:300px"></div></main>`);
  const { ctx, page: p, loads } = await open({ "/auth_platform/codeentry/": step });
  await p.goto("https://www.instagram.com/auth_platform/codeentry/");
  await p.waitForTimeout(600);
  assert.deepEqual(loads, ["/auth_platform/codeentry/"]);
  await ctx.close();
});

test("signed in, the feed reports no sign-in screen", async () => {
  const { ctx, page: p } = await open({ "/": EMPTY_FEED });
  await p.goto("https://www.instagram.com/");
  await p.waitForTimeout(400);
  assert.equal((await lastState(p)).signIn, false);
  await ctx.close();
});
