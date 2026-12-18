// tony's phone, 18 Dec 2026 (topbar-menu):
// - The heart opens the app's own Activity sheet (title, Done). Instagram's
//   "<  Notifications" row showed under it: two bars. The row stays as the
//   page's heading (the app's bar now shows the Hush logo, not a title), but
//   its back chevron goes (it does nothing useful in a sheet) and the row is
//   compact: "This week" sits right under it.
// - An "Open in app" banner showed at the bottom of that sheet.
// - The Hush bar's + now shows a native Post / Story menu: Hush taps
//   Instagram's + and then its "Post" or "Story" item, with Instagram's own
//   little menu never seen.
// Swift's prelude sets window.__instahushSheet = "activity" in the sheet.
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

async function load(html, url, { sheet = false, wait = 400, size = { width: 402, height: 720 } } = {}) {
  const ctx = await browser.newContext({ viewport: size, colorScheme: "dark" });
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
const NOTIF = "https://www.instagram.com/notifications/";
const rect = (p, sel) => p.$eval(sel, (e) => { const r = e.getBoundingClientRect(); return { top: r.top, height: r.height }; });

// Other shapes Instagram might use for the same row.
const SHAPES = {
  "fixed row in a wrapper holding its height": ACTIVITY,
  "fixed row with an empty spacer after it": ACTIVITY
    .replace(/<div id="hdrwrap"[^>]*><div[^>]*>/, "").replace("</div></div></div>\n<main", '</div><div id="spacer" style="height:44px"></div>\n<main'),
  "fixed row, its room kept as padding on main": ACTIVITY
    .replace(/<div id="hdrwrap"[^>]*><div[^>]*>/, "").replace("</div></div></div>\n<main role=\"main\">", '</div>\n<main role="main" style="padding-top:44px">'),
  "sticky row in the page": ACTIVITY
    .replace('<div id="ighead" style="position:fixed;', '<div id="ighead" style="position:sticky;'),
  "a <header> with a back link": ACTIVITY
    .replace('<div role="button" tabindex="0" id="back" style="padding:0 12px"><svg aria-label="Back"></svg></div>',
      '<a href="/" id="back" style="padding:0 12px"><svg aria-label="Back"></svg></a>')
    .replace('<div id="ighead"', '<header id="ighead"').replace('<div style="width:48px"></div>\n</div>', '<div style="width:48px"></div>\n</header>'),
};

// The real page's markup is unknown: the back control may have no aria label
// at all, so it is also found by where it sits (small, icon only, top left).
Object.assign(SHAPES, {
  "back control without any aria label": ACTIVITY.replace('<svg aria-label="Back"></svg>', "<svg></svg>"),
  "back link to / with a bare svg": ACTIVITY
    .replace('<div role="button" tabindex="0" id="back" style="padding:0 12px"><svg aria-label="Back"></svg></div>',
      '<a href="/" id="back" style="padding:0 12px"><span style="display:flex"><svg viewBox="0 0 24 24"></svg></span></a>'),
});

for (const [name, html] of Object.entries(SHAPES)) {
  test(`Activity sheet (${name}): the back chevron is hidden, the title stays, "This week" sits right under`, async () => {
    const { ctx, page: p, errors } = await load(html, NOTIF, { sheet: true });
    assert.equal(await p.evaluate(() => document.documentElement.classList.contains("__ih-sheet")), true);
    const hidden = (sel) => p.$eval(sel, (e) => getComputedStyle(e).visibility === "hidden");
    assert.equal(await hidden("#back"), true, "back control hidden");
    assert.equal(await p.$eval("#ntitle", (e) => getComputedStyle(e).visibility), "visible", "title stays");
    assert.ok((await rect(p, "#ntitle")).height > 0, "title has room");
    const head = await rect(p, "#ighead");
    assert.ok(head.height > 0 && head.height <= 48, "row is compact: " + head.height);
    const week = Math.round((await rect(p, "#thisweek")).top);
    assert.ok(week >= 40 && week <= 56, "This week right under the row, no big gap: " + week);
    assert.equal(await p.$$eval(".n", (rs) => rs.filter((r) => r.getBoundingClientRect().height > 0).length), 4);
    // Stays hidden as Instagram changes the page.
    await p.evaluate(() => document.querySelector("[role=list]").insertAdjacentHTML("beforeend",
      '<div class="n" role="listitem"><a href="/new/"><img alt=""></a><span><a href="/new/">new</a> liked your photo. 1m</span></div>'));
    await p.waitForTimeout(200);
    assert.equal(await hidden("#back"), true, "still hidden");
    assert.equal(Math.round((await rect(p, "#thisweek")).top), week, "no gap appears");
    assert.deepEqual(errors, []);
    await ctx.close();
  });
}

test("Activity sheet: Instagram re-renders the row (a new back control): hidden again", async () => {
  const { ctx, page: p } = await load(ACTIVITY, NOTIF, { sheet: true });
  await p.evaluate(() => { const b = document.getElementById("back"); const n = b.cloneNode(true); b.replaceWith(n); });
  await p.waitForTimeout(200);
  assert.equal(await p.$eval("#back", (e) => getComputedStyle(e).visibility), "hidden");
  await ctx.close();
});

test("Activity sheet: the title row keeps centring its title (the back control still takes its room)", async () => {
  const { ctx, page: p } = await load(ACTIVITY, NOTIF, { sheet: true });
  const c = await p.$eval("#ntitle", (e) => { const r = e.getBoundingClientRect(); return r.left + r.width / 2; });
  assert.ok(Math.abs(c - 201) < 30, "title near the centre: " + c);
  await ctx.close();
});

test("outside the sheet (Home tab, /notifications), Instagram's row and its back button stay", async () => {
  const { ctx, page: p } = await load(ACTIVITY, NOTIF);
  assert.equal(await p.evaluate(() => document.documentElement.classList.contains("__ih-sheet")), false);
  const r = await rect(p, "#ighead");
  assert.equal(r.top, 0);
  assert.equal(r.height, 44);
  assert.ok((await rect(p, "#back")).height > 0, "back button visible");
  assert.equal(await p.$eval("#back", (e) => getComputedStyle(e).visibility), "visible");
  await ctx.close();
});

test("a list row with a Back-labelled control and text is never taken for the header's back button", async () => {
  const html = ACTIVITY.replace('<div id="thisweek"',
    '<div id="row" class="n" style="position:relative"><div role="button" aria-label="Back">x</div><span>Notifications</span></div><div id="thisweek"');
  const { ctx, page: p } = await load(html, NOTIF, { sheet: true });
  assert.equal(await p.$eval("#row [aria-label=Back]", (e) => getComputedStyle(e).visibility), "visible");
  assert.ok((await rect(p, "#row")).height > 0, "the row in the page stays");
  await ctx.close();
});

test("a profile picture link in a row near the top left is never hidden as the back control", async () => {
  const { ctx, page: p } = await load(ACTIVITY, NOTIF, { sheet: true });
  assert.equal(await p.$eval(".n a", (e) => getComputedStyle(e).visibility), "visible");
  await ctx.close();
});

for (const sheet of [true, false]) {
  test(`"Open in app" banner (130pt, above Instagram's bar) is hidden (${sheet ? "Activity sheet" : "Home tab"})`, async () => {
    const { ctx, page: p } = await load(ACTIVITY, NOTIF, { sheet });
    assert.equal((await rect(p, "#banner")).height, 0, "banner hidden");
    await p.evaluate(() => document.body.appendChild(document.createElement("i")));
    await p.waitForTimeout(200);
    assert.equal((await rect(p, "#banner")).height, 0, "stays hidden");
    await ctx.close();
  });
}

for (const [label, word] of [["Get the app", "Get the app"], ["Open Instagram", "Open Instagram"], ["Open app", "Open app"], ["Use the app", "Use the app"]]) {
  test(`"${label}" banner at the bottom of a short sheet viewport is hidden`, async () => {
    const html = ACTIVITY.replace("<span>See more in the Instagram app</span>", "")
      .replace('<div role="button">Open in app</div>', `<div role="button">${word}</div>`)
      .replace("bottom:50px;height:130px", "bottom:0;height:96px");
    const { ctx, page: p } = await load(html, NOTIF, { sheet: true, size: { width: 402, height: 560 } });
    assert.equal((await rect(p, "#banner")).height, 0);
    await ctx.close();
  });
}

test("an \"Open in app\" block at the end of the sheet's page (not pinned) is hidden, the list stays", async () => {
  const html = ACTIVITY.replace(/<div id="banner"[\s\S]*?<\/a><\/div>/, "")
    .replace("</div></main>", '<div id="inflow" style="height:90px;display:flex;align-items:center;justify-content:center"><a href="https://apps.apple.com/app/instagram/id389801252"><span>Open in app</span></a></div></div></main>');
  const { ctx, page: p } = await load(html, NOTIF, { sheet: true });
  assert.equal((await rect(p, "#inflow")).height, 0, "banner hidden");
  assert.ok((await rect(p, "main")).height > 200, "page stays");
  assert.equal(await p.$$eval(".n", (rs) => rs.filter((r) => r.getBoundingClientRect().height > 0).length), 4);
  await ctx.close();
});

test("a post whose caption is \"Open app\" is never hidden", async () => {
  const html = feedPage(post("p1", "pal").replace("<span>Liked by pal</span>", "<span>Open app</span>") + post("p2", "kit"));
  const { ctx, page: p } = await load(html, "https://www.instagram.com/");
  assert.ok((await rect(p, "#p1")).height > 0);
  await ctx.close();
});

test("in the Activity sheet there's never a caught-up screen or end card, even on an empty feed", async () => {
  const { ctx, page: p } = await load(feedPage("<div></div>"), "https://www.instagram.com/", { sheet: true, wait: 1900 });
  assert.equal(await p.$("#__ih-empty"), null);
  assert.equal(await p.$("#__ih-endcard"), null);
  await ctx.close();
});

// Instagram's + menu: a full-screen catcher layer with a small "Post / Story"
// menu under the +. `delay` ms after the + tap it appears; an item tap
// records which one and closes the menu `close` ms later.
const MENU = (delay, close) => `<script>
  window.__picked = []; window.__seen = [];
  document.getElementById("plus").addEventListener("click", (e) => {
    e.preventDefault();
    const open = () => {
      document.body.insertAdjacentHTML("beforeend", '<div id="layer" style="position:fixed;inset:0;z-index:10">' +
        '<div id="menu" role="menu" style="position:absolute;top:50px;right:60px;width:140px;height:90px;background:#222">' +
        '<div role="button" tabindex="0" id="post"><div><svg aria-label="Post"></svg></div><span dir="auto">Post</span></div>' +
        '<div role="button" tabindex="0" id="story"><div><svg aria-label="Story"></svg></div><span dir="auto">Story</span></div></div></div>');
      for (const id of ["post", "story"]) document.getElementById(id).addEventListener("click", () => {
        window.__picked.push(id);
        if (id === "post") { const f = document.createElement("input"); f.type = "file"; f.id = "file"; document.body.appendChild(f); }
        setTimeout(() => document.getElementById("layer") && document.getElementById("layer").remove(), ${close});
      });
    };
    if (${delay}) setTimeout(open, ${delay}); else open();
  });
  // What would be drawn: the menu's real opacity, every frame.
  (function frame() {
    const m = document.getElementById("menu");
    if (m) { let o = 1; for (let x = m; x; x = x.parentElement) o *= +getComputedStyle(x).opacity; window.__seen.push(o); }
    requestAnimationFrame(frame);
  })();
</script></body>`;
const FEED = feedPage(post("p1", "pal") + '<div><textarea></textarea><button id="cpost">Post</button></div>');

for (const [kind, id] of [["createPost", "post"], ["createStory", "story"]]) {
  for (const delay of [0, 80]) {
    test(`${kind} (menu ${delay ? "comes " + delay + "ms later" : "opens at once"}): taps Instagram's "${id}" item, its menu never seen`, async () => {
      const { ctx, page: p, errors } = await load(FEED.replace("</body>", MENU(delay, 150)), "https://www.instagram.com/");
      const got = await p.evaluate((k) => window.__instahushAction(k), kind);
      assert.equal(got, "clicked");
      await p.waitForTimeout(400);
      assert.deepEqual(await p.evaluate(() => window.__picked), [id]);
      assert.equal(await p.evaluate(() => window.__instahushCreateState), "tapped");
      assert.equal(await p.evaluate(() => document.documentElement.classList.contains("__ih-creating")), false, "class removed");
      const seen = await p.evaluate(() => window.__seen);
      assert.ok(seen.length > 0, "menu was on screen for a few frames");
      assert.ok(seen.every((o) => o === 0), "Instagram's menu never visible: " + seen.join(","));
      if (id === "post") assert.ok(await p.$("#file"), "Instagram's photo picker flow ran");
      assert.deepEqual(errors, []);
      await ctx.close();
    });
  }
}

test("createPost never taps a comment box's own \"Post\" button", async () => {
  const { ctx, page: p } = await load(FEED.replace("</body>", MENU(0, 150)), "https://www.instagram.com/");
  const clicked = await p.evaluate(() => {
    let c = false;
    document.getElementById("cpost").addEventListener("click", () => { c = true; });
    window.__instahushAction("createPost");
    return new Promise((r) => setTimeout(() => r(c), 300));
  });
  assert.equal(clicked, false);
  assert.deepEqual(await p.evaluate(() => window.__picked), ["post"]);
  await ctx.close();
});

test("plain \"create\" still just taps Instagram's +", async () => {
  const { ctx, page: p } = await load(FEED.replace("</body>", MENU(0, 150)), "https://www.instagram.com/");
  assert.equal(await p.evaluate(() => window.__instahushAction("create")), "clicked");
  await p.waitForTimeout(200);
  assert.deepEqual(await p.evaluate(() => window.__picked), []);
  assert.ok(await p.$("#menu"), "Instagram's menu opened");
  assert.equal(await p.evaluate(() => document.documentElement.classList.contains("__ih-creating")), false);
  await ctx.close();
});

test("createPost with no menu ever (e.g. straight to the picker): class removed after the wait, state 'nomenu'", async () => {
  const { ctx, page: p } = await load(FEED, "https://www.instagram.com/");
  assert.equal(await p.evaluate(() => window.__instahushAction("createPost")), "clicked");
  await p.waitForTimeout(200);
  assert.equal(await p.evaluate(() => document.documentElement.classList.contains("__ih-creating")), true, "waiting, menus invisible");
  await p.waitForTimeout(1600);
  assert.equal(await p.evaluate(() => document.documentElement.classList.contains("__ih-creating")), false, "class removed");
  assert.equal(await p.evaluate(() => window.__instahushCreateState), "nomenu");
  await ctx.close();
});

test("createStory on a page with no +: 'missing', nothing left behind", async () => {
  const { ctx, page: p } = await load(ACTIVITY, NOTIF, { sheet: true });
  assert.equal(await p.evaluate(() => window.__instahushAction("createStory")), "missing");
  assert.equal(await p.evaluate(() => document.documentElement.classList.contains("__ih-creating")), false);
  await ctx.close();
});
