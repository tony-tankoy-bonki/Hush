// tony's phone, 18 Dec 2026 (posted): after sharing a story, Instagram's web
// page showed a top bar "Uploading..." then "Posted" over the story editor
// (with "Add to your story" at the bottom) and stayed there. Hush now tells
// the app once per create flow ({ posted: "story" | "post" }), which shows its
// own calm "Posted" screen and goes back to the feed. Instagram's exact markup
// is unknown, so these pages model only what was seen (short texts in a bar,
// a dialog or a toast) and the places where the same words must never count.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const { feedPage, post } = require("./pages");
const ENGINE = process.env.BROWSER || "webkit";
const IG = "https://www.instagram.com";

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

// flowAgo: a create flow already under way (started that many ms ago), as a
// page load in the middle of one would find it.
async function load(html, url, { flowAgo = null, kind = "", sheet = false } = {}) {
  const ctx = await browser.newContext({ viewport: { width: 402, height: 720 }, colorScheme: "dark" });
  const p = await ctx.newPage();
  await p.route(IG + "/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  const flow = flowAgo == null ? "" :
    `try { sessionStorage.setItem("__ih_create", JSON.stringify({ t: Date.now() - ${flowAgo}, kind: "${kind}", up: false, sent: false })); } catch (e) {}`;
  await p.addInitScript(`window.__sent = []; window.webkit = { messageHandlers: { hush: { postMessage: (m) => window.__sent.push(m) } } };
    window.__instahush = {}; window.__instahushNative = true;${sheet ? ' window.__instahushSheet = "activity";' : ""} ${flow}`);
  await p.addInitScript(SRC);
  const errors = [];
  p.on("pageerror", (e) => errors.push(String(e)));
  await p.goto(IG + url);
  await p.waitForTimeout(400);
  return { ctx, page: p, errors };
}
const posted = (p) => p.evaluate(() => window.__sent.filter((m) => m && "posted" in m));
const settle = (p) => p.waitForTimeout(300);
const add = (p, html) => p.evaluate((h) => document.body.insertAdjacentHTML("beforeend", h), html);
const setText = (p, id, text) => p.evaluate(([i, t]) => { document.getElementById(i).firstChild.nodeValue = t; }, [id, text]);

// Instagram's story editor: the picked photo full screen, a close button, and
// "Add to your story" at the bottom. The top bar comes once you share.
const STORY = `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{margin:0;font:14px -apple-system,system-ui,sans-serif;background:#000;color:#fff}</style></head><body>
<div id="root"><section><div style="position:relative;height:100vh">
<img alt="" style="position:absolute;inset:0;width:100%;height:100%;background:#333">
<div role="button" tabindex="0" style="position:absolute;top:12px;left:12px;width:32px;height:32px"><svg aria-label="Close"></svg></div>
<div style="position:absolute;bottom:16px;left:16px;right:16px;display:flex;justify-content:center">
<div role="button" tabindex="0" id="add" style="padding:10px 16px;background:#fff;color:#000;border-radius:20px"><span>Add to your story</span></div></div>
</div></section></div></body></html>`;
// The bar over the top: no role, just a pinned div with a short text.
const TOPBAR = (text) => `<div id="bar" style="position:fixed;top:0;left:0;right:0;height:44px;display:flex;align-items:center;justify-content:center;background:#262626;z-index:9"><span id="bartext">${text}</span></div>`;
// The same editor shown over the feed (the app's Story, Instagram's route unknown).
const STORY_OVER_FEED = `<div id="editor" style="position:fixed;inset:0;background:#000;z-index:5">
<img alt="" style="width:100%;height:90%;background:#333">
<div role="button" tabindex="0" style="position:absolute;bottom:16px;left:120px;padding:10px"><span>Add to your story</span></div></div>`;
const SHARED_DIALOG = (text = "Your post has been shared.") => `<div role="dialog" id="dlg" style="position:fixed;inset:0;display:flex;align-items:center;justify-content:center;z-index:9">
<div style="width:300px;padding:24px;background:#262626;border-radius:12px;text-align:center"><img alt="" style="width:80px;height:80px;background:#555"><div><span>${text}</span></div></div></div>`;
const TOAST = (text, id = "toast") => `<div id="${id}" style="position:fixed;top:60px;left:16px;right:16px;height:40px;background:#262626;z-index:9"><span id="${id}text">${text}</span></div>`;
const FEED = feedPage(post("p1", "pal") + post("p2", "friend"));

test('story editor (/create/story/): top bar "Uploading..." then "Posted": one {posted: "story"}', async () => {
  const { ctx, page: p, errors } = await load(STORY, "/create/story/");
  assert.deepEqual(await posted(p), [], "nothing while editing");
  await add(p, TOPBAR("Uploading..."));
  await settle(p);
  assert.deepEqual(await posted(p), [], "nothing while uploading");
  await setText(p, "bartext", "Posted");
  await settle(p);
  assert.deepEqual(await posted(p), [{ posted: "story" }]);
  // Instagram keeps the screen (and may redraw the bar): still only once.
  await p.evaluate(() => document.getElementById("bar").remove());
  await add(p, TOPBAR("Posted"));
  await settle(p);
  assert.deepEqual(await posted(p), [{ posted: "story" }], "once per create flow");
  assert.deepEqual(errors, []);
  await ctx.close();
});

test("story editor with the ellipsis character and no Uploading step at all", async () => {
  const { ctx, page: p } = await load(STORY, "/create/story/");
  await add(p, TOPBAR("Uploading\u2026"));
  await settle(p);
  await setText(p, "bartext", "Posted");
  await settle(p);
  assert.deepEqual(await posted(p), [{ posted: "story" }]);
  await ctx.close();

  const second = await load(STORY, "/create/story/");
  await add(second.page, TOPBAR("Posted"));
  await settle(second.page);
  assert.deepEqual(await posted(second.page), [{ posted: "story" }]);
  await second.ctx.close();
});

test("the app's Story from the feed, editor over the feed (route unknown): \"Posted\" says story", async () => {
  const { ctx, page: p, errors } = await load(FEED, "/");
  assert.equal(await p.evaluate(() => window.__instahushAction("createStory")), "clicked");
  await p.waitForTimeout(1700);
  await add(p, STORY_OVER_FEED);
  await settle(p);
  await add(p, TOPBAR("Uploading..."));
  await settle(p);
  assert.deepEqual(await posted(p), []);
  await setText(p, "bartext", "Posted");
  await settle(p);
  assert.deepEqual(await posted(p), [{ posted: "story" }]);
  assert.deepEqual(errors, []);
  await ctx.close();
});

test('the app\'s Post from the feed, then a dialog "Your post has been shared.": {posted: "post"}', async () => {
  const { ctx, page: p, errors } = await load(FEED, "/");
  await p.evaluate(() => window.__instahushAction("createPost"));
  await p.waitForTimeout(1700);
  await p.evaluate(() => history.pushState(null, "", "/create/details/"));
  await settle(p);
  await add(p, SHARED_DIALOG());
  await settle(p);
  assert.deepEqual(await posted(p), [{ posted: "post" }]);
  assert.deepEqual(errors, []);
  await ctx.close();
});

for (const text of ["Post shared", "Your post was shared", "Your story has been shared."]) {
  test(`a toast "${text}" right after the app's Post / Story counts, even back on the feed`, async () => {
    const story = /story/i.test(text);
    const { ctx, page: p } = await load(FEED, "/");
    await p.evaluate((k) => window.__instahushAction(k), story ? "createStory" : "createPost");
    await p.waitForTimeout(1700);
    await add(p, TOAST(text));
    await settle(p);
    assert.deepEqual(await posted(p), [{ posted: story ? "story" : "post" }]);
    await ctx.close();
  });
}

test("Instagram's own post flow (/create/details/, loaded directly): the shared dialog says post", async () => {
  const html = `<!doctype html><body><main role="main"><textarea aria-label="Write a caption..."></textarea>
    <div role="button" tabindex="0"><span>Share</span></div></main></body>`;
  const { ctx, page: p } = await load(html, "/create/details/");
  await add(p, SHARED_DIALOG());
  await settle(p);
  assert.deepEqual(await posted(p), [{ posted: "post" }]);
  await ctx.close();
});

test('"Uploading..." then gone, and Instagram goes back to the feed: success ({posted: "post"})', async () => {
  const html = `<!doctype html><body><main role="main"><img alt="" style="width:300px;height:300px;background:#333">
    <div role="button" tabindex="0"><span>Share</span></div></main></body>`;
  const { ctx, page: p } = await load(html, "/create/details/");
  await add(p, TOAST("Uploading..."));
  await settle(p);
  await p.evaluate(() => history.pushState(null, "", "/"));
  await settle(p);
  assert.deepEqual(await posted(p), [], "not while it still uploads");
  await p.evaluate(() => document.getElementById("toast").remove());
  await settle(p);
  assert.deepEqual(await posted(p), [{ posted: "post" }]);
  await ctx.close();
});

test("a page load in the middle of the flow keeps it (sessionStorage): Uploading on the feed, then gone", async () => {
  const { ctx, page: p } = await load(FEED, "/", { flowAgo: 20000, kind: "post" });
  await add(p, TOAST("Posting\u2026"));
  await settle(p);
  assert.deepEqual(await posted(p), []);
  await p.evaluate(() => document.getElementById("toast").remove());
  await settle(p);
  assert.deepEqual(await posted(p), [{ posted: "post" }]);
  await ctx.close();
});

// ---- Never a false alarm ----

test('no create flow: a dialog "Your post has been shared." on the feed says nothing', async () => {
  const { ctx, page: p } = await load(FEED, "/");
  await add(p, SHARED_DIALOG());
  await add(p, TOAST("Posted", "t2"));
  await settle(p);
  assert.deepEqual(await posted(p), []);
  await ctx.close();
});

test('a caption that says "Posted" in the feed: nothing, with or without a create flow', async () => {
  const caption = (id, text) => `<article id="${id}" style="height:300px"><div style="height:54px"><a href="/pal/"><span>pal</span></a></div>` +
    `<div style="height:200px;display:flex;align-items:center;justify-content:center"><span>${text}</span></div></article>`;
  const html = feedPage(caption("c1", "Posted") + caption("c2", "Your post has been shared.") + post("p1", "pal"));
  const { ctx, page: p } = await load(html, "/");
  await settle(p);
  assert.deepEqual(await posted(p), [], "no flow");
  await p.evaluate(() => window.__instahushAction("createPost"));
  await p.waitForTimeout(1700);
  // A new caption arrives (the feed grows) while the flow is on.
  await p.evaluate(() => document.querySelector("main").insertAdjacentHTML("afterbegin",
    '<article style="height:200px"><div style="padding-top:60px"><span>Posted</span></div></article>'));
  await settle(p);
  assert.deepEqual(await posted(p), [], "a caption never counts");
  await ctx.close();
});

test('a profile with "Posted" text (bio, header, a pinned row): nothing without a create flow', async () => {
  const html = `<!doctype html><body><header style="position:sticky;top:0;height:44px"><h2>pal</h2><span>Posted</span></header>
    <main role="main"><section><div style="margin-top:200px;text-align:center"><span>Posted</span></div><div><span>Shared</span></div>
    <div><span>Your post has been shared.</span></div></section></main></body>`;
  const { ctx, page: p } = await load(html, "/pal/");
  await settle(p);
  await add(p, TOAST("Posted"));
  await settle(p);
  assert.deepEqual(await posted(p), []);
  await ctx.close();
});

test('during the app\'s Post, a bare "Posted" toast on the feed (no composer, nothing uploaded) does not count', async () => {
  const { ctx, page: p } = await load(FEED, "/");
  await p.evaluate(() => window.__instahushAction("createPost"));
  await p.waitForTimeout(1700);
  await add(p, TOAST("Posted"));
  await settle(p);
  assert.deepEqual(await posted(p), []);
  await ctx.close();
});

test("a create flow older than 2 minutes: the shared dialog says nothing", async () => {
  const { ctx, page: p } = await load(FEED, "/", { flowAgo: 130000, kind: "post" });
  await add(p, SHARED_DIALOG());
  await settle(p);
  assert.deepEqual(await posted(p), []);
  await ctx.close();
});

test("a chat and the Activity sheet never count, even during a flow", async () => {
  const chat = `<!doctype html><body><main role="main"><div role="dialog"><span>Your post has been shared.</span></div><div style="position:fixed;top:0"><span>Posted</span></div></main></body>`;
  const a = await load(chat, "/direct/t/123/", { flowAgo: 1000, kind: "post" });
  await settle(a.page);
  assert.deepEqual(await posted(a.page), [], "chat");
  await a.ctx.close();
  const b = await load(FEED.replace("</body>", SHARED_DIALOG() + "</body>"), "/", { flowAgo: 1000, kind: "post", sheet: true });
  await settle(b.page);
  assert.deepEqual(await posted(b.page), [], "sheet");
  await b.ctx.close();
});

test('an upload that fails ("Upload failed") and then the feed: nothing', async () => {
  const { ctx, page: p } = await load(STORY, "/create/story/");
  await add(p, TOPBAR("Uploading..."));
  await settle(p);
  await setText(p, "bartext", "Upload failed");
  await settle(p);
  await p.evaluate(() => { document.getElementById("bar").remove(); history.pushState(null, "", "/"); });
  await settle(p);
  assert.deepEqual(await posted(p), []);
  await ctx.close();
});

test("words in a text box or a link never count, even on the composer", async () => {
  const { ctx, page: p } = await load(STORY, "/create/story/");
  await add(p, `<div style="position:fixed;top:0;left:0;right:0"><a href="/pal/" id="lnk">Posted</a></div>
    <div contenteditable="true" style="position:fixed;top:50%;left:30%">Posted</div>`);
  await settle(p);
  assert.deepEqual(await posted(p), []);
  await ctx.close();
});
