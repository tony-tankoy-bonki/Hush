// tony's recording (19 Dec): the moon went, then the post's photo, the
// avatars and the inbox's people popped in one by one. hush.js now says
// `ready` only once the first screen's pictures have loaded (at most 2s
// after the content came in), and a picture that comes in after that fades in
// (__ih-imgwait, then __ih-imgin) instead of popping in.
//
// jsdom never loads pictures: here a picture is loading while it has a
// data-loading attribute; "it loads" = the attribute goes and a load event
// fires. Layout is faked from inline styles as in list-skeleton.test.js, plus
// data-top (px from the top of the window).
const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");

const SRC = fs
  .readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8")
  .replace('typeof module !== "undefined" && module.exports', "false");

const windows = [];
test.after(() => windows.forEach((w) => w.close()));
const tick = (ms = 50) => new Promise((r) => setTimeout(r, ms));

function fakeLayout(w) {
  const px = (v) => (/^\d+(\.\d+)?px$/.test(v || "") ? parseFloat(v) : null);
  function gone(el) {
    for (let n = el; n && n.nodeType === 1; n = n.parentElement) {
      if (n.classList.contains("__ih-hidden") || n.style.display === "none") return true;
    }
    return false;
  }
  function height(el) {
    const h = px(el.style.height);
    if (h !== null) return h;
    const kids = Array.from(el.children);
    if (!kids.length) return (el.textContent || "").trim() ? 18 : 0;
    const hs = kids.map(height);
    return el.style.display === "flex" ? Math.max(...hs) : hs.reduce((a, b) => a + b, 0);
  }
  function top(el) {
    for (let n = el; n && n.nodeType === 1; n = n.parentElement) {
      if (n.hasAttribute("data-top")) return parseFloat(n.getAttribute("data-top"));
    }
    return 0;
  }
  w.Element.prototype.getBoundingClientRect = function () {
    if (gone(this)) return { x: 0, y: 0, top: 0, left: 0, right: 0, bottom: 0, width: 0, height: 0 };
    const h = height(this);
    const wd = h > 0 ? (px(this.style.width) ?? 402) : 0;
    const t = top(this);
    return { x: 0, y: t, top: t, left: 0, right: wd, bottom: t + h, width: wd, height: h };
  };
  Object.defineProperty(w.HTMLImageElement.prototype, "complete", { get() { return !this.hasAttribute("data-loading"); } });
  Object.defineProperty(w.HTMLImageElement.prototype, "naturalWidth", { get() { return this.hasAttribute("data-loading") ? 0 : 100; } });
}

function page(body, { url = "https://www.instagram.com/", reduce = false } = {}) {
  const dom = new JSDOM(`<!doctype html><html><head></head><body>${body}</body></html>`,
    { url, runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window;
  const sent = [];
  fakeLayout(w);
  w.matchMedia = (q) => ({ matches: reduce && /prefers-reduced-motion:\s*reduce/.test(q), media: q });
  w.__instahush = {};
  w.__instahushNative = true;
  w.webkit = { messageHandlers: { hush: { postMessage: (m) => sent.push(m) } } };
  w.eval(SRC);
  windows.push(w);
  const $ = (id) => w.document.getElementById(id);
  return {
    w, sent, $,
    ready: () => sent.filter((m) => m.ready === true).length,
    load: (id) => { $(id).removeAttribute("data-loading"); $(id).dispatchEvent(new w.Event("load")); },
    fail: (id) => { $(id).removeAttribute("data-loading"); $(id).dispatchEvent(new w.Event("error")); },
  };
}

const PIC = "https://scontent.cdninstagram.com/v/p.jpg";
const img = (id, { loading = true, size = 402, extra = "" } = {}) =>
  `<img id="${id}" alt="Photo by maya" src="${PIC}" ${loading ? "data-loading" : ""} ${extra} style="width:${size}px;height:${size}px">`;
const post = (id, pic, top = 0) => `<article id="${id}" data-top="${top}"><div><a href="/maya/"><span>maya</span></a></div>${pic}<div><span>Liked by kit</span></div></article>`;
const feed = (posts) => `<main role="main">${posts}</main>`;
const has = (el, c) => el.classList.contains(c);

test("ready waits for the post's photo on the first screen and comes when it loads", async () => {
  const p = page(feed(post("a0", img("pic"))));
  await tick();
  assert.equal(p.ready(), 0, "the moon stays while the photo loads");
  p.load("pic");
  await tick(10);
  assert.equal(p.ready(), 1);
  assert.ok(!has(p.$("pic"), "__ih-imgwait"), "a picture loaded before ready is never hidden");
});

test("ready waits for a small avatar too (16px or more), but not a tiny icon", async () => {
  const p = page(feed(post("a0", img("av", { size: 32 }) + img("ok", { loading: false }))));
  await tick();
  assert.equal(p.ready(), 0);
  p.fail("av");
  await tick(10);
  assert.equal(p.ready(), 1, "a failed picture counts as done");
  const q = page(feed(post("a0", img("dot", { size: 12 }) + img("ok", { loading: false }))));
  await tick();
  assert.equal(q.ready(), 1, "a 12px picture doesn't hold the moon");
});

test("a photo that never loads holds the moon at most about 2s", async () => {
  const p = page(feed(post("a0", img("pic"))));
  await tick(1800);
  assert.equal(p.ready(), 0);
  await tick(350);
  assert.equal(p.ready(), 1, "ready at the cap");
  assert.ok(has(p.$("pic"), "__ih-imgwait"), "still loading at ready: it will fade in");
  p.load("pic");
  assert.ok(!has(p.$("pic"), "__ih-imgwait"));
  assert.ok(has(p.$("pic"), "__ih-imgin"), "fades in");
  await tick(400);
  assert.ok(!has(p.$("pic"), "__ih-imgin"), "the fade's class goes afterwards");
});

test("pictures already loaded, or below the first screen, don't delay ready", async () => {
  const p = page(feed(post("a0", img("pic", { loading: false })) + post("a1", img("low"), 2000)));
  await tick();
  assert.equal(p.ready(), 1);
  assert.ok(!has(p.$("pic"), "__ih-imgwait"), "a loaded picture is never hidden");
  assert.ok(!has(p.$("low"), "__ih-imgwait"), "far below: left alone");
});

test("a picture that arrives after ready fades in; a failed one shows at once", async () => {
  const p = page(feed(post("a0", img("pic", { loading: false }))));
  await tick();
  assert.equal(p.ready(), 1);
  p.$("a0").insertAdjacentHTML("afterend", post("a1", img("late") + img("bad") + img("done", { loading: false })));
  await tick(10);
  assert.ok(has(p.$("late"), "__ih-imgwait") && has(p.$("bad"), "__ih-imgwait"));
  assert.equal(p.w.getComputedStyle(p.$("late")).opacity, "0");
  assert.ok(!has(p.$("done"), "__ih-imgwait"), "already loaded: never hidden");
  p.load("late");
  assert.ok(!has(p.$("late"), "__ih-imgwait") && has(p.$("late"), "__ih-imgin"));
  p.fail("bad");
  assert.ok(!has(p.$("bad"), "__ih-imgwait") && !has(p.$("bad"), "__ih-imgin"), "failed: shown, no fade");
  // A loaded picture whose source changes later is never hidden again.
  p.$("late").setAttribute("data-loading", "");
  p.$("a1").insertAdjacentHTML("beforeend", "<span>more</span>");
  await tick(10);
  assert.ok(!has(p.$("late"), "__ih-imgwait"));
});

test("a picture still loading after 4s is shown anyway", async () => {
  const p = page(feed(post("a0", img("pic", { loading: false }))));
  await tick();
  p.$("a0").insertAdjacentHTML("afterend", post("a1", img("slow")));
  await tick(10);
  assert.ok(has(p.$("slow"), "__ih-imgwait"));
  await tick(4100);
  assert.ok(!has(p.$("slow"), "__ih-imgwait"), "never left invisible");
});

test("Reduce Motion: no fade, pictures show as they load (and ready still waits)", async () => {
  const p = page(feed(post("a0", img("pic"))), { reduce: true });
  await tick();
  assert.equal(p.ready(), 0);
  p.load("pic");
  await tick(10);
  assert.equal(p.ready(), 1);
  p.$("a0").insertAdjacentHTML("afterend", post("a1", img("late")));
  await tick(10);
  assert.ok(!has(p.$("late"), "__ih-imgwait"));
  const css = p.w.document.querySelector("style") ? Array.from(p.w.document.querySelectorAll("style")).map((s) => s.textContent).join("") : "";
  assert.match(css, /prefers-reduced-motion: reduce\) \{ img\.__ih-imgin \{ transition: none/);
});

test("Hush's own pictures are never hidden", async () => {
  const p = page(feed(post("a0", img("pic", { loading: false }))));
  await tick();
  p.w.document.body.insertAdjacentHTML("beforeend", `<div id="__ih-test">${img("own")}</div>`);
  await tick(10);
  assert.ok(!has(p.$("own"), "__ih-imgwait"));
});

test("Messages inbox: ready waits for the people's avatars", async () => {
  const rowHtml = (i) => `<div style="display:flex;height:72px"><a href="/direct/t/${i}/" style="display:flex;height:72px">` +
    img("av" + i, { size: 56 }) + `<span>person ${i}</span></a></div>`;
  const p = page(`<main role="main">${rowHtml(0)}${rowHtml(1)}</main>`, { url: "https://www.instagram.com/direct/inbox/" });
  await tick();
  assert.equal(p.ready(), 0);
  p.load("av0");
  await tick(10);
  assert.equal(p.ready(), 0, "one avatar still loading");
  p.load("av1");
  await tick(10);
  assert.equal(p.ready(), 1);
});

test("build .27: an empty picture slot (no source yet) holds the moon until its photo comes", async () => {
  const p = page(feed(post("a0", `<img id="slot" alt="" style="width:402px;height:402px">`)));
  await tick();
  assert.equal(p.ready(), 0, "Instagram lays out the <img> before giving it a source");
  p.$("slot").setAttribute("src", PIC);
  p.$("slot").dispatchEvent(new p.w.Event("load"));
  await tick(10);
  assert.equal(p.ready(), 1);
});

test("build .27: Instagram's grey photo box (no <img> yet) holds the moon until the photo replaces it", async () => {
  const p = page(feed(post("a0", `<div id="box" style="width:402px;height:402px;background-color:rgb(38, 38, 38)"></div>`)));
  await tick();
  assert.equal(p.ready(), 0, "a grey box on the first screen");
  p.$("box").replaceWith(Object.assign(p.w.document.createElement("img"), { id: "pic", src: PIC }));
  p.$("pic").style.width = "402px"; p.$("pic").style.height = "402px";
  p.$("pic").dispatchEvent(new p.w.Event("load"));
  await tick(10);
  assert.equal(p.ready(), 1);
});

test("build .27: a grey box below the first screen, a thin divider or a transparent box never holds the moon", async () => {
  const p = page(feed(post("a0", img("ok", { loading: false }) +
    `<div style="width:402px;height:1px;background-color:rgb(38, 38, 38)"></div>` +
    `<div style="width:60px;height:60px;background-color:transparent"></div>`) +
    `<div data-top="5000"><div style="width:402px;height:402px;background-color:rgb(38, 38, 38)"></div></div>`));
  await tick();
  assert.equal(p.ready(), 1);
});
