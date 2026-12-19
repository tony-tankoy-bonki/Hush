// Your own Profile (tony, 19 Dec, mockup A): Instagram's "yourname ⌄" at the
// top opened the account switcher, like the inbox did. It becomes a plain
// "Profile" title you can't tap; the gear (Instagram's settings and sign-out)
// stays; the Threads icon is hidden but keeps its room so the title stays
// centred. Hand-built from tony's screenshot (names replaced).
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
const tick = () => new Promise((r) => setTimeout(r, 50));

const CHEV = '<svg aria-label="Down chevron icon" role="img"><title>Down chevron icon</title><path d="M1 1"></path></svg>';
const profile = (chevron = CHEV) => `<!doctype html><html><head></head><body><section><main>
  <div id="hdr">
    <a id="gear" href="/accounts/edit/"><svg aria-label="Options"><title>Options</title></svg></a>
    <div id="acct" style="cursor: pointer"><div><span dir="auto"><span id="acctname">yourname</span></span></div><div>${chevron}</div></div>
    <a id="threads" href="https://www.threads.com/@yourname"><svg aria-label="Threads"><title>Threads</title></svg></a>
  </div>
  <div id="top"><img id="pic" alt="yourname's profile picture" src="data:image/gif;base64,R0lGODlhAQABAAAAACw=">
    <div><span id="sidename">yourname</span>
    <ul><li><span>12</span> posts</li><li><a href="/yourname/followers/"><span>180</span> followers</a></li><li><a href="/yourname/following/"><span>150</span> following</a></li></ul></div></div>
  <div id="bio"><span id="bioname">yourname</span><span>Your bio goes here</span></div>
  <a id="threadsbadge" href="https://www.threads.com/@yourname"><svg aria-label="Threads"><title>Threads</title></svg><span>yourname</span></a>
  </main>
  <div style="position: fixed; bottom: 0"><nav><a href="/">Home</a><a href="/direct/inbox/">Messages</a><a href="/yourname/"><img alt=""></a></nav></div>
</section></body></html>`;

async function load(url, html = profile()) {
  const dom = new JSDOM(html, { url, runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window;
  w.__instahush = {};
  w.__instahushNative = true;
  w.eval(SRC);
  windows.push(w);
  await tick();
  return w;
}
const $ = (w, id) => w.document.getElementById(id);
const css = (w) => w.document.getElementById("__ih-style").textContent;

test("own profile: the name button becomes a plain Profile title", async () => {
  const w = await load("https://www.instagram.com/yourname/");
  assert.ok($(w, "acct").classList.contains("__ih-accttitle"));
  assert.equal($(w, "acct").getAttribute("data-ih-title"), "Profile");
  assert.equal(w.document.querySelectorAll(".__ih-accttitle").length, 1);
});

test("own profile: the name by your photo and in your bio stay", async () => {
  const w = await load("https://www.instagram.com/yourname/");
  for (const id of ["sidename", "bioname", "top", "bio", "hdr"]) {
    assert.ok(!$(w, id).classList.contains("__ih-accttitle"), id);
  }
});

test("own profile: the gear stays, the Threads icon is hidden but keeps its room", async () => {
  const w = await load("https://www.instagram.com/yourname/");
  assert.equal($(w, "gear").className, "");
  assert.ok($(w, "threads").classList.contains("__ih-threads"));
  assert.match(css(w), /\.__ih-threads \{ visibility: hidden !important;/);
  assert.ok(!$(w, "threadsbadge").classList.contains("__ih-threads"), "a labelled Threads link is not the icon");
});

test("own profile: no tap on the title reaches Instagram", async () => {
  const w = await load("https://www.instagram.com/yourname/");
  const seen = [];
  for (const type of ["pointerdown", "touchstart", "click"]) $(w, "acct").addEventListener(type, () => seen.push(type));
  const ev = new w.MouseEvent("click", { bubbles: true, cancelable: true });
  $(w, "acctname").dispatchEvent(new w.MouseEvent("pointerdown", { bubbles: true }));
  $(w, "acctname").dispatchEvent(ev);
  assert.deepEqual(seen, []);
  assert.equal(ev.defaultPrevented, true);
});

test("own profile tabs get the same title", async () => {
  const w = await load("https://www.instagram.com/yourname/tagged/");
  assert.equal($(w, "acct").getAttribute("data-ih-title"), "Profile");
});

test("own profile without a chevron: the name is not renamed (the row still goes)", async () => {
  const w = await load("https://www.instagram.com/yourname/", profile("<span></span>"));
  assert.equal(w.document.querySelectorAll(".__ih-accttitle").length, 0);
});

test("someone else's profile keeps its name", async () => {
  const html = profile().replace(/yourname/g, "otheraccount").replace('<a href="/otheraccount/"><img', '<a href="/yourname/"><img');
  const w = await load("https://www.instagram.com/otheraccount/", html);
  assert.equal(w.document.querySelectorAll(".__ih-accttitle").length, 0);
});

// Profile v2 (tony, 19 Dec 21:30, mockup A): the whole top row goes; the
// name moves to Hush's tab bar and Instagram's settings to Hush's settings.
test("own profile: the whole top row (gear, name, Threads) is hidden", async () => {
  const w = await load("https://www.instagram.com/yourname/");
  assert.ok($(w, "hdr").classList.contains("__ih-profrow"));
  assert.match(css(w), /\.__ih-profrow \{ display: none !important; \}/);
  for (const id of ["top", "bio", "pic"]) assert.ok(!$(w, id).closest(".__ih-profrow"), id);
});

test("own profile: found when the chevron has only a <title> and a photo picker input comes first", async () => {
  const html = profile('<svg><title>Down chevron icon</title><path d="M1 1"></path></svg>')
    .replace("<main>", '<main><form><input type="file" accept="image/jpeg,image/png" style="display:none"></form>');
  const w = await load("https://www.instagram.com/yourname/", html);
  assert.ok($(w, "hdr").classList.contains("__ih-profrow"));
});

test("own profile: found from the gear when the name has no chevron", async () => {
  const w = await load("https://www.instagram.com/yourname/", profile("<span></span>"));
  assert.ok($(w, "hdr").classList.contains("__ih-profrow"));
});

test("someone else's profile keeps its top row", async () => {
  const html = profile().replace(/yourname/g, "otheraccount").replace('<a href="/otheraccount/"><img', '<a href="/yourname/"><img');
  const w = await load("https://www.instagram.com/otheraccount/", html);
  assert.equal(w.document.querySelectorAll(".__ih-profrow").length, 0);
});
