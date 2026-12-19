// Hand-built pages shared by the layout tests and the visual snapshots
// (visual.test.js), so a screenshot always shows the same page a test checks.
// Names are made up; nothing here comes from or goes to instagram.com.
const fs = require("node:fs");
const path = require("node:path");

const BASE = fs.readFileSync(path.join(__dirname, "foryou.html"), "utf8");

// tony's real logged-in header (PC check, 17 Dec 2026, sanitised): title left,
// + (<a href="#">, opens the photo picker) and heart right, in a fixed <header>
// inside nav > div wrappers that hold its 45px in the page.
const REAL = BASE
  .replace(/<div class="hdr" id="hdr">[\s\S]*?<\/a><\/div>/,
    '</div></main><span id="x"></span>')
  .replace('<div id="root"><section><main role="main"><div>',
    '<div id="root"><section><nav id="nav" style="position:relative;height:45px"><div style="position:relative;height:45px">' +
    '<header id="real" style="position:fixed;top:0;left:0;right:0;height:44px;display:flex;z-index:1"><div style="display:flex;flex:1;align-items:center;justify-content:space-between;height:44px">' +
    '<h1><div><div><div role="button" id="title">For you</div><div role="button" style="width:28px;height:28px"><svg></svg></div></div></div></h1>' +
    '<div style="display:flex;height:48px"><a href="#" role="link" id="plus"><svg aria-label="Create" style="width:24px;height:24px"></svg></a>' +
    '<div><span><div style="position:relative"><a href="/notifications/" role="link" id="heart"><svg aria-label="Notifications" style="width:24px;height:24px"></svg></a></div></span></div></div>' +
    '</div></header></div></nav><main role="main"><div>')
  .replace('</div></main><span id="x"></span>', '');

// Real logged-in shape (checked on tony's account): section > nav(45) > div(45)
// > fixed header with the + and heart, then main, then the bottom tab bar.
const post = (id, user) => `<article id="${id}" style="height:620px"><div class="hd" style="height:54px;display:flex;align-items:center">` +
  `<a href="/${user}/"><img alt="" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7" style="width:32px;height:32px;border-radius:50%;background:#555"></a><a href="/${user}/"><span>${user}</span></a></div>` +
  `<img alt="" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7" style="width:100%;height:400px;background:#333"><div><span>Liked by pal</span></div></article>`;
const feedPage = (feed) => `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{margin:0;font:14px -apple-system,system-ui,sans-serif;background:#000;color:#fff} svg{width:24px;height:24px}</style></head><body>
<div id="root"><section>
<nav style="position:relative;height:45px"><div style="position:relative;height:45px">
<header style="position:fixed;top:0;left:0;right:0;height:44px;display:flex;z-index:1"><div style="display:flex;flex:1;align-items:center;justify-content:space-between;height:44px">
<h1><div><div role="button">Following</div></div></h1>
<div style="display:flex;height:48px"><a href="#" role="link" id="plus"><svg aria-label="Create"></svg></a><a href="/notifications/" role="link" id="heart"><svg aria-label="Notifications"></svg></a></div>
</div></header></div></nav>
<main role="main">${feed}</main>
<div id="barbox" style="position:fixed;bottom:0;left:0;right:0;height:50px;display:flex">
<a href="/"><svg aria-label="Home"></svg></a><a href="/direct/inbox/"><svg aria-label="Direct"></svg></a><a href="/tester/"><img alt="" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7" style="width:26px;height:26px"></a></div>
</section></div></body></html>`;

const GAPS = {
  "an empty placeholder block": `<div><div id="ph" style="height:130px"></div><div>${post("p1", "tonybxy")}${post("p2", "pal")}</div></div>`,
  "an empty placeholder with empty boxes inside": `<div><div id="ph" style="height:130px"><div style="height:100px"><div></div></div></div><div>${post("p1", "tonybxy")}</div></div>`,
  "padding on the feed column": `<div style="padding-top:130px"><div>${post("p1", "tonybxy")}${post("p2", "pal")}</div></div>`,
  "margin on the post list": `<div><div style="margin-top:130px">${post("p1", "tonybxy")}${post("p2", "pal")}</div></div>`,
};

module.exports = { BASE, REAL, post, feedPage, GAPS };
