// Real-browser check of the logged-in Following feed when it has no posts, only
// accounts to follow (seen in tony's screen recording, 17 Dec 2026):
// the account rows disappear, the header and tab bar stay put, the page is
// Instagram's own (no card of Hush's), the moon lifts once it has settled,
// and Home is indigo.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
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

test("empty Following feed: rows gone, header and tabs stay, ready once settled, Home indigo", async () => {
  const { ctx, page } = await open("https://www.instagram.com/?variant=following");
  await page.waitForTimeout(100);
  assert.equal(await visible(page, "button"), 0, "no Follow buttons visible");
  for (const id of ["#top", "#plus", "#heart", "#bar", "#home", "#dm", "#me"]) {
    assert.equal(await visible(page, id), 1, id + " visible");
  }
  const top = await page.$eval("#top", (e) => e.getBoundingClientRect().top);
  assert.equal(top, 0, "header at the top");

  assert.equal(await page.evaluate(() => document.documentElement.classList.contains("__ih-ready")), false, "not ready straight away");
  await page.waitForTimeout(3600); // an empty feed is ready once it has settled
  assert.equal(await page.evaluate(() => document.documentElement.classList.contains("__ih-ready")), true, "the moon lifts on an empty feed");
  assert.equal(await page.$("#__ih-empty"), null, "no card of Hush's over Instagram's page");
  // Under the header only Instagram's empty page: no row, button or text
  // left showing between the header and the tab bar.
  const header = await page.$eval("#top", (e) => e.getBoundingClientRect().bottom);
  const bar = await page.$eval("#bar", (e) => e.getBoundingClientRect());
  assert.ok(Math.abs(bar.bottom - 844) <= 1, "tab bar stays at the bottom: " + bar.bottom);
  const shown = await page.evaluate(([top, bottom]) => [...document.querySelectorAll("main *")].filter((e) => {
    const r = e.getBoundingClientRect();
    if (!(r.width > 0 && r.height > 0) || r.bottom <= top || r.top >= bottom) return false;
    return getComputedStyle(e).visibility === "visible" && ([...e.childNodes].some((n) => n.nodeType === 3 && n.nodeValue.trim()) || /^(BUTTON|IMG)$/.test(e.tagName));
  }).map((e) => e.id || e.tagName), [header, bar.top]);
  assert.deepEqual(shown, [], "nothing of the hidden rows shows");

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
    return cs.position === "fixed" && r.height > 0 && r.bottom >= innerHeight - 1;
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
