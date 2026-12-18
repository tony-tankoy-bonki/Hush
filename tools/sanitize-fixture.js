#!/usr/bin/env node
// Turns a page saved from a logged-in browser into a fixture that is safe to
// commit: no scripts, no tracking or session data, no real names, no real
// messages, no real pictures. Layout (tags, classes, inline styles, roles,
// aria labels of controls) is kept, because that is what hush.js reads.
//
//   node tools/sanitize-fixture.js saved.html Tests/fixtures/pages/NAME.html [--keep-text]
//
// Needs jsdom (npm install --no-save jsdom@24, as in the js-tests job).
// --keep-text keeps all visible text; use it only for pages with no personal
// text (e.g. a settings screen), and read the output before committing.
//
// The output is checked for leftovers (an original name, an email address, a
// long token, a phone number, a cookie or csrf string); if any is found the
// file is still written so you can see it, and the tool exits with code 1.
// Always read the result yourself before committing it.
"use strict";
const fs = require("node:fs");
const { JSDOM } = require("jsdom");

const GIF = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7";
// First path segments that are Instagram pages, not accounts.
const RESERVED = new Set(["", "accounts", "direct", "explore", "reels", "reel", "p", "tv", "stories", "notifications",
  "create", "about", "legal", "privacy", "help", "web", "challenge", "emails", "session", "your_activity", "settings",
  "nametag", "developer", "api", "static", "graphql", "ajax", "data", "invites", "topics", "locations", "tags"]);
// Text Instagram itself shows, kept as is. Lower case, compared trimmed.
const UI_TEXT = new Set([
  "for you", "following", "follow", "follow back", "followers", "followed by", "message", "messages", "requests",
  "suggested for you", "more accounts", "suggested posts", "suggested reels", "suggestions for you", "see all",
  "home", "search", "explore", "reels", "reel", "create", "new post", "notifications", "profile", "posts", "tagged",
  "edit profile", "share profile", "your story", "your note", "turn on notifications", "turn on", "not now",
  "use the app", "open", "save your login info?", "save info", "cancel", "new", "today", "yesterday", "this week",
  "this month", "earlier", "liked by", "and", "others", "view all comments", "add a comment…", "add a comment...",
  "send", "post", "share", "save", "like", "comment", "more options", "back", "close", "dismiss", "recent", "clear all",
  "sponsored", "paid partnership", "audio call", "video call", "active now", "seen", "delivered", "you", "you:",
  "log in", "sign up", "forgot password?", "or", "meta", "instagram", "story", "stories", "note", "remove",
  // Common words of Instagram's labels ("NAME's profile picture", "Photo by NAME on ...", "View all 12 comments").
  "picture", "photo", "photos", "video", "by", "on", "of", "the", "a", "to", "your", "view", "all", "comments",
  "more", "ago", "sent", "reacted", "replied", "mentioned", "liked", "started", "following.", "account",
]);
const WORDS = ["lorem", "ipsum", "dolor", "sit", "amet", "calm", "tide", "moon", "leaf", "stone", "river", "cloud"];
const ATTR_DROP = /^(on|nonce$|integrity$|crossorigin$|srcset$|sizes$|poster$|data-(?!fixture$)|jsaction$|jscontroller$|jsmodel$|jsname$)/i;

function main(argv) {
  const [inFile, outFile, ...flags] = argv;
  if (!inFile || !outFile) {
    console.error("usage: node tools/sanitize-fixture.js saved.html out.html [--keep-text]");
    return 2;
  }
  const html = fs.readFileSync(inFile, "utf8");
  const { html: out, problems, names } = sanitize(html, { keepText: flags.includes("--keep-text") });
  fs.writeFileSync(outFile, out);
  console.log(`wrote ${outFile}: ${names.size} account name(s) replaced`);
  if (problems.length) {
    console.error("Possible personal data left in the output, fix by hand before committing:");
    for (const p of problems) console.error("  - " + p);
    return 1;
  }
  return 0;
}

function sanitize(html, { keepText = false } = {}) {
  const dom = new JSDOM(html);
  const doc = dom.window.document;
  const NodeFilter = dom.window.NodeFilter;

  // 1. Things that run, load, track or carry session data.
  doc.querySelectorAll("script, noscript, iframe, object, embed, link, base, source, track").forEach((e) => e.remove());
  doc.querySelectorAll("meta").forEach((m) => { if (!m.hasAttribute("charset") && m.getAttribute("name") !== "viewport") m.remove(); });
  const comments = doc.createTreeWalker(doc, NodeFilter.SHOW_COMMENT);
  const dead = [];
  for (let n; (n = comments.nextNode());) dead.push(n);
  dead.forEach((n) => n.remove());

  // 2. Account names, from links (/NAME/..., /stories/NAME/...), in order seen.
  const names = new Map();
  const fake = (real) => {
    if (!names.has(real)) names.set(real, `user${names.size + 1}`);
    return names.get(real);
  };
  for (const a of doc.querySelectorAll("a[href]")) {
    const p = pathOf(a.getAttribute("href"));
    if (p === null) continue;
    const seg = p.split("/").filter(Boolean);
    if (seg[0] && !RESERVED.has(seg[0].toLowerCase()) && /^[A-Za-z0-9._]{1,30}$/.test(seg[0])) fake(seg[0]);
    if (seg[0] === "stories" && seg[1] && /^[A-Za-z0-9._]{1,30}$/.test(seg[1])) fake(seg[1]);
  }
  const ids = new Map();
  const fakeId = (kind, real) => {
    const key = kind + ":" + real;
    if (!ids.has(key)) ids.set(key, kind === "num" ? String(1000000 + ids.size) : `X${String(ids.size + 1).padStart(4, "0")}`);
    return ids.get(key);
  };
  const names_re = () => names.size
    ? new RegExp("(^|[^A-Za-z0-9._])(" + [...names.keys()].sort((a, b) => b.length - a.length).map(esc).join("|") + ")(?=$|[^A-Za-z0-9_])", "g")
    : null;
  const NAMES = names_re();
  const swapNames = (s) => (NAMES ? s.replace(NAMES, (_, pre, n) => pre + names.get(n)) : s);

  // 3. Attributes.
  for (const el of doc.querySelectorAll("*")) {
    for (const at of [...el.attributes]) {
      const n = at.name;
      if (ATTR_DROP.test(n)) { el.removeAttribute(n); continue; }
      let v = at.value;
      if (n === "href") v = cleanHref(v, fake, fakeId);
      else if (n === "src") v = /^(img|video|image)$/i.test(el.tagName) ? GIF : "";
      else if (n === "style") v = v.replace(/url\([^)]*\)/g, "none");
      else if (n === "value" && /^(input|textarea)$/i.test(el.tagName)) v = "";
      else if (n === "datetime") v = "2026-01-01T09:00:00.000Z";
      else if (n === "id" && /\d{6,}/.test(v)) v = v.replace(/\d{6,}/g, (d) => fakeId("num", d));
      else if (/^(alt|aria-label|title|placeholder|aria-placeholder)$/.test(n)) v = keepText ? swapNames(v) : cleanText(swapNames(v), names);
      else if (n === "action" || n === "formaction") v = "#";
      if (v !== at.value) el.setAttribute(n, v);
    }
    if (/^(img|video)$/i.test(el.tagName) && !el.hasAttribute("src")) el.setAttribute("src", GIF);
  }
  doc.querySelectorAll("textarea").forEach((t) => { t.textContent = ""; });

  // 4. Text.
  const walker = doc.createTreeWalker(doc.body || doc, NodeFilter.SHOW_TEXT);
  const texts = [];
  for (let n; (n = walker.nextNode());) texts.push(n);
  for (const n of texts) {
    if (n.parentElement && /^(style)$/i.test(n.parentElement.tagName)) continue;
    const t = swapNames(n.nodeValue);
    n.nodeValue = keepText ? t : cleanText(t, names);
  }
  doc.querySelectorAll("style").forEach((s) => { s.textContent = s.textContent.replace(/url\([^)]*\)/g, "none"); });

  let out = "<!doctype html>\n<!--\n  Sanitised with tools/sanitize-fixture.js. Say which parts were checked on a\n" +
    "  real page (CONFIRMED) and which are guesses (GUESSED), as in the other fixtures.\n-->\n" +
    doc.documentElement.outerHTML + "\n";
  return { html: out, problems: leftovers(out, names), names };
}

function pathOf(href) {
  try { return new URL(href, "https://www.instagram.com/").pathname; } catch { return null; }
}

function cleanHref(v, fake, fakeId) {
  if (/^(#|javascript:|mailto:|tel:)/i.test(v)) return /^#/.test(v) ? v : "#";
  let u;
  try { u = new URL(v, "https://www.instagram.com/"); } catch { return "#"; }
  if (!/(^|\.)instagram\.com$/.test(u.hostname)) return "#";
  const seg = u.pathname.split("/").filter(Boolean).map((s, i, all) => {
    if (i === 0 && !RESERVED.has(s.toLowerCase())) return fake(s);
    if (i === 1 && all[0] === "stories") return fake(s);
    if (i === 1 && /^(p|reel|reels|tv)$/.test(all[0])) return fakeId("code", s);
    if (/^\d{6,}$/.test(s)) return fakeId("num", s);
    if (i === 2 && all[0] === "explore" && all[1] === "tags") return "tag";
    return s;
  });
  // Query strings carry tracking and session data; keep only ?variant=.
  const variant = u.searchParams.get("variant");
  return "/" + seg.join("/") + (seg.length ? "/" : "") + (variant ? `?variant=${encodeURIComponent(variant)}` : "");
}

// Keep Instagram's own words, numbers, punctuation and the fake names;
// replace anything else word by word.
function cleanText(t, names) {
  const s = t.trim();
  if (!s) return t;
  if (UI_TEXT.has(s.toLowerCase())) return t;
  const fakes = new Set([...names.values()]);
  let i = 0;
  // Short numbers (counts, "2d", "12 comments") stay; longer runs could be a
  // phone number, a code or an id.
  return t.replace(/[^\s.,:;!?·•()"'’…]+/g, (w) => {
    if (/\d{5,}/.test(w)) return w.replace(/\d/g, "0");
    if (fakes.has(w) || UI_TEXT.has(w.toLowerCase()) || w.length === 1 || /^\d{1,4}[a-z]?$/i.test(w)) return w;
    return WORDS[i++ % WORDS.length];
  });
}

function leftovers(out, names) {
  const problems = [];
  for (const real of names.keys()) {
    if (real.length >= 3 && new RegExp("(^|[^A-Za-z0-9._])" + esc(real) + "(?=$|[^A-Za-z0-9_])").test(out)) problems.push(`account name "${real}" still appears`);
  }
  if (/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/.test(out)) problems.push("an email address");
  const phones = out.replace(/data:image\/[^"']+/g, "").match(/\+?\d[\d ()-]{7,}\d/g) || [];
  if (phones.some((p) => p.replace(/\D/g, "").replace(/^0+$/, "").length >= 9)) problems.push("something like a phone number");
  if (/csrf|sessionid|ds_user_id|fbsr_|access_token|"token"/i.test(out)) problems.push("a session or csrf string");
  const noData = out.replace(/data:image\/[^"']+/g, "");
  if (/[A-Za-z0-9_\-+/=]{40,}/.test(noData)) problems.push("a long token-like string");
  return problems;
}

function esc(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"); }

if (require.main === module) process.exitCode = main(process.argv.slice(2));
module.exports = { sanitize };
