// Messages inbox (tony, 19 Dec, mockup A): Instagram's "yourname ⌄" account
// button opened its switch-accounts page, which Hush read as signed out, so
// you were thrown to Home behind the Instagram logo. It is now a plain
// "Messages" title that can't be tapped, and the "Messages" label above the
// chat list is hidden so it isn't said twice. Hand-built inbox from tony's
// screen recording (names replaced).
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
const inbox = (chevron = CHEV, acct = null) => `<!doctype html><html><head></head><body><section><main>
  <div id="hdr"><a id="back" href="/"><svg aria-label="Back"><title>Back</title></svg></a>
    ${acct || `<div id="acct" role="button" tabindex="0"><span id="acctname">yourname</span>${chevron}</div>`}
    <a id="compose" href="/direct/new/"><svg aria-label="New message"></svg></a></div>
  <input id="search" placeholder="Search">
  <div id="notes"><div role="button"><span>Your note</span></div></div>
  <div id="labelrow"><span id="label">Messages</span><a id="req" href="/direct/requests/">Requests</a></div>
  <div id="list">
    <div id="row1" role="button"><span>jamie</span><span>You: much love</span></div>
    <div id="row2" role="button"><span>Sam Lee</span><span>Say hi!</span></div>
  </div></main>
  <div style="position: fixed; bottom: 0"><nav><a href="/">Home</a><a href="/direct/inbox/">Messages</a><a href="/yourname/"><img alt=""></a></nav></div>
</section></body></html>`;

async function load(url, html = inbox()) {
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

test("inbox: the account button becomes a plain Messages title", async () => {
  const w = await load("https://www.instagram.com/direct/inbox/");
  assert.ok($(w, "acct").classList.contains("__ih-accttitle"));
  assert.equal($(w, "acct").getAttribute("aria-label"), "Messages");
  assert.match(css(w), /\.__ih-accttitle \{ font-size: 0 !important;/);
  assert.match(css(w), /\.__ih-accttitle::before \{ content: attr\(data-ih-title\);/);
  assert.equal($(w, "acct").getAttribute("data-ih-title"), "Messages");
});

test("inbox: the Messages label above the chats hides, Requests stays", async () => {
  const w = await load("https://www.instagram.com/direct/inbox/");
  assert.ok($(w, "label").classList.contains("__ih-inboxlabel"));
  assert.equal($(w, "req").className, "");
  assert.match(css(w), /\.__ih-inboxlabel \{ visibility: hidden !important; \}/);
});

test("inbox: tapping the title never reaches Instagram", async () => {
  const w = await load("https://www.instagram.com/direct/inbox/");
  let opened = false;
  $(w, "acct").addEventListener("click", () => { opened = true; });
  const ev = new w.MouseEvent("click", { bubbles: true, cancelable: true });
  $(w, "acctname").dispatchEvent(ev);
  assert.equal(opened, false);
  assert.equal(ev.defaultPrevented, true);
});

test("inbox: chats, notes, back and compose are untouched", async () => {
  const w = await load("https://www.instagram.com/direct/inbox/");
  for (const id of ["row1", "row2", "back", "compose", "notes", "search"]) {
    assert.ok(!$(w, id).classList.contains("__ih-accttitle"), id);
  }
  assert.equal(w.document.querySelectorAll(".__ih-accttitle").length, 1);
});

test("inbox: found by your own name when the chevron has no label", async () => {
  const w = await load("https://www.instagram.com/direct/inbox/", inbox("<svg><path></path></svg>"));
  assert.ok($(w, "acct").classList.contains("__ih-accttitle"));
});

test("a chat and other pages keep Instagram's header", async () => {
  for (const url of ["https://www.instagram.com/direct/t/1234/", "https://www.instagram.com/"]) {
    const w = await load(url);
    assert.equal(w.document.querySelectorAll(".__ih-accttitle, .__ih-inboxlabel").length, 0, url);
  }
});

// tony's phone, build .36: Instagram's real button. Its chevron icon carries
// a <title>, and the tap handler sits on a plain div with no button role.
const REAL = `<div id="acct" style="cursor: pointer"><div><span dir="auto"><span id="acctname">yourname</span></span></div>
  <div>${CHEV}</div></div>`;

test("inbox: the real button (icon with a title, no role) becomes the title", async () => {
  const w = await load("https://www.instagram.com/direct/inbox/", inbox(CHEV, REAL));
  assert.ok($(w, "acct").classList.contains("__ih-accttitle"));
  assert.equal(w.document.querySelectorAll(".__ih-accttitle").length, 1);
  for (const id of ["back", "compose", "hdr"]) assert.ok(!$(w, id).classList.contains("__ih-accttitle"), id);
});

test("inbox: no press or tap on the real button reaches Instagram", async () => {
  const w = await load("https://www.instagram.com/direct/inbox/", inbox(CHEV, REAL));
  const seen = [];
  for (const type of ["pointerdown", "mousedown", "touchstart", "click"]) {
    $(w, "acct").addEventListener(type, () => seen.push(type));
    w.document.body.addEventListener(type, () => seen.push("body " + type));
  }
  for (const type of ["pointerdown", "mousedown", "click"]) {
    $(w, "acctname").dispatchEvent(new w.MouseEvent(type, { bubbles: true, cancelable: true }));
  }
  $(w, "acctname").dispatchEvent(new w.Event("touchstart", { bubbles: true }));
  assert.deepEqual(seen, []);
});

test("inbox: a header row whose Back has no link still keeps Back and New message", async () => {
  const html = inbox(CHEV, REAL).replace('<a id="back" href="/">', '<div id="back" role="button">').replace("</svg></a>\n", "</svg></div>\n")
    .replace('<a id="compose" href="/direct/new/"><svg aria-label="New message"></svg></a>', '<div id="compose" role="button"><svg aria-label="New message"><title>New message</title></svg></div>');
  const w = await load("https://www.instagram.com/direct/inbox/", html);
  assert.ok($(w, "acct").classList.contains("__ih-accttitle"));
  assert.ok(!$(w, "hdr").classList.contains("__ih-accttitle"));
});
