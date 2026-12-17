// Real-browser check of the logged-in Following feed when it has no posts, only
// accounts to follow (seen in tony's screen recording, 17 Dec 2026):
// the account rows disappear, the header and tab bar stay put, the caught-up
// card shows on its own (nothing overlapping it) and Home is indigo.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8");
const PAGE = fs.readFileSync(path.join(__dirname, "following.html"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function open(url, settings = {}) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 } });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: PAGE }));
  await page.addInitScript(`window.__instahush = ${JSON.stringify(settings)};`);
  await page.addInitScript(SRC);
  await page.goto(url);
  return { ctx, page };
}

const visible = (page, sel) => page.evaluate((sel) => [...document.querySelectorAll(sel)]
  .filter((e) => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; }).length, sel);

test("empty Following feed: rows gone, header and tabs stay, card alone, Home indigo", async () => {
  const { ctx, page } = await open("https://www.instagram.com/?variant=following");
  await page.waitForTimeout(100);
  assert.equal(await visible(page, "button"), 0, "no Follow buttons visible");
  for (const id of ["#top", "#plus", "#heart", "#bar", "#home", "#dm", "#me"]) {
    assert.equal(await visible(page, id), 1, id + " visible");
  }
  const top = await page.$eval("#top", (e) => e.getBoundingClientRect().top);
  assert.equal(top, 0, "header at the top");

  await page.waitForTimeout(1800); // caught-up card waits until the feed stays empty
  const card = await page.$eval("#__ih-empty", (e) => { const r = e.getBoundingClientRect(); return { top: r.top, bottom: r.bottom, l: r.left, r: r.right, bg: getComputedStyle(e).backgroundColor }; });
  const header = await page.$eval("#top", (e) => e.getBoundingClientRect().bottom);
  assert.ok(card.top >= header, "header (Following, +, heart) stays above the card");
  assert.ok(card.top - header <= 1, "card starts right under the header");
  assert.ok(!/rgba\(.*, 0\)$/.test(card.bg) && card.bg !== "transparent", "card is solid: " + card.bg);
  // Whatever Instagram still shows can't show through: only its tab bar (and
  // anything it opens, like the + flow) is drawn over the card.
  const onTop = await page.evaluate((c) => {
    const pts = [];
    for (let y = c.top + 5; y < c.bottom - 5; y += 40) for (const x of [10, 187, 365]) pts.push([x, y]);
    return pts.map(([x, y]) => [x, y, document.elementFromPoint(x, y)]).filter(([, , el]) => !(el && el.closest("#__ih-empty, #barbox")))
      .map(([x, y, el]) => x + "," + y + ":" + (el ? el.id || el.tagName + "." + el.className : "none"));
  }, card);
  assert.deepEqual(onTop, [], "card covers everything under the header");
  const text = await page.$eval("#__ih-empty b", (e) => { const r = e.getBoundingClientRect(); return (r.top + r.bottom) / 2; });
  assert.ok(text > card.top + 100 && text < card.bottom - 100, "message sits in the middle");

  const color = (sel) => page.$eval(sel + " svg", (s) => getComputedStyle(s).color);
  assert.equal(await color("#home"), "rgb(88, 86, 214)", "Home tab is indigo");
  assert.equal(await color("#dm"), "rgb(0, 0, 0)", "other tabs unchanged");
  await ctx.close();
});

test("on Messages the Messages tab is indigo and nothing is hidden", async () => {
  const { ctx, page } = await open("https://www.instagram.com/direct/inbox/");
  await page.waitForTimeout(400); // let the 0.2s colour change finish
  assert.equal(await visible(page, "button"), 10, "rows untouched off the feed");
  assert.equal(await page.$eval("#dm svg", (s) => getComputedStyle(s).color), "rgb(88, 86, 214)");
  assert.equal(await page.$eval("#home svg", (s) => getComputedStyle(s).color), "rgb(0, 0, 0)");
  await ctx.close();
});

test("with the app's own tab bar, Instagram's whole bar is gone: no strip, no line", async () => {
  const ctx = await browser.newContext({ viewport: { width: 375, height: 667 } }); // iPhone SE
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: PAGE }));
  await page.addInitScript(`window.__instahush = {}; window.__instahushNative = true;`);
  await page.addInitScript(SRC);
  await page.goto("https://www.instagram.com/?variant=following");
  await page.waitForTimeout(100);
  const box = await page.$eval("#barbox", (e) => { const r = e.getBoundingClientRect(); return r.height; });
  assert.equal(box, 0, "Instagram's fixed bar (background and top line) collapsed");
  assert.equal(await page.$eval("#top", (e) => getComputedStyle(e).opacity + getComputedStyle(e).pointerEvents + getComputedStyle(e).position), "0nonefixed", "Instagram's header row hidden: its + and heart are in the Hush bar");
  // Nothing pinned to the bottom of the screen is left visible.
  const pinned = await page.evaluate(() => [...document.querySelectorAll("body *")].filter((e) => {
    const cs = getComputedStyle(e), r = e.getBoundingClientRect();
    return cs.position === "fixed" && r.height > 0 && r.bottom >= innerHeight - 1 && e.id !== "__ih-empty";
  }).map((e) => e.id || e.tagName));
  assert.deepEqual(pinned, []);
  await ctx.close();
});

test("logged out (no app bar yet), Instagram's own bar stays", async () => {
  const { ctx, page } = await open("https://www.instagram.com/");
  await page.evaluate(() => document.querySelector("main").insertAdjacentHTML("beforeend", '<a href="/accounts/login/">Log in</a>'));
  await page.waitForTimeout(100);
  assert.ok((await page.$eval("#barbox", (e) => e.getBoundingClientRect().height)) > 40);
  await ctx.close();
});
