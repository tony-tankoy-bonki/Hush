// The exact screen from tony's phone (17 Dec, 15:13): "For you" with a
// "Suggested for you | More accounts" strip and accounts to follow. With
// everything hidden the feed is Instagram's own empty page: no row, button or
// text left showing, no card of Hush's, and the moon lifts once it settles.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const PAGE = fs.readFileSync(path.join(__dirname, "foryou.html"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

for (const [w, h, name] of [[375, 667, "iPhone SE"], [430, 932, "Pro Max"]]) {
  test(`For you + suggestions, ${name}: clean empty feed`, async () => {
    const ctx = await browser.newContext({ viewport: { width: w, height: h }, colorScheme: "dark" });
    const page = await ctx.newPage();
    await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: PAGE }));
    await page.addInitScript(`window.__instahush = {}; window.__instahushNative = true;`);
    await page.addInitScript(SRC);
    await page.goto("https://www.instagram.com/");
    await page.waitForTimeout(100);

    assert.equal(await page.$eval("#hdr .t", (e) => e.textContent.trim()), "For you", "text left alone in the app (the row is hidden)");
    assert.equal(await page.$eval("#hdr .t", (e) => getComputedStyle(e).visibility), "hidden", "feed title hidden under Hush's bar");
    assert.equal(await page.$eval('#hdr a[href="/create/"]', (e) => getComputedStyle(e).visibility), "visible", "+ stays");
    assert.equal(await page.$eval('#hdr a[href="/notifications/"]', (e) => getComputedStyle(e).visibility), "visible", "heart stays");
    assert.equal(await page.$eval("#tabs", (e) => e.getBoundingClientRect().height), 0, "Suggested/More accounts strip hidden");
    assert.equal(await page.$eval("#barbox", (e) => e.getBoundingClientRect().height), 0, "Instagram's bottom bar gone");

    await page.waitForTimeout(3600);
    assert.equal(await page.evaluate(() => document.documentElement.classList.contains("__ih-ready")), true, "the moon lifts on an empty feed");
    assert.equal(await page.$("#__ih-empty"), null, "no card of Hush's");
    // No row, Follow button or text pokes through anywhere on the screen
    // (the header row is hidden under the Hush bar in the app).
    const leaks = await page.evaluate(() => [...document.body.querySelectorAll("*")].filter((e) => {
      const r = e.getBoundingClientRect();
      if (!(r.width > 0 && r.height > 0) || r.bottom <= 0 || r.top >= innerHeight) return false;
      for (let n = e; n; n = n.parentElement) if (getComputedStyle(n).opacity === "0") return false;
      return getComputedStyle(e).visibility === "visible" && ([...e.childNodes].some((n) => n.nodeType === 3 && n.nodeValue.trim()) || /^(BUTTON|IMG)$/.test(e.tagName));
    }).map((e) => e.id || e.className || e.tagName));
    assert.deepEqual(leaks, []);
    // The page keeps its own background, edge to edge.
    assert.equal(await page.evaluate(() => getComputedStyle(document.body).backgroundColor), "rgb(12, 16, 20)");
    await ctx.close();
  });
}
