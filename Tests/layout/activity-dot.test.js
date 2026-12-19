// tony's phone, 19 Dec 2026: a new follower showed Instagram's own red pill
// (person icon + "1") floating under the Hush bar, out of line with the
// heart. Hush hides the pill and posts { activityNew: true }; the app then
// puts a quiet indigo dot on its own heart (tony picked option A).
// Instagram's markup for the pill is unknown, so these pages try a few shapes.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const { feedPage, post } = require("./pages");
const ENGINE = process.env.BROWSER || "webkit";
const FEED = "https://www.instagram.com/";

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function load(html, { wait = 500 } = {}) {
  const ctx = await browser.newContext({ viewport: { width: 402, height: 720 }, colorScheme: "dark" });
  const p = await ctx.newPage();
  await p.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await p.addInitScript(`window.__sent = []; window.webkit = { messageHandlers: { hush: { postMessage: (m) => window.__sent.push(m) } } };
    window.__instahush = {}; window.__instahushNative = true;`);
  await p.addInitScript(SRC);
  const errors = [];
  p.on("pageerror", (e) => errors.push(String(e)));
  await p.goto(FEED);
  await p.waitForTimeout(wait);
  return { ctx, page: p, errors };
}
const sentNews = (p) => p.evaluate(() => window.__sent.filter((m) => m && m.activityNew).length);
const visible = (p, sel) => p.$eval(sel, (e) => getComputedStyle(e).visibility !== "hidden");

const FEEDHTML = feedPage(post("p1", "pal") + post("p2", "friend"));
const PERSON = '<svg viewBox="0 0 24 24" style="width:18px;height:18px"><circle cx="12" cy="8" r="4" fill="#fff"/></svg>';
// A fixed portal at the end of <body>, as Instagram uses for its pop-ups.
const PILLS = {
  "red pill with a person and a count": `<div id="pill" style="position:fixed;top:52px;right:60px;display:flex;align-items:center;gap:6px;` +
    `padding:6px 14px;border-radius:20px;background:rgb(255,48,64);color:#fff;font-weight:600">${PERSON}<span>1</span></div>`,
  "pill with an arrow inside a wrapper": `<div id="pill" style="position:absolute;top:46px;right:52px"><div style="width:10px;height:6px;margin:0 auto;background:transparent"></div>` +
    `<div style="display:flex;gap:4px;padding:6px 12px;border-radius:8px;background:#ED4956;color:#fff">${PERSON}<span>3</span></div></div>`,
  "several counts": `<div id="pill" style="position:fixed;top:50px;right:40px;display:flex;gap:10px;padding:6px 12px;border-radius:18px;background:#ff3040;color:#fff">` +
    `<span>${PERSON}2</span><span>${PERSON}5</span></div>`,
};

for (const [name, pill] of Object.entries(PILLS)) {
  test(`Instagram's activity pill is hidden and reported: ${name}`, async () => {
    const { ctx, page, errors } = await load(FEEDHTML.replace("</body>", pill + "</body>"));
    try {
      assert.deepStrictEqual(errors, []);
      assert.strictEqual(await visible(page, "#pill"), false, "the red pill is hidden");
      assert.strictEqual(await sentNews(page), 1, "the app is told once");
      // Still there next scan: not reported again.
      await page.evaluate(() => document.querySelector("main").appendChild(document.createElement("div")));
      await page.waitForTimeout(800);
      assert.strictEqual(await sentNews(page), 1);
      // It goes, then a new one comes: reported again.
      await page.evaluate(() => document.getElementById("pill").remove());
      await page.waitForTimeout(800);
      await page.evaluate((html) => document.body.insertAdjacentHTML("beforeend", html), pill);
      await page.waitForTimeout(800);
      assert.strictEqual(await sentNews(page), 2);
    } finally { await ctx.close(); }
  });
}

test("a pill that arrives later (after a quiet moment) is still caught", async () => {
  const { ctx, page } = await load(FEEDHTML, { wait: 300 });
  try {
    assert.strictEqual(await sentNews(page), 0);
    await page.evaluate((html) => document.body.insertAdjacentHTML("beforeend", html), PILLS["red pill with a person and a count"]);
    await page.waitForTimeout(900);
    assert.strictEqual(await visible(page, "#pill"), false);
    assert.strictEqual(await sentNews(page), 1);
  } finally { await ctx.close(); }
});

test("a red dot on Instagram's own (hidden) heart is reported", async () => {
  const html = FEEDHTML.replace('<svg aria-label="Notifications"></svg></a>',
    '<svg aria-label="Notifications"></svg><div style="position:absolute;width:8px;height:8px;border-radius:4px;background:#ff3040"></div></a>');
  const { ctx, page } = await load(html);
  try { assert.strictEqual(await sentNews(page), 1); } finally { await ctx.close(); }
});

test("nothing new: no report, and red things in posts or the stories tray are left alone", async () => {
  const live = '<div id="live" style="display:inline-block;padding:2px 6px;border-radius:4px;background:#ff3040;color:#fff">LIVE</div>';
  const redInPost = '<div id="redpost" style="width:60px;height:24px;background:#ff3040;color:#fff">12</div>';
  const html = FEEDHTML.replace('<main role="main">', '<main role="main"><div style="position:absolute;top:10px;right:30px">' + live + redInPost + "</div>");
  const { ctx, page, errors } = await load(html);
  try {
    assert.deepStrictEqual(errors, []);
    assert.strictEqual(await sentNews(page), 0);
    assert.strictEqual(await visible(page, "#live"), true);
    assert.strictEqual(await visible(page, "#redpost"), true);
  } finally { await ctx.close(); }
});

test("signed out (no tab bar): nothing is hidden", async () => {
  const html = FEEDHTML.replace(/<div id="barbox"[\s\S]*?<\/div>\n<\/section>/, "</section>")
    .replace("</body>", PILLS["red pill with a person and a count"] + "</body>");
  const { ctx, page } = await load(html);
  try {
    assert.strictEqual(await sentNews(page), 0);
  } finally { await ctx.close(); }
});
