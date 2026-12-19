// tony's phone, 18 Dec 2026 (cold launch): our moon vanished while Instagram
// still showed its own splash (big logo, "from Meta") and then a grey
// skeleton. hush.js now says `ready` ({ready: true}, and class __ih-ready on
// <html>) only when the page has real content: a post (or, on an empty
// feed, the page having settled), list rows, a profile, the signed-out welcome page. The splash is hidden.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const ACTIVITY = fs.readFileSync(path.join(__dirname, "activity.html"), "utf8");
const { feedPage, post } = require("./pages");
const ENGINE = process.env.BROWSER || "webkit";

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function load(html, url, { sheet = false, wait = 400 } = {}) {
  const ctx = await browser.newContext({ viewport: { width: 402, height: 720 }, colorScheme: "dark" });
  const p = await ctx.newPage();
  await p.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await p.addInitScript(`window.__sent = []; window.webkit = { messageHandlers: { hush: { postMessage: (m) => window.__sent.push(m) } } };
    window.__instahush = {}; window.__instahushNative = true;${sheet ? ' window.__instahushSheet = "activity";' : ""}`);
  await p.addInitScript(SRC);
  const errors = [];
  p.on("pageerror", (e) => errors.push(String(e)));
  await p.goto(url);
  await p.waitForTimeout(wait);
  return { ctx, page: p, errors };
}
const HOME = "https://www.instagram.com/";
const readyCount = (p) => p.evaluate(() => window.__sent.filter((m) => m.ready === true).length);
const readyClass = (p) => p.evaluate(() => document.documentElement.classList.contains("__ih-ready"));
const shown = (p, sel) => p.$eval(sel, (e) => getComputedStyle(e).visibility !== "hidden" && e.getBoundingClientRect().width > 0);

// Instagram's splash: a big logo in the middle, "from Meta" near the bottom.
const SPLASH = `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{margin:0;background:#000;color:#fff;font:14px system-ui}</style></head><body><div id="root"><div id="splash" style="position:fixed;inset:0;background:#000">
<div style="position:absolute;top:50%;left:50%;margin:-40px 0 0 -40px"><svg id="logo" aria-label="Instagram" style="width:80px;height:80px"></svg></div>
<div id="meta" style="position:absolute;bottom:40px;left:0;right:0;text-align:center"><span>from</span> <span>Meta</span></div></div></div></body></html>`;
const SPLASH_ONE_LINE = SPLASH.replace('<span>from</span> <span>Meta</span>', "<span>from Meta</span>");
const SPLASH_META_LOGO = SPLASH.replace('<span>from</span> <span>Meta</span>', '<span>from</span><svg aria-label="Meta" style="width:60px;height:20px"></svg>');

for (const [name, html] of [["from Meta in one line", SPLASH_ONE_LINE], ["from and a Meta logo", SPLASH_META_LOGO]]) {
  test(`splash (${name}): not ready, and Instagram's splash is hidden`, async () => {
    const { ctx, page: p, errors } = await load(html, HOME, { wait: 600 });
    assert.equal(await readyCount(p), 0);
    assert.equal(await readyClass(p), false);
    assert.equal(await shown(p, "#splash"), false, "splash hidden");
    assert.ok(await p.$$eval(".__ih-splash", (l) => l.length) > 0, "marked");
    assert.deepEqual(errors, []);
    await ctx.close();
  });
}

test("a lone big Instagram logo (no 'from Meta' yet) is not ready and is hidden", async () => {
  const html = SPLASH.replace(/<div id="meta".*<\/div><\/div><\/div><\/body>/, "</div></div></body>");
  const { ctx, page: p } = await load(html, HOME);
  assert.equal(await readyCount(p), 0);
  assert.equal(await shown(p, "#splash"), false);
  await ctx.close();
});

test("splash, then the skeleton, then the feed: ready only with the first post, splash stays gone", async () => {
  const { ctx, page: p, errors } = await load(SPLASH_ONE_LINE, HOME);
  assert.equal(await readyCount(p), 0);
  // The skeleton: grey boxes and the stories tray, no post yet.
  await p.evaluate(() => {
    document.body.innerHTML = '<div id="root"><section><main role="main"><div id="sk" style="height:600px">' +
      '<div style="height:90px;background:#222;margin:8px"></div><div style="height:400px;background:#222;margin:8px"></div></div></main></section></div>';
  });
  await p.waitForTimeout(300);
  assert.equal(await readyCount(p), 0, "skeleton is not ready");
  assert.equal(await readyClass(p), false);
  await p.evaluate(() => { document.querySelector("#sk").innerHTML = '<article id="p1" style="height:500px"><a href="/pal/"><span>pal</span></a><img alt="" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7" style="width:100%;height:300px"></article>'; });
  await p.waitForTimeout(300);
  assert.equal(await readyCount(p), 1);
  assert.equal(await readyClass(p), true);
  assert.equal(await p.$$eval(".__ih-splash", (l) => l.length), 0, "no splash marked any more");
  assert.deepEqual(errors, []);
  await ctx.close();
});

test("feed with a post: ready, said once, even as the page keeps changing", async () => {
  const { ctx, page: p } = await load(feedPage(post("p1", "pal") + post("p2", "kit")), HOME);
  assert.equal(await readyCount(p), 1);
  assert.equal(await readyClass(p), true);
  await p.evaluate(() => document.querySelector("main").insertAdjacentHTML("beforeend", "<div>more</div>"));
  await p.waitForTimeout(200);
  assert.equal(await readyCount(p), 1, "once per page");
  await ctx.close();
});

test("feed skeleton (stories tray, grey boxes, tab bar): not ready", async () => {
  const sk = '<div style="display:flex;gap:8px;padding:8px"><a href="/pal/"><span>pal</span></a><a href="/kit/"><span>kit</span></a></div>' +
    '<div style="height:500px;background:#222;margin:8px"></div>';
  const { ctx, page: p } = await load(feedPage(sk), HOME, { wait: 800 });
  assert.equal(await readyCount(p), 0);
  assert.equal(await readyClass(p), false);
  await ctx.close();
});

test("empty feed: ready once the page has settled, not before, with no card", async () => {
  const { ctx, page: p } = await load(feedPage("<div></div>"), HOME, { wait: 500 });
  assert.equal(await readyCount(p), 0, "still waiting");
  await p.waitForTimeout(3600);
  assert.equal(await p.$("#__ih-empty"), null, "no card of Hush's");
  assert.equal(await readyCount(p), 1);
  assert.equal(await readyClass(p), true);
  await ctx.close();
});

test("signed-out welcome page (logo, Log In, Sign Up, 'from Meta' footer): ready, nothing hidden", async () => {
  const html = `<!doctype html><html><body style="margin:0;background:#000;color:#fff"><div id="root">
    <div id="top"><svg id="logo" aria-label="Instagram" style="width:80px;height:80px"></svg></div>
    <button>Log in</button><button>Sign up</button>
    <div id="foot"><span>from Meta</span></div></div></body></html>`;
  const { ctx, page: p } = await load(html, HOME);
  assert.equal(await readyCount(p), 1);
  assert.equal(await shown(p, "#logo"), true);
  assert.equal(await shown(p, "#foot"), true);
  await ctx.close();
});

test("login form page: ready", async () => {
  const html = '<!doctype html><body style="background:#000"><svg aria-label="Instagram" style="width:80px;height:80px"></svg><form><input name="username"><input name="password" type="password"><button>Log in</button></form></body>';
  const { ctx, page: p } = await load(html, "https://www.instagram.com/accounts/login/");
  assert.equal(await readyCount(p), 1);
  await ctx.close();
});

test("Activity sheet: the list makes it ready; the heading row alone does not", async () => {
  const url = "https://www.instagram.com/notifications/";
  const full = await load(ACTIVITY, url, { sheet: true });
  assert.equal(await readyCount(full.page), 1);
  await full.ctx.close();
  const bare = ACTIVITY.replace(/<div id="thisweek"[\s\S]*<\/div><\/main>/, "<div id=\"sk\" style=\"height:300px;background:#222\"></div></main>")
    .replace(/<div id="banner"[\s\S]*?<\/a><\/div>/, "").replace(/<div id="barbox"[\s\S]*?<\/div>\n/, "");
  const skel = await load(bare, url, { sheet: true });
  assert.equal(await readyCount(skel.page), 0, "only Instagram's heading row and grey boxes");
  await skel.ctx.close();
});

test("a chat list or profile page with rows and links: ready", async () => {
  const html = feedPage('<div role="list"><div role="listitem"><a href="/direct/t/1/"><img alt="" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7" style="width:44px;height:44px"><span>pal</span></a></div>' +
    '<div role="listitem"><a href="/direct/t/2/"><img alt="" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7" style="width:44px;height:44px"><span>kit</span></a></div></div>');
  const { ctx, page: p } = await load(html, "https://www.instagram.com/direct/inbox/");
  assert.equal(await readyCount(p), 1);
  await ctx.close();
});

test("a real page that merely says 'from Meta' in a footer line among posts is never hidden", async () => {
  const { ctx, page: p } = await load(feedPage(post("p1", "pal") + "<div id=\"f\"><span>from Meta</span></div>"), HOME);
  assert.equal(await shown(p, "#f"), true);
  assert.equal(await shown(p, "#p1"), true);
  await ctx.close();
});
