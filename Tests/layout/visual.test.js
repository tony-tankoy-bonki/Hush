// Visual regression checks for the hand-built Instagram pages, with hush.js
// running as it does in the app (native mode: the app draws its own top and
// bottom bars, so the web page must start right at y=0).
//
// For every screen, at iPhone SE (375x667) and Pro Max (430x932), light and dark:
//  1. Geometry, measured in the page:
//     - no top gap: the screen's first element sits at y=0, and nothing painted
//       starts more than a few px down (catches empty bands under the Hush bar);
//     - no overlaps: no visible text, icon, image or button draws over another;
//     - icon/tab rows: icons level, evenly spaced and centred within 1px;
//     - dark mode: no white block anywhere, at first paint or once settled.
//  2. Pixels: the screenshot is compared with a baseline PNG in
//     baselines/<engine>/ (WebKit in CI, Chromium locally render differently).
//     A missing baseline is written and the test passes, so new screens
//     bootstrap; UPDATE_BASELINES=1 rewrites them all. On a mismatch the
//     actual image and a diff (changed pixels in red) go to out/diff/.
//     With VISUAL_PIXELS=warn (set in CI) a mismatch is a warning, not a failure.
// Every screenshot is also saved to out/screens/<engine>/, and new baselines
// to out/new-baselines/<engine>/, for the CI artifact.
//
//   BROWSER=chromium node --test Tests/layout/visual.test.js
// Needs playwright, pngjs@7 and pixelmatch@5 (see the layout-tests job), e.g.
//   npm install --prefix /tmp/vis pngjs@7.0.0 pixelmatch@5.3.0
//   NODE_PATH=$(npm root -g):/tmp/vis/node_modules BROWSER=chromium node --test Tests/layout/*.test.js
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");
const pw = require("playwright");
// pngjs and pixelmatch are installed in CI. Locally, without them, the
// geometry checks still run and the pixel checks are skipped; in CI a missing
// package is a failure.
let PNG, pixelmatch;
try { ({ PNG } = require("pngjs")); pixelmatch = require("pixelmatch"); } catch (e) {
  if (process.env.CI) throw e;
}
const { REAL, feedPage, GAPS, post } = require("./pages");

const SRC = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/hush.js"), "utf8");
const read = (f) => fs.readFileSync(path.join(__dirname, f), "utf8");
const ENGINE = process.env.BROWSER || "webkit";
const UPDATE = process.env.UPDATE_BASELINES === "1";
const BASELINES = path.join(__dirname, "baselines", ENGINE);
const OUT = path.join(__dirname, "out");
// Share of pixels allowed to differ from the baseline (after pixelmatch's own
// per-pixel colour threshold and anti-aliasing filter).
const MAX_DIFF = Number(process.env.VISUAL_MAX_DIFF || 0.0005);
// VISUAL_PIXELS=warn (CI): a baseline mismatch is listed in out/pixel-diffs.txt
// and shown as a warning instead of failing, so screenshots never hold up the
// IPA. The geometry and dark-mode checks always fail the run.
const PIXELS_WARN = process.env.VISUAL_PIXELS === "warn";
const TOL = 1; // px, for alignment
const TOP_SLACK = 16; // px: real gaps seen so far were 44-130px

const DEVICES = [
  { id: "se", width: 375, height: 667 },
  { id: "promax", width: 430, height: 932 },
];
const SCHEMES = ["light", "dark"];
const tray = `<div id="tray" style="height:110px;display:flex;gap:12px;padding:0 12px;align-items:center">` +
  ["pal", "sam", "kit"].map((u) => `<a href="/stories/${u}/1/" style="display:flex;flex-direction:column;align-items:center;color:#fff;text-decoration:none">` +
    `<img alt="" style="width:64px;height:64px;border-radius:50%;background:#777"><span>${u}</span></a>`).join("") + `</div>`;

// first: the element that must sit at y=0 (empty: a feed left empty by hiding,
// where nothing at all may be painted: Instagram's own empty page). rows: containers whose icons must
// be level, evenly spaced and centred. darkReady: the page has a dark theme,
// so in dark mode nothing may be white.
const SCREENS = [
  { id: "foryou", url: "/", html: read("foryou.html"), empty: true, waitFor: "html.__ih-ready", darkReady: true },
  { id: "real-header", url: "/", html: REAL, empty: true, waitFor: "html.__ih-ready", darkReady: true },
  { id: "following", url: "/?variant=following", html: read("following.html"), empty: true, waitFor: "html.__ih-ready" },
  { id: "feed", url: "/", html: feedPage(GAPS["padding on the feed column"]), first: "#p1", darkReady: true },
  { id: "feed-stories", url: "/", html: feedPage(`<div>${tray}<div>${post("p1", "tonybxy")}${post("p2", "pal")}</div></div>`), first: "#tray", darkReady: true },
  ...["A", "C", "D"].map((v) => ({ id: `profile-${v}`, url: `/someuser/?v=${v}`, html: read("bar.html"),
    first: '[data-fixture="profile-tabs"]', rows: ['[data-fixture="profile-tabs"]'] })),
];

let browser;
test.before(async () => {
  const opts = process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {};
  browser = await pw[ENGINE].launch(opts);
  // Leftovers from an earlier run would look like this run's results.
  for (const d of ["diff", "new-baselines", "screens"]) fs.rmSync(path.join(OUT, d, ENGINE), { recursive: true, force: true });
  fs.rmSync(path.join(OUT, "pixel-diffs.txt"), { force: true });
});
test.after(async () => { if (browser) await browser.close(); });

// Runs in the page: what is actually on screen.
function inspect(rowSels) {
  const W = innerWidth, H = innerHeight;
  const hiddenBy = (el) => {
    for (let x = el; x && x.nodeType === 1; x = x.parentElement) {
      const cs = getComputedStyle(x);
      if (cs.display === "none" || Number(cs.opacity) === 0) return true;
    }
    return getComputedStyle(el).visibility !== "visible";
  };
  // Visible part of a box after clipping by overflow ancestors and the screen.
  const clip = (el, r) => {
    let b = { l: r.left, t: r.top, r: r.right, b: r.bottom };
    for (let x = el.parentElement; x && x !== document.documentElement; x = x.parentElement) {
      const cs = getComputedStyle(x);
      if (cs.overflowX !== "visible" || cs.overflowY !== "visible" || cs.clipPath !== "none" && cs.clipPath) {
        const c = x.getBoundingClientRect();
        b = { l: Math.max(b.l, c.left), t: Math.max(b.t, c.top), r: Math.min(b.r, c.right), b: Math.min(b.b, c.bottom) };
      }
    }
    b = { l: Math.max(b.l, 0), t: Math.max(b.t, 0), r: Math.min(b.r, W), b: Math.min(b.b, H) };
    return b.r - b.l > 0.5 && b.b - b.t > 0.5 ? b : null;
  };
  const name = (el) => el.id ? "#" + el.id : el.tagName.toLowerCase() +
    (typeof el.className === "string" && el.className ? "." + el.className.trim().split(/\s+/).join(".") : "") +
    (el.getAttribute("aria-label") ? `[${el.getAttribute("aria-label")}]` : "");

  // Painted leaves: text runs, icons, images, form controls.
  const leaves = [];
  const LEAF = "img, svg, video, canvas, button, input, textarea, select";
  for (const el of document.querySelectorAll(LEAF)) {
    if (el.parentElement && el.parentElement.closest("svg")) continue;
    if (el.tagName === "BUTTON" && el.querySelector(LEAF)) continue;
    if (hiddenBy(el)) continue;
    const b = clip(el, el.getBoundingClientRect());
    if (b) leaves.push({ el, b, what: name(el) });
  }
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  for (let n; (n = walker.nextNode());) {
    const el = n.parentElement;
    if (!n.textContent.trim() || !el || el.closest("script, style, button") || hiddenBy(el)) continue;
    const range = document.createRange();
    range.selectNodeContents(n);
    const b = clip(el, range.getBoundingClientRect());
    if (b) leaves.push({ el, b, what: `"${n.textContent.trim().slice(0, 24)}" in ${name(el)}` });
  }

  // Top of anything painted: leaves plus boxes with a background or top border.
  let top = Infinity, topWhat = "nothing";
  const consider = (t, what) => { if (t < top) { top = t; topWhat = what; } };
  for (const l of leaves) consider(l.b.t, l.what);
  for (const el of document.body.querySelectorAll("*")) {
    const cs = getComputedStyle(el);
    const bg = cs.backgroundColor !== "rgba(0, 0, 0, 0)" && cs.backgroundColor !== "transparent";
    const border = parseFloat(cs.borderTopWidth) > 0 && cs.borderTopStyle !== "none";
    if (!bg && !border) continue;
    if (hiddenBy(el)) continue;
    const b = clip(el, el.getBoundingClientRect());
    if (b) consider(b.t, name(el));
  }

  // Overlaps between unrelated leaves (2px slack for text line boxes).
  const overlaps = [];
  for (let i = 0; i < leaves.length; i++) for (let j = i + 1; j < leaves.length; j++) {
    const a = leaves[i], c = leaves[j];
    if (a.el === c.el || a.el.contains(c.el) || c.el.contains(a.el)) continue;
    const w = Math.min(a.b.r, c.b.r) - Math.max(a.b.l, c.b.l);
    const h = Math.min(a.b.b, c.b.b) - Math.max(a.b.t, c.b.t);
    if (w > 2 && h > 2) overlaps.push(`${a.what} overlaps ${c.what} (${Math.round(w)}x${Math.round(h)}px)`);
  }

  // Icon rows, plus every visible tab strip.
  const rows = [];
  for (const sel of rowSels) {
    const box = document.querySelector(sel);
    if (!box) { rows.push({ sel, missing: true }); continue; }
    const r = box.getBoundingClientRect();
    const icons = leaves.filter((l) => box.contains(l.el) && /^(svg|img)$/i.test(l.el.tagName))
      .map((l) => ({ x: (l.b.l + l.b.r) / 2, y: (l.b.t + l.b.b) / 2 })).sort((p, q) => p.x - q.x);
    rows.push({ sel, left: r.left, right: r.right, icons });
  }
  const tablists = [...document.querySelectorAll("[role=tablist]")].filter((t) => !hiddenBy(t) && clip(t, t.getBoundingClientRect()))
    .map((t) => ({ what: name(t), tabs: [...t.querySelectorAll("[role=tab]")].filter((x) => !hiddenBy(x))
      .map((x) => { const r = x.getBoundingClientRect(); return { top: r.top, height: r.height, width: r.width }; }) }));

  return { top, topWhat, overlaps, rows, tablists };
}

function checkGeometry(g, screen, label) {
  if (screen.empty) assert.equal(g.topWhat, "nothing", `${label}: an empty feed shows nothing of Instagram's hidden blocks, but ${g.topWhat} is painted at ${Math.round(g.top)}px`);
  else assert.ok(g.top <= TOP_SLACK, `${label}: gap at the top, first painted thing (${g.topWhat}) is ${Math.round(g.top)}px down`);
  assert.deepEqual(g.overlaps, [], `${label}: elements overlap: ${g.overlaps.slice(0, 3).join("; ")}`);
  for (const r of g.rows) {
    assert.ok(!r.missing, `${label}: ${r.sel} missing`);
    const { icons } = r;
    assert.ok(icons.length >= 2, `${label}: ${r.sel} has ${icons.length} visible icons`);
    for (const i of icons) assert.ok(Math.abs(i.y - icons[0].y) <= TOL, `${label}: ${r.sel} icons not level (${icons.map((i) => i.y.toFixed(1))})`);
    const gaps = icons.slice(1).map((i, k) => i.x - icons[k].x);
    for (const d of gaps) assert.ok(Math.abs(d - gaps[0]) <= TOL, `${label}: ${r.sel} uneven spacing (${gaps.map((d) => d.toFixed(1))})`);
    const lp = icons[0].x - r.left, rp = r.right - icons[icons.length - 1].x;
    assert.ok(Math.abs(lp - rp) <= TOL, `${label}: ${r.sel} not centred (left ${lp.toFixed(1)}px, right ${rp.toFixed(1)}px)`);
  }
  for (const t of g.tablists) {
    for (const x of t.tabs) {
      assert.ok(Math.abs(x.top - t.tabs[0].top) <= TOL && Math.abs(x.height - t.tabs[0].height) <= TOL, `${label}: ${t.what} tabs not level`);
      assert.ok(Math.abs(x.width - t.tabs[0].width) <= TOL, `${label}: ${t.what} tabs not equal widths`);
    }
  }
}

// A white block in dark mode: an 8x8 cell that is almost all near-white.
function whiteBlocks(png) {
  const { width, height, data } = png;
  const found = [];
  for (let cy = 0; cy + 8 <= height; cy += 8) for (let cx = 0; cx + 8 <= width; cx += 8) {
    let bright = 0;
    for (let y = cy; y < cy + 8; y++) for (let x = cx; x < cx + 8; x++) {
      const o = (y * width + x) * 4;
      if (data[o] >= 230 && data[o + 1] >= 230 && data[o + 2] >= 230) bright++;
    }
    if (bright >= 61) found.push(`${cx},${cy}`);
  }
  return found;
}

function compare(name, shot) {
  const file = path.join(BASELINES, name + ".png");
  fs.mkdirSync(path.join(OUT, "screens", ENGINE), { recursive: true });
  fs.writeFileSync(path.join(OUT, "screens", ENGINE, name + ".png"), shot);
  if (UPDATE || !fs.existsSync(file)) {
    fs.mkdirSync(BASELINES, { recursive: true });
    fs.writeFileSync(file, shot);
    fs.mkdirSync(path.join(OUT, "new-baselines", ENGINE), { recursive: true });
    fs.writeFileSync(path.join(OUT, "new-baselines", ENGINE, name + ".png"), shot);
    return { wrote: true };
  }
  const want = PNG.sync.read(fs.readFileSync(file));
  const got = PNG.sync.read(shot);
  const dir = path.join(OUT, "diff", ENGINE);
  if (want.width !== got.width || want.height !== got.height) {
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, name + "-actual.png"), shot);
    assert.fail(`${name}: size ${got.width}x${got.height}, baseline ${want.width}x${want.height}`);
  }
  const diff = new PNG({ width: got.width, height: got.height });
  const n = pixelmatch(want.data, got.data, diff.data, got.width, got.height, { threshold: 0.1 });
  const share = n / (got.width * got.height);
  if (share > MAX_DIFF) {
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, name + "-actual.png"), shot);
    fs.writeFileSync(path.join(dir, name + "-expected.png"), fs.readFileSync(file));
    fs.writeFileSync(path.join(dir, name + "-diff.png"), PNG.sync.write(diff));
    const msg = `${name}: ${n} pixels (${(share * 100).toFixed(2)}%) differ from baselines/${ENGINE}/${name}.png; ` +
      `see Tests/layout/out/diff/${ENGINE}/. If the change is intended, rerun with UPDATE_BASELINES=1.`;
    if (!PIXELS_WARN) assert.fail(msg);
    fs.appendFileSync(path.join(OUT, "pixel-diffs.txt"), msg + "\n");
    return { wrote: false, n, warn: msg };
  }
  return { wrote: false, n };
}

async function shoot(screen, dev, scheme) {
  const ctx = await browser.newContext({ viewport: { width: dev.width, height: dev.height }, colorScheme: scheme, deviceScaleFactor: 1 });
  const page = await ctx.newPage();
  await page.route("https://www.instagram.com/**", (r) => r.fulfill({ status: 200, contentType: "text/html", body: screen.html }));
  await page.addInitScript(`window.__instahush = ${JSON.stringify(screen.settings || {})}; window.__instahushNative = true;`);
  await page.addInitScript(SRC);
  const errors = [];
  page.on("pageerror", (e) => errors.push(String(e)));
  try {
    await page.goto("https://www.instagram.com" + screen.url, { waitUntil: "domcontentloaded" });
    const early = await page.screenshot({ animations: "disabled", caret: "hide" });
    if (screen.waitFor) await page.waitForSelector(screen.waitFor, { timeout: 5000, state: "attached" });
    // Let a few scans run, including ones after the page changes.
    await page.waitForTimeout(300);
    for (let k = 0; k < 2; k++) {
      await page.evaluate(() => document.body.appendChild(document.createElement("i")));
      await page.waitForTimeout(100);
    }
    const g = await page.evaluate(inspect, screen.rows || []);
    const firstTop = screen.first ? await page.$eval(screen.first, (e) => e.getBoundingClientRect().top).catch(() => null) : 0;
    const shot = await page.screenshot({ animations: "disabled", caret: "hide" });
    return { early, shot, g, firstTop, errors };
  } finally {
    await ctx.close();
  }
}

test(`${ENGINE} visual snapshots`, { concurrency: 8 }, async (t) => {
  const runs = [];
  for (const screen of SCREENS) for (const dev of DEVICES) for (const scheme of SCHEMES) {
    const name = `${screen.id}-${dev.id}-${scheme}`;
    runs.push(t.test(name, async (st) => {
      const { early, shot, g, firstTop, errors } = await shoot(screen, dev, scheme);
      assert.deepEqual(errors, [], `${name}: page errors`);
      assert.ok(firstTop !== null, `${name}: ${screen.first} not on the page`);
      assert.ok(Math.abs(firstTop) <= 0.5, `${name}: ${screen.first} should start at y=0, is at ${firstTop}`);
      checkGeometry(g, screen, name);
      if (!PNG) { st.diagnostic("pngjs/pixelmatch not installed: pixel checks skipped"); return; }
      if (scheme === "dark" && screen.darkReady) {
        for (const [when, png] of [["at first paint", early], ["settled", shot]]) {
          const w = whiteBlocks(PNG.sync.read(png));
          assert.deepEqual(w.slice(0, 5), [], `${name}: white showing in dark mode ${when} (${w.length} 8px blocks)`);
        }
      }
      const res = compare(name, shot);
      if (res.wrote) st.diagnostic(`wrote baseline baselines/${ENGINE}/${name}.png`);
      if (res.warn) st.diagnostic(res.warn);
    }));
  }
  await Promise.all(runs);
});
