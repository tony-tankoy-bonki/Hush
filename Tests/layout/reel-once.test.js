// Real-browser check (WebKit in CI): a reel opened from a DM plays once, then goes
// back to the chat. Swiping toward the next reel also goes back. Stories are untouched.
//   node --test Tests/layout/*.test.js   (BROWSER=chromium CHROME_PATH=... for local Chrome)
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../InstaHush/Resources/hush.js"), "utf8");
const FIX = (f) => fs.readFileSync(path.join(__dirname, "../js/fixtures", f), "utf8");
const PAGES = [
  [/\/reel\//, FIX("reel.html")],
  [/\/stories\//, FIX("story.html")],
  [/\/direct\//, FIX("dm-thread.html")],
];
const ENGINE = process.env.BROWSER || "webkit";

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function newPage(settings = {}) {
  const ctx = await browser.newContext({ viewport: { width: 393, height: 852 } });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => {
    const u = new URL(r.request().url());
    const hit = PAGES.find(([re]) => re.test(u.pathname));
    if (!hit) return r.fulfill({ status: 200, contentType: "text/html", body: "<!doctype html><html><head></head><body><main>other</main></body></html>" });
    return r.fulfill({ status: 200, contentType: "text/html", body: hit[1] });
  });
  await page.addInitScript(`window.__instahush = ${JSON.stringify(settings)};`);
  await page.addInitScript(SRC);
  return { ctx, page };
}
const settle = (page) => page.waitForTimeout(150);
const path_ = (page) => new URL(page.url()).pathname;

test(`${ENGINE}: reel from a chat has looping turned off`, async () => {
  const { ctx, page } = await newPage();
  try {
    await page.goto("https://www.instagram.com/direct/t/1234567890/");
    await Promise.all([page.waitForURL("**/reel/abc/"), page.click('[data-fixture="msg-reel"] a')]);
    await settle(page);
    assert.equal(await page.$eval('[data-fixture="player"] video', (v) => v.loop), false);
  } finally { await ctx.close(); }
});

test(`${ENGINE}: when the reel ends you are back in the chat`, async () => {
  const { ctx, page } = await newPage();
  try {
    await page.goto("https://www.instagram.com/direct/t/1234567890/");
    await Promise.all([page.waitForURL("**/reel/abc/"), page.click('[data-fixture="msg-reel"] a')]);
    await settle(page);
    await Promise.all([
      page.waitForURL("**/direct/t/1234567890/"),
      page.$eval('[data-fixture="player"] video', (v) => v.dispatchEvent(new Event("ended"))),
    ]);
    assert.equal(path_(page), "/direct/t/1234567890/");
  } finally { await ctx.close(); }
});

test(`${ENGINE}: swiping toward the next reel goes back to the chat, not into Reels`, async () => {
  const { ctx, page } = await newPage();
  try {
    await page.goto("https://www.instagram.com/direct/t/1234567890/");
    await Promise.all([page.waitForURL("**/reel/abc/"), page.click('[data-fixture="msg-reel"] a')]);
    await settle(page);
    await Promise.all([
      page.waitForURL("**/direct/t/1234567890/"),
      page.evaluate(() => history.pushState({}, "", "/reels/NEXT1/")),
    ]);
    assert.equal(path_(page), "/direct/t/1234567890/");
  } finally { await ctx.close(); }
});

test(`${ENGINE}: a reel opened with no history (e.g. from a notification) ends in the inbox`, async () => {
  const { ctx, page } = await newPage();
  try {
    // Replace the blank start page so the reel is the only history entry.
    await Promise.all([
      page.waitForURL("**/reel/abc/"),
      page.evaluate(() => location.replace("https://www.instagram.com/reel/abc/")),
    ]);
    await settle(page);
    assert.equal(await page.evaluate(() => history.length), 1);
    await Promise.all([
      page.waitForURL("**/direct/inbox/"),
      page.evaluate(() => setTimeout(() =>
        document.querySelector('[data-fixture="player"] video').dispatchEvent(new Event("ended")), 0)),
    ]);
    assert.equal(path_(page), "/direct/inbox/");
  } finally { await ctx.close(); }
});

test(`${ENGINE}: a player Instagram adds after load also plays only once`, async () => {
  const { ctx, page } = await newPage();
  try {
    await page.goto("https://www.instagram.com/reel/abc/");
    await page.evaluate(() => {
      const v = document.createElement("video");
      v.id = "late"; v.loop = true; v.muted = true;
      document.querySelector("main").appendChild(v);
    });
    await settle(page);
    assert.equal(await page.$eval("#late", (v) => v.loop), false);
  } finally { await ctx.close(); }
});

test(`${ENGINE}: stories keep their normal behaviour`, async () => {
  const { ctx, page } = await newPage({ hideStories: true });
  try {
    await page.goto("https://www.instagram.com/stories/someone/3141592653/");
    await settle(page);
    assert.equal(await page.$eval('[data-fixture="story-media"] video', (v) => v.loop), true);
    await page.$eval('[data-fixture="story-media"] video', (v) => v.dispatchEvent(new Event("ended")));
    await settle(page);
    assert.equal(path_(page), "/stories/someone/3141592653/");
  } finally { await ctx.close(); }
});

test(`${ENGINE}: if Instagram turns looping back on, it is turned off again when the reel plays`, async () => {
  const { ctx, page } = await newPage();
  try {
    await page.goto("https://www.instagram.com/reel/abc/");
    await settle(page);
    const loop = await page.$eval('[data-fixture="player"] video', (v) => {
      v.loop = true; // a property change: no DOM mutation for the observer to see
      v.dispatchEvent(new Event("play"));
      const afterPlay = v.loop;
      v.loop = true;
      v.dispatchEvent(new Event("timeupdate"));
      return [afterPlay, v.loop];
    });
    assert.deepEqual(loop, [false, false]);
  } finally { await ctx.close(); }
});
