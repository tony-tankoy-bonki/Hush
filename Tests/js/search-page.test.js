const test = require("node:test");
const assert = require("node:assert");
const path = require("node:path");
const fs = require("node:fs");
const { JSDOM } = require("jsdom");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/search-page.js"), "utf8");
const FIXTURE = fs.readFileSync(path.join(__dirname, "../fixtures/pages/search.html"), "utf8");
const URL = "https://www.instagram.com/explore/search/";
const FAST = { pollMs: 20, timeoutMs: 2000 };

const windows = [];
test.after(() => windows.forEach((w) => w.close()));

function load(html = FIXTURE) {
  const dom = new JSDOM(html, { url: URL, runScripts: "outside-only", pretendToBeVisual: true });
  const w = dom.window;
  w.eval(SRC);
  windows.push(w);
  return w;
}

const GIF = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";
const VERIFIED = '<svg aria-label="Verified" role="img" viewBox="0 0 40 40"><title>Verified</title><circle cx="20" cy="20" r="18"/></svg>';

function row(href, name, sub, { src = GIF, verified = false } = {}) {
  return `<div style="display:flex;align-items:center;gap:12px;padding:8px 16px"><a href="${href}" role="link" style="display:flex;flex:1">` +
    `<img alt="${name}'s profile picture" src="${src}"><div style="display:flex;flex-direction:column">` +
    `<div style="display:flex"><span style="font-weight:600">${name}</span>${verified ? VERIFIED : ""}</div>` +
    `<span style="color:#a8a8a8">${sub}</span></div></a></div>`;
}

const SAM_RESULTS = [
  row("/samantha.k/", "samantha.k", "Samantha K", { src: "https://cdn.example.com/a.jpg", verified: true }),
  row("/sam/", "sam", "Sam Ple • Following", { src: "https://cdn.example.com/b.jpg" }),
  `<div><a href="/explore/tags/sam/" role="link"><img src="https://cdn.example.com/t.jpg"><span>#sam</span></a></div>`,
  `<div><a href="/explore/locations/1/sam-town/" role="link"><img src="https://cdn.example.com/l.jpg"><span>Sam Town</span></a></div>`,
  row("https://www.instagram.com/sam_the_dog/", "sam_the_dog", "Sam · Dog", { src: "http://insecure.example.com/c.jpg" }),
  row("/SAM/", "SAM", "Duplicate"),
].join("");

// Simulates Instagram: after a delay, replaces the Recent block with results.
function simulate(w, { delay = 120, render = (q) => (q === "zzqx" ? null : SAM_RESULTS) } = {}) {
  const input = w.document.querySelector('input[aria-label="Search input"]');
  const typed = [];
  let timer = null;
  input.addEventListener("input", (e) => {
    typed.push(e.target.value);
    clearTimeout(timer);
    const q = e.target.value;
    if (!q) return;
    timer = setTimeout(() => {
      const recent = w.document.querySelector('[data-fixture="recent"]');
      const html = render(q);
      if (html === undefined) return;
      recent.innerHTML = html === null ? "<span>No results found.</span>" : html;
    }, delay);
  });
  return typed;
}

test("ready when the search box is on the page", () => {
  const w = load();
  assert.equal(w.__hushSearchReady(), true);
  const bare = load("<!doctype html><html><body><main><p>hi</p></main></body></html>");
  assert.equal(bare.__hushSearchReady(), false);
});

test("injecting twice is harmless", () => {
  const w = load();
  w.eval(SRC);
  assert.equal(typeof w.__hushSearch, "function");
  assert.equal(w.__hushSearchCollect().length, 2);
});

test("collect reads the Recent list, skipping hashtags and the tab bar", () => {
  const w = load();
  const users = w.__hushSearchCollect();
  assert.deepEqual(users.map((u) => u.username), ["sam", "pal"]);
  assert.equal(users[0].fullName, "Sam Ple");
  assert.equal(users[1].fullName, "Pal Ace");
  assert.equal(users[0].picture, "", "data: pictures are dropped");
  assert.equal(users[0].verified, false);
});

test("search 'sam' returns people results natively", async () => {
  const w = load();
  const typed = simulate(w);
  const res = await w.__hushSearch("sam", FAST);
  assert.deepEqual(typed, ["", "sam"], "clears then types via input events");
  assert.equal(w.document.querySelector("input").value, "sam");
  assert.equal(res.status, "ok");
  assert.deepEqual(res.users.map((u) => u.username), ["samantha.k", "sam", "sam_the_dog"]);
  assert.deepEqual(res.users[0], {
    username: "samantha.k", fullName: "Samantha K", picture: "https://cdn.example.com/a.jpg", verified: true,
  });
  assert.equal(res.users[1].fullName, "Sam Ple");
  assert.equal(res.users[1].verified, false);
  assert.equal(res.users[2].fullName, "Sam");
  assert.equal(res.users[2].picture, "", "http pictures are dropped");
});

test("the Recent list alone is not returned as results", async () => {
  const w = load();
  simulate(w, { delay: 600 });
  const started = Date.now();
  const res = await w.__hushSearch("sam", FAST);
  assert.ok(Date.now() - started >= 600, "waited for results to render");
  assert.equal(res.status, "ok");
  assert.ok(!res.users.some((u) => u.username === "pal"), "Recent row not in results");
});

test("Recent list is accepted after 2.5s if it never changes", async () => {
  const w = load();
  simulate(w, { render: () => undefined });
  const res = await w.__hushSearch("sam", { pollMs: 50, timeoutMs: 5000 });
  assert.equal(res.status, "ok");
  assert.deepEqual(res.users.map((u) => u.username), ["sam", "pal"]);
});

test("no results", async () => {
  const w = load();
  simulate(w);
  const res = await w.__hushSearch("zzqx", FAST);
  assert.deepEqual(res, { status: "none", users: [] });
});

test("noinput on a page without a search box", async () => {
  const w = load("<!doctype html><html><body><main><a href='/sam/'><img src='https://x/a.jpg'></a></main></body></html>");
  const res = await w.__hushSearch("sam", FAST);
  assert.deepEqual(res, { status: "noinput", users: [] });
});

test("falls back to the first visible text input", () => {
  const w = load("<!doctype html><html><body><main><input type='hidden'><input type='text' id='q' style='display:block'></main></body></html>");
  assert.equal(w.__hushSearchReady(), true);
  const w2 = load("<!doctype html><html><body><main><input type='text' style='display:none'></main></body></html>");
  assert.equal(w2.__hushSearchReady(), false);
});

test("reserved routes, duplicates and links without pictures are skipped", () => {
  const routes = ["explore", "reels", "reel", "direct", "accounts", "p", "stories", "tv", "api", "web",
    "create", "notifications", "about", "legal", "developer"];
  const links = routes.map((r) => `<a href="/${r}/"><img src="https://x/${r}.jpg"><span>${r}</span></a>`).join("") +
    `<a href="/alice/"><img src="https://x/a.jpg"><span>alice</span><span>Alice A</span></a>` +
    `<a href="/Alice"><img src="https://x/a2.jpg"><span>Alice dup</span></a>` +
    `<a href="/bob/"><span>bob, no picture</span></a>` +
    `<a href="/p/abc/"><img src="https://x/p.jpg"></a>` +
    `<a href="https://example.com/carol/"><img src="https://x/c.jpg"></a>` +
    `<a href="/dave/?hl=en"><img src="https://x/d.jpg"><div title="verified"></div></a>` +
    `<a href="/way.too.long.username.over.thirty.chars/"><img src="https://x/l.jpg"></a>`;
  const w = load(`<!doctype html><html><body><main>${links}</main><a href="/outside/"><img src="https://x/o.jpg"></a></body></html>`);
  const users = w.__hushSearchCollect();
  assert.deepEqual(users.map((u) => u.username), ["alice", "dave"]);
  assert.equal(users[0].fullName, "Alice A");
  assert.equal(users[1].verified, true);
});

test("timeout when Instagram never renders", async () => {
  const w = load();
  const recent = w.document.querySelector('[data-fixture="recent"]');
  recent.remove();
  simulate(w, { render: () => undefined });
  const res = await w.__hushSearch("sam", { pollMs: 20, timeoutMs: 200 });
  assert.deepEqual(res, { status: "timeout", users: [] });
});

test("timeout returns a partial list that differs from Recent", async () => {
  const w = load();
  const input = w.document.querySelector("input");
  let n = 0;
  let iv = null;
  input.addEventListener("input", () => {
    // Keeps changing, so it never settles.
    clearInterval(iv);
    iv = setInterval(() => {
      n += 1;
      w.document.querySelector('[data-fixture="recent"]').innerHTML = row(`/user${n}/`, `user${n}`, "U");
    }, 15);
  });
  const res = await w.__hushSearch("u", { pollMs: 20, timeoutMs: 200 });
  clearInterval(iv);
  assert.equal(res.status, "timeout");
  assert.equal(res.users.length, 1);
  assert.match(res.users[0].username, /^user\d+$/);
});

test("a newer search cancels the older one still waiting", async () => {
  const w = load();
  simulate(w, { delay: 200 });
  const first = w.__hushSearch("sa", FAST);
  await new Promise((r) => setTimeout(r, 30));
  const second = w.__hushSearch("sam", FAST);
  const [a, b] = await Promise.all([first, second]);
  assert.equal(a.status, "cancelled");
  assert.equal(b.status, "ok");
  assert.equal(w.document.querySelector("input").value, "sam");
});

test("tony's phone (18 Dec 23:56): searching never focuses Instagram's box, so Hush's field keeps the keyboard", async () => {
  const w = load();
  simulate(w);
  const before = w.document.activeElement;
  const res = await w.__hushSearch("sam", FAST);
  assert.equal(res.status, "ok");
  assert.equal(w.document.activeElement, before, "focus never moves into the page");
});

test("tony's phone (18 Dec 23:56): a Verified or Following label is never taken as the name", async () => {
  const w = load();
  simulate(w, {
    render: () =>
      '<a href="/tomhardy/"><img src="https://scontent.cdninstagram.com/t.jpg"><span>tomhardy</span><span>Verified</span><span>Tom Hardy</span></a>' +
      '<a href="/kit/"><img src="https://scontent.cdninstagram.com/k.jpg"><span>kit</span><span>Following</span></a>',
  });
  const res = await w.__hushSearch("tom", FAST);
  assert.equal(res.users[0].fullName, "Tom Hardy");
  assert.equal(res.users[1].fullName, "");
});
