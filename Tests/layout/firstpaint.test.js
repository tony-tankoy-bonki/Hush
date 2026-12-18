// Nothing Hush hides may ever be painted, not even for the first frame:
// Reels and Explore tabs, suggestion blocks, reel posts in the feed and
// Instagram's own header row and tab bar (the app draws its own). A probe
// added after hush.js checks every frame (requestAnimationFrame runs right
// before each paint) and every DOM change (a MutationObserver that runs after
// Hush's own) while the page loads.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";

const post = (id, user, extra = "") => `<article id="${id}" style="height:520px"><div style="height:54px;display:flex;align-items:center">` +
  `<a href="/${user}/"><span>${user}</span></a></div><img alt="" style="width:100%;height:400px;background:#333">${extra}</article>`;
const HEADER = `<nav style="position:relative;height:45px"><div style="position:relative;height:45px">
<header id="hdr" style="position:fixed;top:0;left:0;right:0;height:44px;display:flex;z-index:1"><div style="display:flex;flex:1;align-items:center;justify-content:space-between;height:44px">
<h1><div><div role="button">Following</div></div></h1>
<div style="display:flex;height:48px"><a href="#" role="link"><svg aria-label="Create"></svg></a><a href="/notifications/" role="link"><svg aria-label="Notifications"></svg></a></div>
</div></header></div></nav>`;
const FEED = `<main role="main">
<div id="promo" data-promo="1" style="height:120px"><span>Try our new thing</span></div>
<div id="sug" style="height:200px"><div><span>Suggested for you</span></div><a href="/aa/"><img alt="" style="width:80px;height:80px"></a><a href="/bb/"><img alt="" style="width:80px;height:80px"></a></div>
${post("p1", "pal")}${post("reelpost", "pal2", '<a href="/reel/abc/"><span>reel</span></a>')}${post("p2", "pal3")}
</main>`;
const BAR = `<div id="barbox" style="position:fixed;bottom:0;left:0;right:0;height:50px;display:flex;background:#000">
<a href="/"><svg aria-label="Home"></svg></a><a id="ex" href="/explore/"><svg aria-label="Explore"></svg></a><a id="rl" href="/reels/"><svg aria-label="Reels"></svg></a>
<a href="/direct/inbox/"><svg aria-label="Direct"></svg></a><a href="/tester/"><img alt="" style="width:26px;height:26px"></a></div>`;
const shell = (inner) => `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{margin:0;font:14px -apple-system,system-ui,sans-serif;background:#000;color:#fff} svg{width:24px;height:24px;display:block}</style></head><body>
<div id="root"><section>${inner}</section></div></body></html>`;

const WATCH = ["#ex", "#rl", "#sug", "#reelpost", "#hdr", "#barbox", "#promo"];
// Runs right after hush.js at document start.
const PROBE = `(() => {
  const WATCH = ${JSON.stringify(WATCH)};
  const seen = window.__probe = { frames: 0, changes: 0, painted: {}, everExisted: {} };
  function shown(e) {
    const r = e.getBoundingClientRect();
    if (r.width <= 0 || r.height <= 0 || r.bottom <= 0 || r.top >= innerHeight) return false;
    for (let p = e; p && p.nodeType === 1; p = p.parentElement) {
      const cs = getComputedStyle(p);
      if (cs.display === "none" || cs.visibility === "hidden" || cs.opacity === "0") return false;
    }
    return true;
  }
  function check(when) {
    for (const sel of WATCH) {
      const e = document.querySelector(sel);
      if (!e) continue;
      seen.everExisted[sel] = true;
      if (shown(e)) (seen.painted[sel] = seen.painted[sel] || []).push(when);
    }
  }
  const frame = () => { seen.frames++; check("frame " + seen.frames); requestAnimationFrame(frame); };
  requestAnimationFrame(frame);
  const start = () => new MutationObserver(() => { seen.changes++; check("change " + seen.changes); })
    .observe(document.documentElement, { childList: true, subtree: true });
  if (document.documentElement) start();
  else new MutationObserver((m, o) => { if (document.documentElement) { o.disconnect(); start(); } }).observe(document, { childList: true });
})();`;

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function newPage(routes) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, colorScheme: "dark" });
  const p = await ctx.newPage();
  await p.route("https://www.instagram.com/**", async (r) => {
    const u = new URL(r.request().url());
    const hit = routes[u.pathname + u.search] || routes[u.pathname];
    if (!hit) return r.fulfill({ status: 404, body: "" });
    if (hit.delay) await new Promise((res) => setTimeout(res, hit.delay));
    return r.fulfill({ status: 200, contentType: hit.type || "text/html", body: hit.body });
  });
  // A remote rule (data, as the app injects it) is hidden from the first paint too.
  const rules = { version: 1, hideSelectors: ['div[data-promo="1"]'], hideHeadings: [], blockPaths: [] };
  await p.addInitScript(`window.__instahush = {}; window.__instahushNative = true; window.__instahushRules = ${JSON.stringify(rules)};`);
  await p.addInitScript(SRC);
  await p.addInitScript(PROBE);
  const errors = [];
  p.on("pageerror", (e) => errors.push(String(e)));
  return { ctx, page: p, errors };
}

test("first paint: hidden things in the initial HTML are never painted", async () => {
  const { ctx, page: p, errors } = await newPage({ "/": { body: shell(HEADER + FEED + BAR) } });
  await p.goto("https://www.instagram.com/");
  await p.waitForTimeout(500);
  // A busy CI runner can draw only one frame in 500ms: wait for a few more.
  await p.waitForFunction(() => window.__probe && window.__probe.frames > 3, null, { timeout: 5000 }).catch(() => {});
  const probe = await p.evaluate(() => window.__probe);
  assert.ok(probe.frames > 3, "frames were checked: " + probe.frames);
  for (const sel of WATCH) assert.ok(probe.everExisted[sel], sel + " was on the page");
  assert.deepEqual(probe.painted, {}, "never visible");
  // Content stays.
  for (const id of ["p1", "p2"]) assert.ok(await p.$eval("#" + id, (e) => e.getBoundingClientRect().height > 0), id);
  // The style tag lives in <head> in the end, and there is just one.
  assert.equal(await p.evaluate(() => document.querySelectorAll("#__ih-style").length), 1);
  assert.equal(await p.evaluate(() => document.getElementById("__ih-style").parentNode === document.head), true);
  assert.deepEqual(errors, []);
  await ctx.close();
});

test("first paint: a page that streams in slowly (header before the tab bar) never shows the header row once you're logged in", async () => {
  const slow = shell(HEADER + `<script src="/slow.js"></script>` + FEED + `<script src="/slow2.js"></script>` + BAR);
  const { ctx, page: p, errors } = await newPage({
    "/": { body: shell(HEADER + FEED + BAR) },
    "/?again=1": { body: slow },
    "/slow.js": { body: "window.__slow1 = 1;", type: "text/javascript", delay: 400 },
    "/slow2.js": { body: "window.__slow2 = 1;", type: "text/javascript", delay: 400 },
  });
  // First visit: logged in (the tab bar proves it).
  await p.goto("https://www.instagram.com/");
  await p.waitForTimeout(300);
  assert.ok(await p.evaluate(() => document.documentElement.classList.contains("__ih-in")));
  // Next page load in the same tab: Instagram's header arrives ~800ms before its tab bar.
  await p.goto("https://www.instagram.com/?again=1");
  await p.waitForTimeout(400);
  await p.waitForFunction(() => window.__probe && window.__probe.frames > 3, null, { timeout: 5000 }).catch(() => {});
  const probe = await p.evaluate(() => window.__probe);
  assert.ok(probe.frames > 3, "frames were checked while the page streamed: " + probe.frames);
  assert.ok(probe.everExisted["#hdr"] && probe.everExisted["#barbox"]);
  assert.deepEqual(probe.painted, {}, "never visible while streaming");
  assert.deepEqual(errors, []);
  await ctx.close();
});

test("first paint: logged out, Instagram's own header and tab bar stay (nothing assumed)", async () => {
  const loggedOut = shell(HEADER + `<main role="main"><a href="/accounts/login/">Log in</a></main>` + BAR);
  const { ctx, page: p } = await newPage({ "/": { body: shell(HEADER + FEED + BAR) }, "/?out=1": { body: loggedOut } });
  await p.goto("https://www.instagram.com/");
  await p.waitForTimeout(200);
  await p.goto("https://www.instagram.com/?out=1");
  await p.waitForTimeout(300);
  assert.equal(await p.evaluate(() => document.documentElement.classList.contains("__ih-in")), false);
  assert.ok(await p.$eval("#barbox", (e) => e.getBoundingClientRect().height > 0), "Instagram's bar shows when logged out");
  await ctx.close();
});

test("remote rule CSS: the browser reads it, and its guard keeps the page, posts and DMs out of reach", async () => {
  const html = shell(`<div id="wrap" data-x="1"><main role="main" id="main" data-x="1">
    <div id="col" data-x="1">${post("p1", "pal")}</div><div id="small" data-x="1"><span>promo</span></div>
    <div role="grid"><div role="row" id="row" data-x="1"><span>hey</span></div></div></main>
    <div id="dm" data-x="1"><a href="/direct/inbox/">dm</a></div><div id="box" data-x="1"><textarea></textarea></div></div>`);
  const { ctx, page: p } = await newPage({ "/": { body: html } });
  await p.goto("https://www.instagram.com/");
  await p.evaluate(() => window.__instahushSetRules({ version: 1, hideSelectors: ["[data-x]"] }));
  // Judge the CSS rule alone (not the scan's classes): which elements does it match?
  const matched = await p.evaluate(() => {
    const rule = [...document.getElementById("__ih-style").sheet.cssRules].find((r) => r.selectorText && r.selectorText.includes("data-x"));
    if (!rule) return null;
    return [...document.querySelectorAll("[data-x]")].filter((e) => e.matches(rule.selectorText)).map((e) => e.id);
  });
  assert.deepEqual(matched, ["small"], "only the small block");
  assert.equal(await p.$eval("#small", (e) => getComputedStyle(e).display), "none");
  for (const id of ["wrap", "main", "col", "row", "dm", "box"]) {
    assert.notEqual(await p.$eval("#" + id, (e) => getComputedStyle(e).display), "none", id);
  }
  // In a chat the rule is off altogether.
  await p.evaluate(() => document.documentElement.classList.add("__ih-chat"));
  assert.equal(await p.evaluate(() => {
    const rule = [...document.getElementById("__ih-style").sheet.cssRules].find((r) => r.selectorText && r.selectorText.includes("data-x"));
    return document.getElementById("small").matches(rule.selectorText);
  }), false);
  await ctx.close();
});
