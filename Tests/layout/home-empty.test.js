// Real-browser layout check (WebKit in CI) of the "You're all caught up" screen on
// tony's emptied home feed: centred, inside the space between the header and the
// tab bar, its parts centred on one axis, and the tab bar still evenly spaced.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");
const { EMPTY_DELAY_MS } = require("../../InstaHush/Resources/hush.js");

const SRC = fs.readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8");
const FIX = fs.readFileSync(path.join(__dirname, "../js/fixtures/home-foryou.html"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";
const TOL = 2;

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

const SCREENS = [
  { name: "iPhone SE", width: 320, height: 568 },
  { name: "iPhone 15", width: 393, height: 852 },
  { name: "iPhone 15 Pro Max", width: 430, height: 932 },
  { name: "landscape", width: 844, height: 390 },
];

for (const sc of SCREENS) {
  test(`${ENGINE} ${sc.name}: caught-up screen is centred and clear of the header and tab bar`, async () => {
    const ctx = await browser.newContext({ viewport: { width: sc.width, height: sc.height } });
    const page = await ctx.newPage();
    try {
      await page.route("https://www.instagram.com/**", (r) =>
        r.fulfill({ status: 200, contentType: "text/html", body: FIX }));
      await page.addInitScript("window.__instahush = {};");
      await page.addInitScript(SRC);
      await page.goto("https://www.instagram.com/");
      await page.waitForSelector("#__ih-empty", { timeout: EMPTY_DELAY_MS + 3000 });
      await page.waitForTimeout(100);
      const m = await page.evaluate(() => {
        const r = (el) => { const b = el.getBoundingClientRect(); return { l: b.left, r: b.right, t: b.top, b: b.bottom, cx: b.left + b.width / 2 }; };
        const card = document.getElementById("__ih-empty");
        const kids = [...card.children].filter((c) => c.getBoundingClientRect().width > 0).map(r);
        const icons = [...document.querySelectorAll('[data-fixture="bottom-nav"] svg')]
          .map((s) => s.getBoundingClientRect()).filter((b) => b.width > 0)
          .map((b) => ({ x: b.left + b.width / 2, y: b.top + b.height / 2 }));
        return {
          vw: innerWidth,
          header: r(document.querySelector('[data-fixture="feed-header"]')),
          bar: r(document.querySelector('[data-fixture="bottom-nav"]')),
          kids, icons,
          scrollW: document.documentElement.scrollWidth,
        };
      });
      const top = Math.min(...m.kids.map((k) => k.t));
      const bottom = Math.max(...m.kids.map((k) => k.b));
      assert.ok(top >= m.header.b - 0.5, `overlaps header (content top ${Math.round(top)} < ${Math.round(m.header.b)})`);
      assert.ok(bottom <= m.bar.t + 0.5, `overlaps tab bar (content bottom ${Math.round(bottom)} > ${Math.round(m.bar.t)})`);
      for (const k of m.kids) {
        assert.ok(Math.abs(k.cx - m.vw / 2) <= TOL, `part not centred (${Math.round(k.cx)} vs ${m.vw / 2})`);
        assert.ok(k.l >= 0 && k.r <= m.vw, "part runs off screen");
      }
      assert.ok(m.scrollW <= m.vw, "page scrolls sideways");
      // Tab bar: Explore and Reels hidden, the 3 left are level and evenly spaced.
      assert.equal(m.icons.length, 3);
      const gaps = m.icons.slice(1).map((ic, k) => ic.x - m.icons[k].x);
      assert.ok(Math.abs(gaps[0] - gaps[1]) <= TOL, `uneven tab gaps ${gaps.map(Math.round)}`);
      for (const ic of m.icons) assert.ok(Math.abs(ic.y - m.icons[0].y) <= TOL, "tab icons not level");
    } finally { await ctx.close(); }
  });
}
