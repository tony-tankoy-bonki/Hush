// tony's recording (19 Dec): tapping Followers opened the list sheet, the moon
// went away as soon as Instagram drew the Search box, and Instagram's grey
// placeholder rows showed instead; after the 4 real followers came in, ~6 grey
// rows stayed stuck under them. hush.js now says `ready` on a list page only
// for a real person row (or an empty-list message), and marks the grey
// placeholder rows __ih-skel (invisible).
//
// jsdom has no layout: getBoundingClientRect is faked from inline styles
// (width/height in px; a box without a height is as tall as its children,
// side by side for display:flex, stacked otherwise; text is 18px).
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
    return el.style.display === "flex" && el.style.flexDirection !== "column"
      ? Math.max(...hs) : hs.reduce((a, b) => a + b, 0);
  }
  w.Element.prototype.getBoundingClientRect = function () {
    if (gone(this)) return { x: 0, y: 0, top: 0, left: 0, right: 0, bottom: 0, width: 0, height: 0 };
    const h = height(this);
    const wd = h > 0 ? (px(this.style.width) ?? 402) : 0;
    return { x: 0, y: 0, top: 0, left: 0, right: wd, bottom: h, width: wd, height: h };
  };
}

function page(body, { url = "https://www.instagram.com/tonybxy/followers/", sheet = "list" } = {}) {
  const dom = new JSDOM(`<!doctype html><html><head></head><body>${body}</body></html>`,
    { url, runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window;
  const sent = [];
  fakeLayout(w);
  // jsdom never loads pictures: they count as loaded here (see pictures.test.js).
  Object.defineProperty(w.HTMLImageElement.prototype, "complete", { get() { return true; } });
  Object.defineProperty(w.HTMLImageElement.prototype, "naturalWidth", { get() { return 100; } });
  w.__instahush = {};
  w.__instahushNative = true;
  if (sheet) w.__instahushSheet = sheet;
  w.webkit = { messageHandlers: { hush: { postMessage: (m) => sent.push(m) } } };
  w.eval(SRC);
  windows.push(w);
  return { w, sent, $: (id) => w.document.getElementById(id), ready: () => sent.filter((m) => m.ready === true).length };
}

const GREY = "background-color: rgb(239, 239, 239)";
const skel = (id) => `<div id="${id}" style="display:flex;height:60px;padding:8px 16px">` +
  `<div style="width:44px;height:44px;border-radius:50%;${GREY}"></div>` +
  `<div style="display:flex;flex-direction:column;height:32px">` +
  `<div style="width:140px;height:12px;border-radius:4px;${GREY}"></div>` +
  `<div style="width:90px;height:12px;border-radius:4px;${GREY}"></div></div></div>`;
const skels = (n, from = 0) => Array.from({ length: n }, (_, i) => skel("sk" + (from + i))).join("");
const GIF = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";
const row = (id, name, full, btn = "Remove") => `<div id="${id}" style="display:flex;height:60px;padding:8px 16px">` +
  `<a href="/${name}/"><img alt="${name}'s profile picture" src="${GIF}" style="width:44px;height:44px;border-radius:50%;${GREY}"></a>` +
  `<div style="display:flex;flex-direction:column"><a href="/${name}/"><span>${name}</span></a><span>${full}</span></div>` +
  `<div><button>${btn}</button></div></div>`;
const rows = () => row("r0", "maya", "Maya P") + row("r1", "kit", "Kit K") + row("r2", "pal", "Pal A", "Follow") + row("r3", "jo.b", "Jo B");

const HEAD = `<header id="head"><div><span>tonybxy</span></div></header>` +
  `<div role="tablist" id="tabs"><a role="tab" href="/tonybxy/followers/">4 followers</a><a role="tab" href="/tonybxy/following/">120 following</a></div>`;
const SEARCH = `<div id="search" style="display:flex;height:36px;border-radius:8px;${GREY}">` +
  `<div id="glass" style="width:16px;height:16px;${GREY}"></div><input aria-label="Search input" placeholder="Search" style="height:36px"></div>`;
const listPage = (list) => `<main role="main">${HEAD}${SEARCH}<div id="list">${list}</div></main>`;
const marked = (el) => el.classList.contains("__ih-skel");

test("list sheet: search box and grey rows only is not ready; the grey rows are marked and invisible", async () => {
  const { w, $, ready } = page(listPage(skels(6)));
  await tick();
  assert.equal(ready(), 0, "the moon stays up");
  assert.ok(!w.document.documentElement.classList.contains("__ih-ready"));
  for (let i = 0; i < 6; i++) assert.ok(marked($("sk" + i)), "sk" + i);
  assert.equal(w.getComputedStyle($("sk0")).visibility, "hidden");
  for (const id of ["search", "glass", "head", "tabs", "list"]) assert.ok(!marked($(id)), id + " untouched");
  assert.ok(!w.document.querySelector("main.__ih-skel, body.__ih-skel"));
});

test("list sheet: real rows come in above the grey rows: ready, stuck grey rows stay hidden, real rows untouched", async () => {
  const { w, $, ready, sent } = page(listPage(skels(6)));
  await tick();
  assert.equal(ready(), 0);
  $("list").insertAdjacentHTML("afterbegin", rows());
  await tick();
  assert.equal(ready(), 1, "ready once the people show");
  assert.ok(w.document.documentElement.classList.contains("__ih-ready"));
  for (let i = 0; i < 6; i++) assert.ok(marked($("sk" + i)), "trailing sk" + i + " still hidden");
  for (let i = 0; i < 4; i++) {
    assert.ok(!marked($("r" + i)), "r" + i);
    assert.equal($("r" + i).querySelector(".__ih-skel"), null, "nothing inside r" + i);
    assert.ok(!$("r" + i).closest(".__ih-skel"));
  }
  assert.ok(!sent.some((m) => m.openList), "no list opened from inside the sheet");
});

test("list sheet: real rows with grey rows already under them on first scan", async () => {
  const { $, ready } = page(listPage(rows() + skels(6)));
  await tick();
  assert.equal(ready(), 1);
  for (let i = 0; i < 6; i++) assert.ok(marked($("sk" + i)));
  for (let i = 0; i < 4; i++) assert.ok(!marked($("r" + i)));
});

test("a grey row that fills in with a person loses its mark", async () => {
  const { $ } = page(listPage(skels(2)));
  await tick();
  assert.ok(marked($("sk0")));
  $("sk0").insertAdjacentHTML("beforeend", '<a href="/maya/"><span>maya</span></a>');
  await tick();
  assert.ok(!marked($("sk0")), "content inside: shown again");
  assert.ok(marked($("sk1")));
});

for (const msg of ["No followers", "You2019ll see all the people who follow you here.", "You'll see all the people who follow you here.", "No one has liked this yet"]) {
  test(`list sheet: empty-list message "${msg}" is ready`, async () => {
    const { ready } = page(listPage(`<div style="display:flex;flex-direction:column"><span>${msg}</span></div>`));
    await tick();
    assert.equal(ready(), 1);
  });
}

test("list sheet: some other row-free message is ready after a short wait", async () => {
  const { ready } = page(listPage("<div><span>Only tonybxy can see all followers of this account.</span></div>"));
  await tick();
  assert.equal(ready(), 0, "not at once");
  await tick(1700);
  assert.equal(ready(), 1);
});

test("list sheet: the heading, tabs and search box alone never make it ready", async () => {
  const { ready } = page(listPage(""));
  await tick(1700);
  assert.equal(ready(), 0);
});

test("liked_by and following pages in a normal tab: same rules", async () => {
  for (const url of ["https://www.instagram.com/p/ABC123/liked_by/", "https://www.instagram.com/tonybxy/following/"]) {
    const { $, ready } = page(listPage(skels(3)), { url, sheet: "" });
    await tick();
    assert.equal(ready(), 0, url);
    assert.ok(marked($("sk0")), url);
    $("list").insertAdjacentHTML("afterbegin", row("r0", "maya", "Maya P"));
    await tick();
    assert.equal(ready(), 1, url);
  }
});

test("Activity sheet: grey placeholder rows are hidden too", async () => {
  const body = `<main role="main"><div><span>Notifications</span></div><div id="list">` +
    `<div id="n0" style="display:flex;height:60px"><a href="/maya/"><img alt="" src="${GIF}" style="width:44px;height:44px"></a><span>maya liked your post.</span></div>` +
    skels(3) + `</div></main>`;
  const { $ } = page(body, { url: "https://www.instagram.com/notifications/", sheet: "activity" });
  await tick();
  assert.ok(marked($("sk0")) && marked($("sk2")));
  assert.ok(!marked($("n0")));
});

test("feed and chats: grey boxes are left alone, readiness unchanged", async () => {
  const feed = page(`<main role="main">${skels(2)}</main>`, { url: "https://www.instagram.com/", sheet: "" });
  await tick();
  assert.ok(!marked(feed.$("sk0")), "feed");
  assert.equal(feed.ready(), 0);
  const chat = page(`<main role="main">${skels(2)}<input aria-label="Message" style="height:36px"></main>`,
    { url: "https://www.instagram.com/direct/t/1/", sheet: "" });
  await tick();
  assert.ok(!marked(chat.$("sk0")), "chat");
  assert.equal(chat.ready(), 0, "grey boxes on the first screen hold the moon a moment (build .27)");
  await tick(2100);
  assert.equal(chat.ready(), 1, "but never past the cap");
});

test("profile and Messages inbox: grey placeholder rows hidden; ready waits for them to go (at most 2s)", async () => {
  for (const url of ["https://www.instagram.com/maya/", "https://www.instagram.com/direct/inbox/"]) {
    const p = page(`<main role="main"><div><a href="/maya/" style="height:30px"><span>maya</span></a></div><div id="list">${skels(2)}</div></main>`,
      { url, sheet: "" });
    await tick();
    assert.ok(marked(p.$("sk0")) && marked(p.$("sk1")), url + ": marked");
    assert.equal(p.ready(), 0, url + ": the moon waits while the placeholder is up");
    p.$("list").innerHTML = row("r0", "kit", "Kit K");
    await tick();
    assert.equal(p.ready(), 1, url + ": ready once the real rows replace it");
    assert.ok(!marked(p.$("r0")));
  }
  const stuck = page(`<main role="main"><div><a href="/maya/" style="height:30px"><span>maya</span></a></div>${skels(2)}</main>`,
    { url: "https://www.instagram.com/maya/", sheet: "" });
  await tick(1800);
  assert.equal(stuck.ready(), 0);
  await tick(400);
  assert.equal(stuck.ready(), 1, "never held past the cap");
});

test("profile: the post grid's tiles (links with pictures) are never marked", async () => {
  const tile = (i) => `<a id="t${i}" href="/p/C${i}/" style="width:130px;height:130px;display:flex;${GREY}"><img alt="" src="${GIF}" style="width:130px;height:130px"></a>`;
  const empty = (i) => `<div id="e${i}" style="display:flex;height:40px"><a href="/p/X${i}/" style="width:40px;height:40px;${GREY}"></a><a href="/p/Y${i}/" style="width:40px;height:40px;${GREY}"></a></div>`;
  const { $, ready } = page(`<main role="main"><header><span>maya</span></header><div style="display:flex">${tile(0)}${tile(1)}${tile(2)}</div>${empty(0)}</main>`,
    { url: "https://www.instagram.com/maya/", sheet: "" });
  await tick();
  assert.equal(ready(), 1);
  assert.equal($("t0").closest(".__ih-skel"), null);
  assert.equal(w_q($("t0")), 0);
  assert.ok(!marked($("e0")), "grey tiles that are links: real");
});
const w_q = (el) => el.ownerDocument.querySelectorAll(".__ih-skel").length;

test("a lone grey box (a divider or dot) is never marked", async () => {
  const { $ } = page(listPage(row("r0", "maya", "Maya P") + `<div id="line" style="display:flex;height:20px"><div style="height:8px;${GREY}"></div></div>`));
  await tick();
  assert.ok(!marked($("line")));
});
