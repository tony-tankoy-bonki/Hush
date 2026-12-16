// Real-browser layout test: after InstaHush hides tabs, the icons left in the
// bottom bar and the profile tab row must be centred, level and evenly spaced.
// Runs in WebKit (Safari's engine) when installed, else Chromium.
//   npm install --no-save playwright && npx playwright install webkit
//   node --test Tests/layout/*.test.js
// BROWSER=chromium CHROME_PATH=/usr/bin/google-chrome to use a local Chrome.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8");
const BAR = fs.readFileSync(path.join(__dirname, "bar.html"), "utf8");
const ENGINE = process.env.BROWSER || "webkit";
const TOL = 1.5; // px

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function open(width, variant, settings) {
  const ctx = await browser.newContext({ viewport: { width, height: 800 } });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) =>
    r.fulfill({ status: 200, contentType: "text/html", body: BAR }));
  // Same as the app: settings first, then hush.js at document start.
  await page.addInitScript(`window.__instahush = ${JSON.stringify(settings)};`);
  await page.addInitScript(SRC);
  await page.goto(`https://www.instagram.com/someuser/?v=${variant}`);
  await page.waitForTimeout(100);
  return { ctx, page };
}

// Centre points of visible icons in a container, plus the container's box.
async function measure(page, sel) {
  return page.evaluate((sel) => {
    const box = document.querySelector(sel).getBoundingClientRect();
    const icons = [...document.querySelectorAll(sel + " svg")]
      .map((s) => s.getBoundingClientRect())
      .filter((r) => r.width > 0 && r.height > 0)
      .map((r) => ({ x: r.left + r.width / 2, y: r.top + r.height / 2 }));
    return { left: box.left, right: box.right, icons };
  }, sel);
}

function assertEven(m, expectedCount, label) {
  const { icons } = m;
  assert.equal(icons.length, expectedCount, `${label}: visible icons`);
  for (const i of icons) assert.ok(Math.abs(i.y - icons[0].y) <= TOL, `${label}: icons not level`);
  const gaps = icons.slice(1).map((i, k) => i.x - icons[k].x);
  for (const g of gaps) assert.ok(Math.abs(g - gaps[0]) <= TOL, `${label}: uneven gaps ${gaps.map(Math.round)}`);
  const leftPad = icons[0].x - m.left;
  const rightPad = m.right - icons[icons.length - 1].x;
  assert.ok(Math.abs(leftPad - rightPad) <= TOL,
    `${label}: not centred (left ${Math.round(leftPad)}px, right ${Math.round(rightPad)}px)`);
}

const CASES = [
  { name: "Reels and Explore hidden", settings: {}, bar: 4, tabs: 2 },
  { name: "only Reels hidden", settings: { hideExplore: false }, bar: 5, tabs: 2 },
  { name: "only Explore hidden", settings: { hideReels: false }, bar: 5, tabs: 3 },
  { name: "nothing hidden", settings: { hideReels: false, hideExplore: false }, bar: 6, tabs: 3 },
];

for (const width of [320, 393, 430]) {
  for (const variant of ["A", "B", "C", "D"]) {
    for (const c of CASES) {
      test(`${ENGINE} ${width}px layout ${variant}: ${c.name}`, async (t) => {
        const { ctx, page } = await open(width, variant, c.settings);
        try {
          // "nothing hidden" checks the untouched page, which is only even in some layouts.
          if (c.bar === 6 && variant === "C") {
            assert.equal((await measure(page, '[data-fixture="bottom-nav"]')).icons.length, 6);
          } else {
            assertEven(await measure(page, '[data-fixture="bottom-nav"]'), c.bar, "bottom bar");
          }
          assertEven(await measure(page, '[data-fixture="profile-tabs"]'), c.tabs, "profile tabs");
        } finally {
          await ctx.close();
        }
      });
    }
  }
}
