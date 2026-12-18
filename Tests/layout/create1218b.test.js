// tony's phone, 18 Dec 2026 (menu-fix): Instagram's own web dropdown (plain
// divs, no roles, appended to <body>, "Post" / "Story" with icons) stayed
// open after the native menu, and the file chooser for Story showed at the
// far left. Hush now hides that dropdown whatever it is made of, taps the
// item (retrying the outer clickable), closes the dropdown, and parks photo
// inputs under the + while it works. Where iOS anchors the chooser can only
// be seen on a phone.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const { feedPage, post } = require("./pages");
const ENGINE = process.env.BROWSER || "webkit";

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
});
test.after(async () => { if (browser) await browser.close(); });

async function load(html) {
  const ctx = await browser.newContext({ viewport: { width: 402, height: 720 }, colorScheme: "dark" });
  const p = await ctx.newPage();
  await p.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: html }));
  await p.addInitScript(`window.__sent = []; window.webkit = { messageHandlers: { hush: { postMessage: (m) => window.__sent.push(m) } } };
    window.__instahush = {}; window.__instahushNative = true;`);
  await p.addInitScript(SRC);
  const errors = [];
  p.on("pageerror", (e) => errors.push(String(e)));
  await p.goto("https://www.instagram.com/");
  await p.waitForTimeout(400);
  return { ctx, page: p, errors };
}

// Instagram's dropdown as plain divs in a portal at the end of <body>.
//   delay: ms after the + tap it appears
//   inner: "ok" (the labelled item handles clicks) | "swallow" (the inner item
//          eats the click; only the outer clickable div acts)
//   closeOn: "escape" | "outside" | "never"
// A picked item clicks a (counted) file input, like Instagram's picker does.
const DROPDOWN = ({ delay = 0, inner = "ok", closeOn = "escape", detached = false } = {}) => `<script>
  window.__picked = []; window.__fileClicks = 0; window.__seen = [];
  document.getElementById("plus").addEventListener("click", (e) => {
    e.preventDefault();
    const open = () => {
      if (document.getElementById("igdd")) return;
      document.body.insertAdjacentHTML("beforeend",
        '<div id="igdd" style="position:fixed;top:50px;right:8px;width:150px;height:96px;background:#262626;border-radius:12px;z-index:50">' +
        '<div id="o-post" class="clk"><div id="i-post" class="inner"><div><svg></svg></div><div><span>Post</span></div></div></div>' +
        '<div id="o-story" class="clk"><div id="i-story" class="inner"><div><svg></svg></div><div><span>Story</span></div></div></div></div>');
      const dd = document.getElementById("igdd");
      for (const id of ["post", "story"]) {
        const outer = document.getElementById("o-" + id), inn = document.getElementById("i-" + id);
        outer.setAttribute("role", "button"); outer.tabIndex = 0;
        const act = () => {
          window.__picked.push(id);
          const f = document.createElement("input"); f.type = "file"; f.id = "file-" + id;
          f.addEventListener("click", () => { window.__fileClicks++; });
          if (!${detached}) document.body.appendChild(f);
          f.click();
        };
        outer.addEventListener("click", act);
        if ("${inner}" === "swallow") inn.addEventListener("click", (ev) => ev.stopPropagation());
      }
      if ("${closeOn}" === "escape") document.addEventListener("keydown", (ev) => { if (ev.key === "Escape") dd.remove(); });
      if ("${closeOn}" === "outside") document.addEventListener("click", (ev) => { if (!dd.contains(ev.target)) dd.remove(); });
    };
    ${delay} ? setTimeout(open, ${delay}) : open();
  });
  (function frame() {
    const m = document.getElementById("igdd");
    if (m) { let o = 1; for (let x = m; x; x = x.parentElement) o *= +getComputedStyle(x).opacity; window.__seen.push(o); }
    requestAnimationFrame(frame);
  })();
</script></body>`;
const FEED = feedPage(post("p1", "pal") + '<div><textarea></textarea><button id="cpost">Post</button></div>');
const page = (opts) => FEED.replace("</body>", DROPDOWN(opts));
const classes = (p) => p.evaluate(() => document.documentElement.className);

for (const [kind, id] of [["createPost", "post"], ["createStory", "story"]]) {
  for (const delay of [0, 120]) {
    test(`${kind}, IG dropdown of plain divs (${delay ? delay + "ms later" : "at once"}): never visible, "${id}" tapped, file input clicked, dropdown closed, no classes left`, async () => {
      const { ctx, page: p, errors } = await load(page({ delay }));
      assert.equal(await p.evaluate((k) => window.__instahushAction(k), kind), "clicked");
      await p.waitForTimeout(2000);
      assert.match(await classes(p), /__ih-picker/, "inputs still parked while the chooser opens");
      await p.waitForTimeout(1500);
      assert.deepEqual(await p.evaluate(() => window.__picked), [id]);
      assert.ok(await p.evaluate(() => window.__fileClicks + window.__sent.filter((m) => m && m.pick).length) >= 1, "file chooser triggered (the app's photo picker asked for)");
      const seen = await p.evaluate(() => window.__seen);
      assert.ok(seen.length > 0 && seen.every((o) => o === 0), "never visible: " + seen.slice(0, 10).join(","));
      assert.equal(await p.$("#igdd"), null, "dropdown closed");
      assert.doesNotMatch(await classes(p), /__ih-(creating|picker)/);
      assert.equal(await p.evaluate(() => document.querySelectorAll(".__ih-ghost").length), 0);
      assert.deepEqual(errors, []);
      await ctx.close();
    });
  }
}

test("the first element ignores the tap, its outer clickable ancestor accepts it: the retry gets it done", async () => {
  const { ctx, page: p } = await load(page({ inner: "swallow" }));
  await p.evaluate(() => window.__instahushAction("createPost"));
  await p.waitForTimeout(2000);
  assert.deepEqual(await p.evaluate(() => window.__picked), ["post"]);
  assert.ok(await p.evaluate(() => window.__fileClicks + window.__sent.filter((m) => m && m.pick).length) >= 1);
  assert.equal(await p.$("#igdd"), null);
  await ctx.close();
});

test("a detached file input (never in the page) still counts as the chooser: no needless retry", async () => {
  const { ctx, page: p } = await load(page({ detached: true, closeOn: "never" }));
  await p.evaluate(() => window.__instahushAction("createPost"));
  await p.waitForTimeout(2000);
  assert.deepEqual(await p.evaluate(() => window.__picked), ["post"], "tapped exactly once");
  await ctx.close();
});

test("a dropdown that only closes on a tap outside is closed, then the ghost class is gone", async () => {
  const { ctx, page: p } = await load(page({ closeOn: "outside" }));
  await p.evaluate(() => window.__instahushAction("createStory"));
  await p.waitForTimeout(2000);
  assert.equal(await p.$("#igdd"), null, "closed");
  assert.equal(await p.evaluate(() => document.querySelectorAll(".__ih-ghost").length), 0);
  await ctx.close();
});

test("a dropdown that cannot be closed is shown again after 1.5s (never left invisible)", async () => {
  const { ctx, page: p } = await load(page({ closeOn: "never" }));
  await p.evaluate(() => window.__instahushAction("createPost"));
  await p.waitForTimeout(700);
  assert.equal(await p.evaluate(() => document.querySelectorAll(".__ih-ghost").length), 1, "still hidden at 0.7s");
  await p.waitForTimeout(1500);
  assert.equal(await p.evaluate(() => document.querySelectorAll(".__ih-ghost").length), 0, "ghost removed");
  assert.equal(await p.evaluate(() => +getComputedStyle(document.getElementById("igdd")).opacity), 1);
  await ctx.close();
});

for (const kind of ["createPost", "createStory"]) {
  test(`${kind} with no menu ever: cleanup, no classes left`, async () => {
    const { ctx, page: p } = await load(FEED);
    assert.equal(await p.evaluate((k) => window.__instahushAction(k), kind), "clicked");
    await p.waitForTimeout(1900);
    assert.doesNotMatch(await classes(p), /__ih-(creating|picker|ghost)/);
    assert.equal(await p.evaluate(() => window.__instahushCreateState), "nomenu");
    await ctx.close();
  });
}

test("file inputs sit top-right only while creating, then go back", async () => {
  const html = FEED.replace("</body>", '<input type="file" id="f0" style="display:none"></body>');
  const { ctx, page: p } = await load(html + "");
  const box = () => p.$eval("#f0", (e) => { const r = e.getBoundingClientRect(); const s = getComputedStyle(e); return { x: r.right, y: r.top, w: r.width, display: s.display, pos: s.position }; });
  assert.equal((await box()).display, "none");
  await p.evaluate(() => window.__instahushAction("createPost"));
  await p.waitForTimeout(150);
  let b = await box();
  assert.equal(b.pos, "fixed"); assert.equal(b.w, 44); assert.equal(b.y, 96); assert.equal(b.x, 402 - 12);
  // an input added while creating is moved too
  await p.evaluate(() => { const f = document.createElement("input"); f.type = "file"; f.id = "f1"; document.body.appendChild(f); });
  assert.equal(await p.$eval("#f1", (e) => getComputedStyle(e).position), "fixed");
  await p.waitForTimeout(5000);
  b = await box();
  assert.equal(b.display, "none", "back to how the page had it");
  await ctx.close();
});

test("a comment form's own \"Post\" button is never tapped", async () => {
  const { ctx, page: p } = await load(page({}));
  const clicked = await p.evaluate(() => {
    let c = false;
    document.getElementById("cpost").addEventListener("click", () => { c = true; });
    window.__instahushAction("createPost");
    return new Promise((r) => setTimeout(() => r(c), 1800));
  });
  assert.equal(clicked, false);
  assert.deepEqual(await p.evaluate(() => window.__picked), ["post"]);
  await ctx.close();
});

test("createPost on a page with no +: 'missing', nothing left behind", async () => {
  const { ctx, page: p } = await load("<!doctype html><body><main role='main'>x</main></body>");
  assert.equal(await p.evaluate(() => window.__instahushAction("createPost")), "missing");
  assert.doesNotMatch(await classes(p), /__ih-(creating|picker)/);
  await ctx.close();
});
