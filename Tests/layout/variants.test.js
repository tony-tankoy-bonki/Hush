// Variants of tony's "For you" screen (foryou.html) in shapes Instagram might
// really use, found by an independent review (17 Dec 2026). Each must still give
// a clean result: header kept and relabelled, rows and strip hidden, card under
// the header; real posts never covered; the DM inbox never hidden.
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

async function load(html, url) {
  const ctx = await browser.newContext({ viewport: { width: 375, height: 667 }, colorScheme: "dark" });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await page.addInitScript(`window.__instahush = {}; window.__instahushNative = true;`);
  await page.addInitScript(SRC);
  const errors = [];
  page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
  await page.goto(url);
  return { ctx, page, errors };
}
const h = (page, sel) => page.evaluate((s) => { const e = document.querySelector(s); return e ? e.getBoundingClientRect().height : null; }, sel);

for (const [name, html] of Object.entries(FEEDS)) {
  test(`For you variant: ${name}`, async () => {
    const { ctx, page, errors } = await load(html, "https://www.instagram.com/");
    await page.waitForTimeout(1800);
    assert.equal(await page.$eval("#hdr .t", (e) => e.textContent.trim()), "Following");
    assert.equal(await page.$eval("#hdr .t", (e) => getComputedStyle(e).visibility), "hidden", "feed title hidden under Hush's bar");
    assert.equal(await page.$eval('#hdr a[href="/create/"]', (e) => getComputedStyle(e).visibility), "visible", "+ stays");
    assert.equal(await page.$eval('#hdr a[href="/notifications/"]', (e) => getComputedStyle(e).visibility), "visible", "heart stays");
    assert.equal(await h(page, "#hdr"), 56, "header kept");
    assert.equal(await h(page, "#tabs"), 0, "strip hidden");
    const rows = await page.$$eval(".r", (rs) => rs.filter((r) => r.getBoundingClientRect().height > 0).length);
    assert.equal(rows, 0, "no account rows visible");
    const card = await page.$eval("#__ih-empty", (e) => e.getBoundingClientRect().top);
    assert.equal(card, 56, "card right under the header");
    assert.deepEqual(errors, []);
    await ctx.close();
  });
}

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
