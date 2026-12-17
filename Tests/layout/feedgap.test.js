// tony's phone (IMG_0480, 17 Dec 2026): a big empty dark gap (~130pt) between
// the Hush bar and the first post on the home feed. Whatever Instagram keeps
// that space with (an empty placeholder block, padding on the feed column),
// the first post must start right under the Hush bar. A stories tray that
// really shows stays, and a recycled feed's spacer never collapses mid-scroll.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";

// Real logged-in shape (checked on tony's account): section > nav(45) > div(45)
// > fixed header with the + and heart, then main, then the bottom tab bar.
const post = (id, user) => `<article id="${id}" style="height:620px"><div class="hd" style="height:54px;display:flex;align-items:center">` +
  `<a href="/${user}/"><img alt="" style="width:32px;height:32px;border-radius:50%;background:#555"></a><a href="/${user}/"><span>${user}</span></a></div>` +
  `<img alt="" style="width:100%;height:400px;background:#333"><div><span>Liked by pal</span></div></article>`;
const page = (feed) => `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{margin:0;font:14px -apple-system,system-ui,sans-serif;background:#000;color:#fff} svg{width:24px;height:24px}</style></head><body>
<div id="root"><section>
<nav style="position:relative;height:45px"><div style="position:relative;height:45px">
<header style="position:fixed;top:0;left:0;right:0;height:44px;display:flex;z-index:1"><div style="display:flex;flex:1;align-items:center;justify-content:space-between;height:44px">
<h1><div><div role="button">Following</div></div></h1>
<div style="display:flex;height:48px"><a href="#" role="link" id="plus"><svg aria-label="Create"></svg></a><a href="/notifications/" role="link" id="heart"><svg aria-label="Notifications"></svg></a></div>
</div></header></div></nav>
<main role="main">${feed}</main>
<div id="barbox" style="position:fixed;bottom:0;left:0;right:0;height:50px;display:flex">
<a href="/"><svg aria-label="Home"></svg></a><a href="/direct/inbox/"><svg aria-label="Direct"></svg></a><a href="/tester/"><img alt="" style="width:26px;height:26px"></a></div>
</section></div></body></html>`;

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function load(html, settings = {}) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, colorScheme: "dark" });
  const p = await ctx.newPage();
  await p.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await p.addInitScript(`window.__instahush = ${JSON.stringify(settings)}; window.__instahushNative = true;`);
  await p.addInitScript(SRC);
  const errors = [];
  p.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
  await p.goto("https://www.instagram.com/");
  return { ctx, page: p, errors };
}
const top = (p, sel) => p.$eval(sel, (e) => Math.round(e.getBoundingClientRect().top));
// Let a few scans run, including ones after the page changes.
async function settle(p) {
  await p.waitForTimeout(400);
  for (let k = 0; k < 2; k++) {
    await p.evaluate(() => document.body.appendChild(document.createElement("i")));
    await p.waitForTimeout(200);
  }
}

const GAPS = {
  "an empty placeholder block": `<div><div id="ph" style="height:130px"></div><div>${post("p1", "tonybxy")}${post("p2", "pal")}</div></div>`,
  "an empty placeholder with empty boxes inside": `<div><div id="ph" style="height:130px"><div style="height:100px"><div></div></div></div><div>${post("p1", "tonybxy")}</div></div>`,
  "padding on the feed column": `<div style="padding-top:130px"><div>${post("p1", "tonybxy")}${post("p2", "pal")}</div></div>`,
  "margin on the post list": `<div><div style="margin-top:130px">${post("p1", "tonybxy")}${post("p2", "pal")}</div></div>`,
};

for (const [name, feed] of Object.entries(GAPS)) {
  test(`feed gap closed: ${name}`, async () => {
    const { ctx, page: p, errors } = await load(page(feed));
    await settle(p);
    assert.equal(await top(p, "#p1"), 0, "first post starts right under the Hush bar");
    if (await p.$("#p2")) assert.equal(await top(p, "#p2"), 620, "the next post follows straight after");
    assert.ok(await p.$eval("#p1 .hd", (e) => e.getBoundingClientRect().height === 54), "post header shown in full");
    assert.equal(await p.$("#__ih-empty"), null, "no caught-up card over a real post");
    assert.deepEqual(errors, []);
    await ctx.close();
  });
}

test("a stories tray that shows stays, with the post right under it", async () => {
  const tray = `<div id="tray" style="height:110px;display:flex"><a href="/stories/pal/1/"><img alt="" style="width:64px;height:64px"><span>pal</span></a></div>`;
  const { ctx, page: p } = await load(page(`<div>${tray}<div>${post("p1", "tonybxy")}</div></div>`));
  await settle(p);
  assert.equal(await top(p, "#tray"), 0, "tray at the top");
  assert.equal(await top(p, "#p1"), 110, "post directly under the tray, not pulled over it");
  await ctx.close();
});

test("a stories tray that fills in late pushes the post back down", async () => {
  const { ctx, page: p } = await load(page(`<div><div id="tray" style="height:110px;display:flex"></div><div>${post("p1", "tonybxy")}</div></div>`));
  await settle(p);
  assert.equal(await top(p, "#p1"), 0, "empty tray: post at the top");
  await p.evaluate(() => { document.getElementById("tray").innerHTML = '<a href="/stories/pal/1/"><img alt="" style="width:64px;height:64px"><span>pal</span></a>'; });
  await settle(p);
  assert.equal(await top(p, "#tray"), 0, "tray shows at the top");
  assert.equal(await top(p, "#p1"), 110, "post moves under the tray");
  await ctx.close();
});

test("with Hide Stories on, the hidden tray leaves no gap", async () => {
  const tray = `<div id="tray" style="height:110px;display:flex"><a href="/stories/pal/1/"><img alt="" style="width:64px;height:64px"><span>pal</span></a></div>`;
  const { ctx, page: p } = await load(page(`<div>${tray}<div>${post("p1", "tonybxy")}</div></div>`), { hideStories: true });
  await settle(p);
  assert.equal(await top(p, "#p1"), 0);
  await ctx.close();
});

test("a recycled feed's spacer never collapses mid-scroll (no jump)", async () => {
  const posts = [1, 2, 3, 4, 5, 6, 7].map((i) => post("p" + i, "u" + i)).join("");
  const { ctx, page: p } = await load(page(`<div><div id="list">${posts}</div></div>`));
  await settle(p);
  await p.evaluate(() => window.scrollTo(0, 2600));
  await settle(p);
  const before = await top(p, "#p5");
  // Instagram drops posts you've scrolled past and keeps their height in a spacer.
  await p.evaluate(() => {
    const sp = document.createElement("div");
    sp.id = "spacer"; sp.style.height = "2480px";
    for (const i of [1, 2, 3, 4]) document.getElementById("p" + i).remove();
    document.getElementById("list").prepend(sp);
  });
  await settle(p);
  assert.equal(await p.$eval("#spacer", (e) => e.getBoundingClientRect().height), 2480, "spacer kept");
  assert.equal(await top(p, "#p5"), before, "the feed doesn't move while you scroll");
  await ctx.close();
});

test("scrolling back to the top keeps a closed gap closed", async () => {
  const posts = [1, 2, 3, 4].map((i) => post("p" + i, "u" + i)).join("");
  const { ctx, page: p } = await load(page(`<div style="padding-top:130px"><div>${posts}</div></div>`));
  await settle(p);
  assert.equal(await top(p, "#p1"), 0);
  await p.evaluate(() => window.scrollTo(0, 500));
  await settle(p);
  assert.equal(await top(p, "#p1"), -500, "no jump mid-scroll");
  await p.evaluate(() => window.scrollTo(0, 0));
  await settle(p);
  assert.equal(await top(p, "#p1"), 0);
  await ctx.close();
});

test("small scrolls near the top never snap the feed back (review, 17 Dec)", async () => {
  const posts = [1, 2, 3, 4].map((i) => post("p" + i, "u" + i)).join("");
  const { ctx, page: p } = await load(page(`<div style="padding-top:130px"><div>${posts}</div></div>`));
  await settle(p);
  assert.equal(await top(p, "#p1"), 0);
  for (const y of [10, 20, 30, 39, 60]) {
    await p.evaluate((y) => window.scrollTo(0, y), y);
    await settle(p);
    assert.equal(await top(p, "#p1"), -y, "post stays where you scrolled it at " + y);
  }
  await p.evaluate(() => window.scrollTo(0, 0));
  await settle(p);
  assert.equal(await top(p, "#p1"), 0, "back at the top: no gap");
  await ctx.close();
});

test("a pinned strip that shows up later never covers the first post", async () => {
  const { ctx, page: p } = await load(page(GAPS["padding on the feed column"]), { hideSuggested: false });
  await settle(p);
  assert.equal(await top(p, "#p1"), 0);
  await p.evaluate(() => {
    const s = document.createElement("div");
    s.id = "strip";
    s.style.cssText = "position:fixed;top:0;left:0;right:0;height:44px;z-index:2;background:#000";
    s.innerHTML = '<div style="display:flex"><a role="tab" href="#">Suggested for you</a><a role="tab" href="#">More accounts</a></div>';
    document.querySelector("main").prepend(s);
  });
  await settle(p);
  const strip = await p.$eval("#strip", (e) => e.getBoundingClientRect().bottom);
  assert.ok(strip > 0, "strip shows (Hide suggestions off)");
  assert.ok(await top(p, "#p1") >= strip, "post header is below the strip, not under it");
  await ctx.close();
});

test("leaving the feed drops the pull", async () => {
  const { ctx, page: p } = await load(page(GAPS["padding on the feed column"]));
  await settle(p);
  assert.equal(await p.$$eval(".__ih-pull", (e) => e.length), 1);
  await p.evaluate(() => history.pushState({}, "", "/someone/"));
  await settle(p);
  assert.equal(await p.$$eval(".__ih-pull", (e) => e.length), 0);
  await ctx.close();
});
