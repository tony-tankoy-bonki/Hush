// Variants of tony's "For you" screen (foryou.html) in shapes Instagram might
// really use, found by an independent review (17 Dec 2026). Each must still give
// a clean result: in the app Instagram's header row is hidden (its + and heart
// live in the Hush bar, option D) but still works; rows and strip hidden, card
// at the top; real posts never covered; the DM inbox never hidden.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8");
const BASE = fs.readFileSync(path.join(__dirname, "foryou.html"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";

const row = (i, fb, btn) => `<div class="r"><a href="/u${i}/"><img alt=""></a><div class="who"><a href="/u${i}/"><span>u${i}</span></a><span>Name ${i}</span><span>${fb}</span></div>${btn}<div role="button" aria-label="Dismiss"><svg></svg></div></div>`;
const withRows = (fb, btn) => BASE.replace(/<div id="list">[\s\S]*?<\/div>\s*<\/div>\s*<\/main>/,
  '<div id="list">' + Array.from({ length: 12 }, (_, i) => row(i, fb, btn)).join("") + "</div></div></main>");

const FEEDS = {
  "strip without tab roles": BASE.replace(/ role="tablist"/, "").replace(/ role="tab"/g, ""),
  "real <button>s, plain Followed by": withRows("Followed by pal + 2 more", "<button><div><div dir=\"auto\">Follow</div></div></button>"),
  "buttons with a linked Followed by": withRows('Followed by <a href="/pal/">pal</a>', "<button>Follow</button>"),
  "Follow Back buttons": withRows("Follows you", "<button>Follow Back</button>"),
  "plain div buttons": withRows("Followed by pal", '<div class="f" tabindex="0">Follow</div>'),
  "450 inline scripts first": BASE.replace("<body>", "<body>" + Array.from({ length: 450 }, (_, i) => `<script type="application/json">{"x":${i}}</script>`).join("")),
};

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function load(html, url, native = true) {
  const ctx = await browser.newContext({ viewport: { width: 375, height: 667 }, colorScheme: "dark" });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await page.addInitScript(`window.__instahush = {}; window.__instahushNative = ${native};`);
  await page.addInitScript(SRC);
  const errors = [];
  page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
  await page.goto(url);
  return { ctx, page, errors };
}
const gone = (page, sel) => page.evaluate((s) => {
  const e = document.querySelector(s);
  if (!e || e.getBoundingClientRect().height === 0) return true;
  // Or taken out of the page, invisible and untappable (Instagram's header row in the app).
  for (let x = e; x; x = x.parentElement) {
    const cs = getComputedStyle(x);
    if (cs.opacity === "0" && cs.pointerEvents === "none" && cs.position === "fixed") return true;
  }
  return false;
}, sel);
const h = (page, sel) => page.evaluate((s) => { const e = document.querySelector(s); return e ? e.getBoundingClientRect().height : null; }, sel);

for (const [name, html] of Object.entries(FEEDS)) {
  test(`For you variant: ${name}`, async () => {
    const { ctx, page, errors } = await load(html, "https://www.instagram.com/");
    await page.waitForTimeout(1800);
    assert.equal(await page.$eval("#hdr .t", (e) => e.textContent.trim()), "For you", "text left alone in the app (row is hidden)");
    assert.equal(await page.$eval("#hdr .t", (e) => getComputedStyle(e).visibility), "hidden", "feed title hidden under Hush's bar");
    assert.ok(await gone(page, "#hdr"), "Instagram's header row hidden: + and heart are in the Hush bar");
    assert.equal(await h(page, "#tabs"), 0, "strip hidden");
    const rows = await page.$$eval(".r", (rs) => rs.filter((r) => r.getBoundingClientRect().height > 0).length);
    assert.equal(rows, 0, "no account rows visible");
    const card = await page.$eval("#__ih-empty", (e) => e.getBoundingClientRect().top);
    assert.equal(card, 0, "card at the top, right under the Hush bar");
    // The Hush bar's + and heart still run Instagram's own (hidden) controls.
    const clicked = await page.evaluate(() => {
      const got = [];
      document.addEventListener("click", (e) => { const a = e.target.closest("a"); if (a) { got.push(a.getAttribute("href")); e.preventDefault(); } }, true);
      return [window.__instahushAction("create"), window.__instahushAction("activity"), got];
    });
    assert.deepEqual(clicked, ["clicked", "clicked", ["/create/", "/notifications/"]]);
    assert.deepEqual(errors, []);
    await ctx.close();
  });
}

test("outside the app (no Hush bar) Instagram's header row, + and heart stay", async () => {
  const { ctx, page } = await load(BASE, "https://www.instagram.com/", false);
  await page.waitForTimeout(1800);
  assert.equal(await h(page, "#hdr"), 56, "header kept");
  assert.equal(await page.$eval('#hdr a[href="/create/"]', (e) => getComputedStyle(e).visibility), "visible", "+ stays");
  assert.equal(await page.$eval('#hdr a[href="/notifications/"]', (e) => getComputedStyle(e).visibility), "visible", "heart stays");
  assert.equal(await page.$eval("#__ih-empty", (e) => e.getBoundingClientRect().top), 56, "card right under the header");
  await ctx.close();
});

test("a fixed header row with a spacer holding its height leaves no gap", async () => {
  const html = BASE.replace('<div class="hdr" id="hdr">', '<div id="spacer" style="height:56px"></div><div id="fix" style="position:fixed;top:0;left:0;right:0"><div class="hdr" id="hdr">')
    .replace('<div role="tablist"', '</div><div role="tablist"');
  const { ctx, page } = await load(html, "https://www.instagram.com/");
  await page.waitForTimeout(1800);
  assert.ok(await gone(page, "#fix"), "fixed header hidden");
  assert.ok(await gone(page, "#spacer"), "its spacer hidden too");
  assert.equal(await page.$eval("[role=tablist], #list", (e) => e.getBoundingClientRect().top), 0, "nothing holds space at the top");
  for (let k = 0; k < 2; k++) {
    await page.evaluate(() => document.body.appendChild(document.createElement("i")));
    await page.waitForTimeout(200);
    assert.ok(await gone(page, "#spacer"), "spacer stays hidden after the page changes");
    assert.ok(await gone(page, "#fix"));
  }
  assert.equal(await page.evaluate(() => window.__instahushAction("activity") && document.querySelector('a[href="/notifications/"]') !== null), true);
  await ctx.close();
});

// tony's real logged-in header (PC check, 17 Dec 2026, sanitised): title left,
// + (<a href="#">, opens the photo picker) and heart right, in a fixed <header>
// inside nav > div wrappers that hold its 45px in the page.
const REAL = BASE
  .replace(/<div class="hdr" id="hdr">[\s\S]*?<\/a><\/div>/,
    '</div></main><span id="x"></span>')
  .replace('<div id="root"><section><main role="main"><div>',
    '<div id="root"><section><nav id="nav" style="position:relative;height:45px"><div style="position:relative;height:45px">' +
    '<header id="real" style="position:fixed;top:0;left:0;right:0;height:44px;display:flex;z-index:1"><div style="display:flex;flex:1;align-items:center;justify-content:space-between;height:44px">' +
    '<h1><div><div><div role="button" id="title">For you</div><div role="button" style="width:28px;height:28px"><svg></svg></div></div></div></h1>' +
    '<div style="display:flex;height:48px"><a href="#" role="link" id="plus"><svg aria-label="Create" style="width:24px;height:24px"></svg></a>' +
    '<div><span><div style="position:relative"><a href="/notifications/" role="link" id="heart"><svg aria-label="Notifications" style="width:24px;height:24px"></svg></a></div></span></div></div>' +
    '</div></header></div></nav><main role="main"><div>')
  .replace('</div></main><span id="x"></span>', '');

test("real logged-in header: whole row and its 45px wrapper hidden, + and heart still work", async () => {
  const { ctx, page, errors } = await load(REAL, "https://www.instagram.com/");
  await page.waitForTimeout(1800);
  assert.ok(await gone(page, "#nav"), "header and the wrapper holding its height are gone");
  assert.ok(await page.$eval("#plus", (e) => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; }), "+ keeps a real box (Instagram needs it to open its menu)");
  assert.equal(await page.$eval("main", (e) => Math.round(e.getBoundingClientRect().top)), 0, "feed starts at the top, no gap");
  const clicked = await page.evaluate(() => {
    const got = [];
    document.addEventListener("click", (e) => { const a = e.target.closest("a"); if (a) { got.push(a.id); e.preventDefault(); } }, true);
    return [window.__instahushAction("create"), window.__instahushAction("activity"), got];
  });
  assert.deepEqual(clicked, ["clicked", "clicked", ["plus", "heart"]]);
  assert.equal(await h(page, "#tabs"), 0, "strip hidden");
  assert.equal(await page.$eval("#__ih-empty", (e) => e.getBoundingClientRect().top), 0, "card at the top");
  assert.deepEqual(errors, []);
  await ctx.close();
});

test("the caught-up card never covers Instagram's 'Save your login info?' sheet", async () => {
  const html = REAL.replace("</body>", '<div role="dialog" id="sheet" style="position:fixed;bottom:0;left:0;right:0;height:240px;z-index:5"><button id="notnow">Not now</button></div></body>');
  const { ctx, page } = await load(html, "https://www.instagram.com/");
  await page.waitForTimeout(1800);
  assert.equal(await page.$("#__ih-empty"), null, "no card while the sheet is open");
  const hit = await page.evaluate(() => { const r = document.getElementById("notnow").getBoundingClientRect(); return document.elementFromPoint(r.x + 5, r.y + 5).id; });
  assert.equal(hit, "notnow", "Not now can be tapped");
  await page.evaluate(() => document.getElementById("sheet").remove());
  await page.waitForTimeout(1800);
  assert.notEqual(await page.$("#__ih-empty"), null, "card comes back once the sheet is closed");
  await ctx.close();
});

test("Instagram's 'Turn on notifications' pop-up is dismissed (the app has its own alerts)", async () => {
  const html = REAL.replace("</body>", '<div role="dialog" id="np" style="position:fixed;inset:0;z-index:5"><h2>Turn on Notifications</h2><span>Know right away when people message you.</span><button id="on">Turn On</button><button id="nn">Not Now</button></div>' +
    "<script>document.getElementById('nn').onclick=()=>{window.__dismissed=(window.__dismissed||0)+1;document.getElementById('np').remove();};document.getElementById('on').onclick=()=>{window.__turnedOn=1;};</script></body>");
  const { ctx, page } = await load(html, "https://www.instagram.com/direct/inbox/");
  await page.waitForTimeout(500);
  assert.deepEqual(await page.evaluate(() => [window.__dismissed, window.__turnedOn, !!document.getElementById("np")]), [1, undefined, false]);
  await ctx.close();
});

test("Instagram's 'Use the app' banner at the bottom is hidden, the profile isn't", async () => {
  const html = `<!doctype html><html><body><div id="root"><section><main role="main" id="m" style="height:900px"><h2>someone</h2></main>
    <div id="banner" style="position:fixed;bottom:0;left:0;right:0;height:60px"><div><span>Use the app</span><div role="button">✕</div></div></div></section></div></body></html>`;
  const { ctx, page } = await load(html, "https://www.instagram.com/someone/");
  await page.waitForTimeout(400);
  assert.equal(await h(page, "#banner"), 0, "banner hidden");
  await page.evaluate(() => document.body.appendChild(document.createElement("i")));
  await page.waitForTimeout(200);
  assert.equal(await h(page, "#banner"), 0, "banner stays hidden after the page changes");
  assert.equal(await h(page, "#m"), 900, "profile untouched");
  await ctx.close();
});

test("chat text never hides a chat or opens pop-up handling", async () => {
  const msgs = ["Suggested for you", "More accounts", "Suggested posts", "Use the app", "Turn on notifications"];
  const html = `<!doctype html><html><body><div id="root"><section><main role="main"><div id="thread" style="position:fixed;inset:0">` +
    msgs.map((m, i) => `<div role="row" style="height:40px"><div dir="auto">${m}</div></div>`).join("") + `</div></main></section></div></body></html>`;
  for (const url of ["https://www.instagram.com/direct/t/1/", "https://www.instagram.com/direct/inbox/"]) {
    const { ctx, page } = await load(html, url);
    await page.waitForTimeout(400);
    assert.equal(await page.$$eval("[role=row]", (rs) => rs.filter((r) => r.getBoundingClientRect().height === 40).length), 5, url);
    assert.ok((await h(page, "#thread")) > 600, url);
    await ctx.close();
  }
});

test("a sheet that merely offers 'Turn on notifications' is left alone", async () => {
  const html = REAL.replace("</body>", '<div role="dialog" id="mute" style="position:fixed;bottom:0;left:0;right:0;height:200px;z-index:5"><button>Mute</button><button>Turn on notifications</button><button>Not now</button></div></body>');
  const { ctx, page } = await load(html, "https://www.instagram.com/someone/");
  await page.waitForTimeout(400);
  assert.equal(await h(page, "#mute"), 200);
  await ctx.close();
});

test("+ falls back to Instagram's bottom-bar + when the header has none", async () => {
  const html = REAL.replace(/<a href="#" role="link" id="plus">[\s\S]*?<\/a>/, "")
    .replace(/(<a[^>]*href="\/direct\/inbox\/")/, '<a href="#" id="barplus"><svg aria-label="New post"></svg></a>$1');
  const { ctx, page } = await load(html, "https://www.instagram.com/");
  await page.waitForTimeout(400);
  const got = await page.evaluate(() => { let id = null; document.addEventListener("click", (e) => { id = e.target.closest("a").id; e.preventDefault(); }, true); return [window.__instahushAction("create"), id]; });
  assert.deepEqual(got, ["clicked", "barplus"]);
  await ctx.close();
});

test("anything Instagram opens from + is drawn over the caught-up card and can be tapped", async () => {
  const { ctx, page } = await load(REAL, "https://www.instagram.com/");
  await page.waitForTimeout(1800);
  assert.notEqual(await page.$("#__ih-empty"), null);
  // A small menu (no dialog role) appended to the page: on top of the card, tappable.
  await page.evaluate(() => document.body.insertAdjacentHTML("beforeend",
    '<div id="menu" style="position:absolute;top:60px;right:8px;width:160px;height:90px;background:#222"><div id="addvideo" role="button">Add video</div></div>'));
  await page.waitForTimeout(300);
  const hit = await page.evaluate(() => { const r = document.getElementById("addvideo").getBoundingClientRect(); return document.elementFromPoint(r.x + 5, r.y + 5).id; });
  assert.equal(hit, "addvideo", "menu item can be tapped");
  // A full-screen create flow with a photo preview: the card steps away.
  await page.evaluate(() => { document.getElementById("menu").remove(); document.body.insertAdjacentHTML("beforeend",
    '<div id="flow" style="position:fixed;inset:0;background:#000"><button>Next</button><canvas width="300" height="300" style="width:300px;height:300px"></canvas></div>'); });
  await page.waitForTimeout(300);
  assert.equal(await page.$("#__ih-empty"), null, "card gone while the + flow is open");
  await ctx.close();
});

test("activity page: suggested accounts hidden, real activity (Follow Back) stays", async () => {
  const row = (id, btn) => `<div id="${id}" style="display:flex;height:60px"><a href="/${id}/"><img alt=""></a><span><a href="/${id}/">${id}</a> started following you.</span><button>${btn}</button></div>`;
  const html = `<!doctype html><html><body><div id="root"><section><main role="main"><div>
    <div id="act">${row("fan1", "Follow Back")}${row("fan2", "Following")}</div>
    <div id="sugg"><div id="sh"><span>Suggested for you</span></div>
    ${[1, 2, 3].map((i) => `<div id="s${i}" style="display:flex;height:60px"><a href="/s${i}/"><img alt=""></a><span><a href="/s${i}/">s${i}</a></span><button>Follow</button></div>`).join("")}
    <a id="seeall" href="/explore/people/">See all</a></div></div></main></section></div></body></html>`;
  const { ctx, page } = await load(html, "https://www.instagram.com/notifications/");
  await page.waitForTimeout(400);
  assert.equal(await h(page, "#fan1"), 60, "real activity with Follow Back stays");
  assert.equal(await h(page, "#fan2"), 60);
  for (const id of ["#s1", "#s2", "#s3", "#seeall", "#sh"]) assert.equal(await h(page, id), 0, id + " hidden");
  await ctx.close();
});

test("Instagram's 'Add Instagram to your home screen?' pop-up is dismissed", async () => {
  const html = REAL.replace("</body>", '<div role="dialog" id="a2hs" style="position:fixed;inset:0;z-index:5"><h2>Add Instagram to your Home screen?</h2><button id="add">Add to Home screen</button><button id="cancel">Cancel</button></div>' +
    "<script>document.getElementById('cancel').onclick=()=>{window.__c=1;document.getElementById('a2hs').remove();};document.getElementById('add').onclick=()=>{window.__add=1;};</script></body>");
  const { ctx, page } = await load(html, "https://www.instagram.com/notifications/");
  await page.waitForTimeout(500);
  assert.deepEqual(await page.evaluate(() => [window.__c, window.__add, !!document.getElementById("a2hs")]), [1, undefined, false]);
  await ctx.close();
});

test("with suggestions switched on, the caught-up screen never covers them", async () => {
  const ctx = await browser.newContext({ viewport: { width: 375, height: 667 }, colorScheme: "dark" });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: REAL }));
  await page.addInitScript(`window.__instahush = { hideSuggested: false }; window.__instahushNative = true;`);
  await page.addInitScript(SRC);
  await page.goto("https://www.instagram.com/");
  await page.waitForTimeout(1800);
  assert.equal(await page.$("#__ih-empty"), null);
  assert.ok((await page.$$eval(".r", (rs) => rs.filter((r) => r.getBoundingClientRect().height > 0).length)) > 0, "suggestions visible");
  await ctx.close();
});

test("in the app, Instagram's title text isn't rewritten (it upsets Instagram's page); it's hidden instead", async () => {
  const { ctx, page } = await load(REAL, "https://www.instagram.com/");
  await page.waitForTimeout(400);
  assert.equal(await page.$eval("#title", (e) => e.textContent), "For you");
  assert.ok(await gone(page, "#nav"));
  await ctx.close();
});

test("tony's phone (17 Dec 18:47): the + menu opens over the caught-up page, right under the Hush bar's +", async () => {
  const html = REAL.replace("</body>", `<script>
    document.getElementById("plus").addEventListener("click", (e) => {
      e.preventDefault();
      // Like Instagram: a full-screen catcher layer holding a small menu placed under the + link.
      const r = e.currentTarget.getBoundingClientRect();
      document.body.insertAdjacentHTML("beforeend", '<div id="layer" style="position:fixed;inset:0;z-index:10"><div id="menu" role="menu" style="position:absolute;width:120px;height:90px;background:#222"><div id="post" role="menuitem">Post</div><div role="menuitem">Story</div></div></div>');
      const m = document.getElementById("menu");
      m.style.top = (r.bottom + 2) + "px"; m.style.left = Math.max(8, r.right - 120) + "px";
    });</script></body>`);
  const { ctx, page } = await load(html, "https://www.instagram.com/");
  await page.waitForTimeout(1800);
  await page.evaluate(() => window.__instahushAction("create"));
  await page.waitForTimeout(300);
  assert.notEqual(await page.$("#__ih-empty"), null, "caught-up page stays (no blank screen behind the menu)");
  await page.evaluate(() => {
    document.getElementById("layer").setAttribute("role", "dialog");
    document.body.appendChild(document.createElement("i"));
  });
  await page.waitForTimeout(200);
  assert.ok(await page.$("#__ih-empty"), "a dialog backdrop with a compact menu keeps the card");
  const m = await page.$eval("#menu", (e) => { const r = e.getBoundingClientRect(); return { top: r.top, right: r.right }; });
  assert.ok(m.top <= 6, "menu right under the Hush bar, not 46px down: " + m.top);
  // The Hush bar's + is centred 116pt from the right; the menu ends near it.
  assert.ok(Math.abs((375 - m.right) - (116 - 34)) <= 30, "menu under the Hush bar's +: right edge " + m.right);
  const hit = await page.evaluate(() => { const r = document.getElementById("post").getBoundingClientRect(); return document.elementFromPoint(r.x + 5, r.y + 5).id; });
  assert.equal(hit, "post", "Post can be tapped");
  await ctx.close();
});

async function assertFirstAccount(page, selector) {
  const gap = await page.evaluate(sel => document.querySelector("#list .r").getBoundingClientRect().top -
    document.querySelector(sel).getBoundingClientRect().bottom, selector);
  assert.ok(gap >= -0.5 && gap <= 1, "initial first account gap: " + gap);
}

for (const position of ["sticky", "fixed"]) test(`Standalone ${position} suggestion tabs leave no gap under Hush`, async () => {
  const html = REAL.replace('<div role="tablist" id="tabs"', `<div id="stick" style="position:${position};top:45px;z-index:1"><div role="tablist" id="tabs"`)
    .replace(/(<div role="tablist" id="tabs"[\s\S]*?<\/div>)/, "$1</div>");
  const ctx = await browser.newContext({ viewport: { width: 375, height: 667 }, colorScheme: "dark" });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await page.addInitScript(`window.__instahush = { hideSuggested: false }; window.__instahushNative = true;`);
  await page.addInitScript(SRC);
  await page.goto("https://www.instagram.com/");
  await page.waitForTimeout(400);
  await assertFirstAccount(page, "#tabs");
  await page.evaluate(() => window.scrollTo(0, 400));
  await page.waitForTimeout(200);
  assert.equal(await page.$eval("#stick", (e) => Math.round(e.getBoundingClientRect().top)), 0, "tabs pinned at the top, no gap");
  await page.evaluate(() => document.body.appendChild(document.createElement("i")));
  await page.waitForTimeout(200);
  assert.equal(await page.$eval("#stick", e => Math.round(e.getBoundingClientRect().top)), 0);
  await ctx.close();
});

test("PC check on tony's account: tabs in the same fixed bar as Instagram's header leave no gap", async () => {
  // Suggestions on: one fixed 88px bar holds the header row and, 44px down, the tabs.
  const html = REAL.replace(/<div role="tablist" id="tabs"[\s\S]*?<\/div>/, "").replace('<nav id="nav" style="position:relative;height:45px"><div style="position:relative;height:45px">', '<div id="pin" style="position:fixed;top:0;left:0;right:0;height:88px;z-index:1"><nav id="nav"><div>')
    .replace('<header id="real" style="position:fixed;top:0;left:0;right:0;height:44px;display:flex;z-index:1">', '<header id="real" style="height:44px;display:flex">')
    .replace('</div></header></div></nav><main role="main"><div>', '</div></header></div></nav><div role="tablist" id="tabs2" style="position:absolute;top:44px;left:0;right:0;height:44px"><a role="tab" href="#s">Suggested for you</a><a role="tab" href="#m">More accounts</a></div></div><main role="main" style="padding-top:88px"><div>');
  const ctx = await browser.newContext({ viewport: { width: 375, height: 667 }, colorScheme: "dark" });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await page.addInitScript(`window.__instahush = { hideSuggested: false }; window.__instahushNative = true;`);
  await page.addInitScript(SRC);
  await page.goto("https://www.instagram.com/");
  await page.waitForTimeout(400);
  await assertFirstAccount(page, "#tabs2");
  assert.equal(await page.$eval("#tabs2", (e) => Math.round(e.getBoundingClientRect().top)), 0, "tabs right under the Hush bar");
  assert.ok(await page.$eval("#plus", (e) => e.getBoundingClientRect().width > 0), "+ keeps its box");
  for (let k = 0; k < 2; k++) { // stays put across re-scans
    await page.evaluate(() => document.body.appendChild(document.createElement("i")));
    await page.waitForTimeout(150);
    assert.equal(await page.$eval("#tabs2", (e) => Math.round(e.getBoundingClientRect().top)), 0);
  }
  await ctx.close();
});

test("leaving the feed (heart), Instagram's feed header never flashes while the page changes", async () => {
  const { ctx, page } = await load(REAL, "https://www.instagram.com/");
  await page.waitForTimeout(400);
  const seen = await page.evaluate(async () => {
    history.pushState({}, "", "/notifications/");
    document.body.appendChild(document.createElement("i")); // a page change, header still there
    await new Promise((r) => setTimeout(r, 50));
    const e = document.getElementById("nav");
    return getComputedStyle(e).opacity;
  });
  assert.equal(seen, "0", "header stays hidden until Instagram removes it");
  await page.evaluate(() => {
    const nav = document.getElementById("nav");
    const fresh = nav.cloneNode(true);
    fresh.classList.remove("__ih-igheader");
    nav.replaceWith(fresh);
  });
  assert.equal(await page.$eval("#nav", e => getComputedStyle(e).opacity), "0", "replacement header stays hidden");
  await ctx.close();
});

test("with no + on the page, the action says so (the app then opens the feed and asks again)", async () => {
  const { ctx, page } = await load(BASE.replace(/<a href="\/create\/">[\s\S]*?<\/a>/, ""), "https://www.instagram.com/");
  await page.waitForTimeout(300);
  assert.equal(await page.evaluate(() => window.__instahushAction("create")), "missing");
  await ctx.close();
});

test("a Following feed of non-<article> posts is never covered", async () => {
  const html = BASE.replace(/<div role="tablist"[\s\S]*?<\/main>/, '<div id="feed">' +
    Array.from({ length: 3 }, (_, i) => `<div class="post"><a href="/pal/">pal</a><img style="display:block;width:100%;height:300px" alt=""><span>caption ${i}</span></div>`).join("") +
    "</div></div></main>");
  const { ctx, page } = await load(html, "https://www.instagram.com/");
  await page.waitForTimeout(1800);
  assert.equal(await page.$("#__ih-empty"), null, "no caught-up card over real posts");
  assert.ok((await h(page, "#feed")) > 900, "posts visible");
  await ctx.close();
});

test("the DM inbox (chat links, no <main>) is never hidden", async () => {
  const html = `<!doctype html><html><body><div id="root"><div id="page"><div id="hdr2"><a href="/">IG</a><span>tester</span></div>
    <div id="threads">${Array.from({ length: 5 }, (_, i) => `<a style="display:block;height:60px" href="/direct/t/${i}/"><span>friend ${i}</span></a>`).join("")}</div>
    <div id="barbox" style="position:fixed;bottom:0;left:0;right:0;height:50px"><div id="bar"><a href="/">h</a><a href="/explore/">e</a><a href="/direct/inbox/">d</a><a href="/tester/">p</a></div></div></div></div></body></html>`;
  const { ctx, page } = await load(html, "https://www.instagram.com/direct/inbox/");
  await page.waitForTimeout(300);
  assert.equal(await h(page, "#threads"), 300, "all 5 chats visible");
  assert.equal(await page.$eval("#page", (e) => e.classList.contains("__ih-tabbar")), false);
  await ctx.close();
});

for (const position of ["fixed", "sticky"]) test(`a shared fixed bar that becomes a standalone ${position} strip moves to the top at once`, async () => {
  // Same start as the PC check: one fixed bar with the header row and the tabs.
  const html = REAL.replace(/<div role="tablist" id="tabs"[\s\S]*?<\/div>/, "").replace('<nav id="nav" style="position:relative;height:45px"><div style="position:relative;height:45px">', '<div id="pin" style="position:fixed;top:0;left:0;right:0;height:88px;z-index:1"><nav id="nav"><div>')
    .replace('<header id="real" style="position:fixed;top:0;left:0;right:0;height:44px;display:flex;z-index:1">', '<header id="real" style="height:44px;display:flex">')
    .replace('</div></header></div></nav><main role="main"><div>', '</div></header></div></nav><div role="tablist" id="tabs2" style="position:absolute;top:44px;left:0;right:0;height:44px"><a role="tab" href="#s">Suggested for you</a><a role="tab" href="#m">More accounts</a></div></div><main role="main" style="padding-top:88px"><div>');
  const ctx = await browser.newContext({ viewport: { width: 375, height: 667 }, colorScheme: "dark" });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await page.addInitScript(`window.__instahush = { hideSuggested: false }; window.__instahushNative = true;`);
  await page.addInitScript(SRC);
  await page.goto("https://www.instagram.com/");
  await page.waitForTimeout(400);
  assert.equal(await page.$eval("#tabs2", (e) => Math.round(e.getBoundingClientRect().top)), 0, "shared bar: tabs at the top");
  // Instagram re-renders: the header row gets its own fixed bar and the old
  // bar keeps only the tabs, pinned 45px down (under the header). One change,
  // then nothing else on the page changes.
  await page.evaluate((pos) => {
    const pin = document.getElementById("pin"), nav = document.getElementById("nav"), tabs = document.getElementById("tabs2");
    nav.style.cssText = "position:fixed;top:0;left:0;right:0;height:44px";
    pin.parentNode.insertBefore(nav, pin);
    pin.style.position = pos;
    pin.style.top = "45px";
    pin.style.height = "44px";
    tabs.style.top = "0px";
    const tall = document.createElement("div");
    tall.style.height = "2000px";
    document.querySelector("main").appendChild(tall);
  }, position);
  await page.waitForTimeout(200);
  await page.evaluate(() => window.scrollTo(0, 300));
  await page.waitForTimeout(100);
  assert.equal(await page.$eval("#pin", (e) => Math.round(e.getBoundingClientRect().top)), 0, "standalone strip pinned at the top, no 45px gap");
  await ctx.close();
});

test("Instagram's hidden header row is hidden from VoiceOver too", async () => {
  const { ctx, page } = await load(BASE, "https://www.instagram.com/");
  await page.waitForTimeout(400);
  const marked = await page.evaluate(() => {
    window.__ihMarked = [...document.querySelectorAll(".__ih-igheader")];
    return window.__ihMarked.map((e) => e.getAttribute("aria-hidden"));
  });
  assert.ok(marked.length > 0, "header row hidden");
  assert.ok(marked.every((a) => a === "true"), "aria-hidden on every hidden header part: " + marked);
  const after = await page.evaluate(() => {
    window.__instahushNative = false;
    window.__instahushApply({});
    return [document.querySelectorAll(".__ih-igheader").length, window.__ihMarked.map((e) => e.getAttribute("aria-hidden"))];
  });
  assert.equal(after[0], 0, "header row shown again outside the app");
  assert.ok(after[1].every((a) => a === null), "aria-hidden taken off again: " + after[1]);
  await ctx.close();
});

test("Instagram's own aria-hidden on a header part is left alone", async () => {
  const html = BASE.replace('<div class="hdr" id="hdr">', '<div class="hdr" id="hdr" aria-hidden="true">');
  const { ctx, page } = await load(html, "https://www.instagram.com/");
  await page.waitForTimeout(400);
  assert.ok(await page.$eval("#hdr", (e) => !!e.closest(".__ih-igheader")));
  await page.evaluate(() => { window.__instahushNative = false; window.__instahushApply({}); });
  assert.equal(await page.$eval("#hdr", (e) => e.getAttribute("aria-hidden")), "true");
  await ctx.close();
});

function contrast(a, b) {
  const lum = (c) => {
    const [r, g, bl] = c.map((v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); });
    return 0.2126 * r + 0.7152 * g + 0.0722 * bl;
  };
  const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p);
  return (x + 0.05) / (y + 0.05);
}
// Text colour (with the element's opacity) and the colour behind it, as RGB.
const colours = (page, sel) => page.$eval(sel, (e) => {
  const rgb = (s) => { const m = s.match(/[\d.]+/g).map(Number); return { c: m.slice(0, 3), a: m.length > 3 ? m[3] : 1 }; };
  let bg = null;
  for (let x = e; x && !bg; x = x.parentElement) { const b = rgb(getComputedStyle(x).backgroundColor); if (b.a > 0) bg = b.c; }
  bg = bg || [255, 255, 255];
  let op = 1;
  for (let x = e; x; x = x.parentElement) op *= Number(getComputedStyle(x).opacity);
  const fg = rgb(getComputedStyle(e).color);
  const a = fg.a * op;
  return { fg: fg.c.map((v, i) => Math.round(v * a + bg[i] * (1 - a))), bg };
});

for (const scheme of ["light", "dark"]) test(`caught-up text meets 4.5:1 contrast (${scheme})`, async () => {
  const ctx = await browser.newContext({ viewport: { width: 375, height: 667 }, colorScheme: scheme });
  const page = await ctx.newPage();
  let body = BASE;
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body }));
  await page.addInitScript(`window.__instahush = {}; window.__instahushNative = false;`);
  await page.addInitScript(SRC);
  await page.goto("https://www.instagram.com/");
  await page.waitForSelector("#__ih-empty", { timeout: 4000 });
  for (const sel of ["#__ih-empty .__ih-link", "#__ih-empty span", "#__ih-empty b", "#__ih-empty .__ih-btn"]) {
    const { fg, bg } = await colours(page, sel);
    const r = contrast(fg, bg);
    assert.ok(r >= 4.5, `${sel} ${fg} on ${bg}: ${r.toFixed(2)}`);
  }
  body = BASE.replace(/<div id="list">[\s\S]*?<\/div>\s*<\/div>\s*<\/main>/,
    '<div id="list">' + [1, 2, 3].map((i) => `<article><img alt="" style="width:300px;height:300px"><span>post ${i}</span></article>`).join("") + "</div></div></main>");
  await page.addInitScript(`window.__instahush = { limitFeed: true, feedLimit: 1 };`);
  await page.goto("https://www.instagram.com/?feed");
  await page.waitForSelector("#__ih-endcard", { timeout: 4000 });
  for (const sel of ["#__ih-endcard", "#__ih-endcard b"]) {
    const { fg, bg } = await colours(page, sel);
    const r = contrast(fg, bg);
    assert.ok(r >= 4.5, `${sel} ${fg} on ${bg}: ${r.toFixed(2)}`);
  }
  await ctx.close();
});
