// The exact screen from tony's phone (17 Dec, 15:13): "For you" with a
// "Suggested for you | More accounts" strip and accounts to follow. The
// caught-up screen must sit cleanly under the header, solid, with nothing
// showing through or drawn over it, even when Hush can't recognise the rows.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8");
const PAGE = fs.readFileSync(path.join(__dirname, "foryou.html"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

for (const [w, h, name] of [[375, 667, "iPhone SE"], [430, 932, "Pro Max"]]) {
  test(`For you + suggestions, ${name}: clean caught-up screen`, async () => {
    const ctx = await browser.newContext({ viewport: { width: w, height: h }, colorScheme: "dark" });
    const page = await ctx.newPage();
    await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: PAGE }));
    await page.addInitScript(`window.__instahush = {}; window.__instahushNative = true;`);
    await page.addInitScript(SRC);
    await page.goto("https://www.instagram.com/");
    await page.waitForTimeout(100);

    assert.equal(await page.$eval("#hdr .t", (e) => e.textContent.trim()), "Following", "header relabelled");
    assert.equal(await page.$eval("#hdr .t", (e) => getComputedStyle(e).visibility), "hidden", "feed title hidden under Hush's bar");
    assert.equal(await page.$eval('#hdr a[href="/create/"]', (e) => getComputedStyle(e).visibility), "visible", "+ stays");
    assert.equal(await page.$eval('#hdr a[href="/notifications/"]', (e) => getComputedStyle(e).visibility), "visible", "heart stays");
    assert.equal(await page.$eval("#tabs", (e) => e.getBoundingClientRect().height), 0, "Suggested/More accounts strip hidden");
    assert.equal(await page.$eval("#barbox", (e) => e.getBoundingClientRect().height), 0, "Instagram's bottom bar gone");

    await page.waitForTimeout(1800);
    const card = await page.$eval("#__ih-empty", (e) => { const r = e.getBoundingClientRect(); return { top: r.top, bottom: r.bottom, bg: getComputedStyle(e).backgroundColor }; });
    const hdr = await page.$eval("#hdr", (e) => e.getBoundingClientRect().bottom);
    assert.ok(Math.abs(card.top - hdr) <= 1, `card starts under the header (${card.top} vs ${hdr})`);
    assert.equal(card.bottom, h, "card reaches the bottom");
    assert.equal(card.bg, "rgb(12, 16, 20)", "card uses the page's own background");
    // No row, Follow button or text pokes through anywhere on the card.
    const leaks = await page.evaluate((c) => {
      const out = [];
      for (let y = c.top + 4; y < c.bottom - 4; y += 24) for (let x = 8; x < innerWidth; x += 40) {
        const el = document.elementFromPoint(x, y);
        if (!el || !el.closest("#__ih-empty")) out.push(`${x},${y}:${el && (el.className || el.tagName)}`);
      }
      return out;
    }, card);
    assert.deepEqual(leaks, []);
    // Card content fits and is centred.
    const box = await page.$eval("#__ih-empty", (e) => {
      const kids = [...e.children].map((k) => k.getBoundingClientRect());
      return { top: Math.min(...kids.map((k) => k.top)), bottom: Math.max(...kids.map((k) => k.bottom)),
               xs: kids.map((k) => (k.left + k.right) / 2) };
    });
    assert.ok(box.top > card.top && box.bottom < card.bottom, "content inside the card");
    for (const x of box.xs) assert.ok(Math.abs(x - w / 2) <= 1.5, `content centred (${x})`);
    assert.equal(await page.$eval("#__ih-empty .__ih-link", (a) => a.getAttribute("href")), "/?variant=following", "Refresh stays on Following");
    await ctx.close();
  });
}
