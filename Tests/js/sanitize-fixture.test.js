// tools/sanitize-fixture.js must strip everything personal from a saved page
// and keep the structure hush.js reads. The "saved page" here is made up.
const test = require("node:test");
const assert = require("node:assert");
const { sanitize } = require("../../tools/sanitize-fixture.js");

const SAVED = `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<meta property="og:title" content="maple.rowan_22 on Instagram"><link rel="stylesheet" href="https://static.cdninstagram.com/x.css">
<script>window._sharedData={"config":{"csrf_token":"abcDEF123"}}</script></head><body>
<!-- rendered for maple.rowan_22 -->
<div id="mount_0_0_Ab"><section><nav><header><a href="#" role="link"><svg aria-label="Create"></svg></a>
<a href="/notifications/" role="link"><svg aria-label="Notifications"></svg></a></header></nav>
<main role="main"><article data-visualcompletion="x" style="background:url(https://scontent.cdninstagram.com/p.jpg)">
<a href="/birch.quill/?utm_source=ig_web&igsh=ZXhhbXBsZXRva2VuZXhhbXBsZXRva2VuZXhhbXBsZQ" role="link"><img alt="birch.quill's profile picture" src="https://scontent.cdninstagram.com/a.jpg" srcset="https://x 2x"></a>
<span>birch.quill</span> <time datetime="2026-12-16T21:13:00.000Z">2d</time>
<span>dinner at Marco's with my sister, call me 07700 900123 or mail birch@example.com</span>
<a href="/p/DSx9AbCdEf/" role="link">View all 12 comments</a>
<button onclick="track()"><div>Follow</div></button></article>
<div role="grid"><div role="row"><a href="/reels/DRq1Zz/" role="link">Reel</a><a href="/stories/birch.quill/3511223344556677/">story</a></div></div>
<a href="/direct/t/340282366841700042/" role="link">Messages</a>
<input type="text" value="secret search" placeholder="Search"></main></section></div></body></html>`;

test("sanitize removes scripts, names, text, pictures and tokens, keeps structure", () => {
  const { html, problems, names } = sanitize(SAVED);
  assert.deepEqual(problems, []);
  assert.deepEqual([...names.keys()].sort(), ["birch.quill"]);
  for (const bad of ["<script", "csrf", "stylesheet", "og:title", "maple.rowan", "birch", "cdninstagram", "Marco",
    "07700", "example.com", "utm_source", "igsh", "DSx9AbCdEf", "DRq1Zz", "340282366841700042", "3511223344556677",
    "secret search", "onclick", "srcset", "data-visualcompletion", "2026-12-16"]) {
    assert.ok(!html.includes(bad), `left in: ${bad}`);
  }
  // Structure and Instagram's own words stay.
  for (const keep of ['role="main"', "<article", 'aria-label="Create"', 'href="/notifications/"', 'href="/user1/"',
    'role="grid"', 'href="/reels/X', 'href="/stories/user1/', 'href="/direct/t/', ">Follow<", "Messages", 'placeholder="Search"',
    'name="viewport"', 'href="/p/X']) {
    assert.ok(html.includes(keep), `lost: ${keep}`);
  }
});

test("sanitize reports leftovers it cannot place", () => {
  const { problems } = sanitize(`<html><body><p>${"Q".repeat(48)}</p><p>${"z@q.io"}</p><p>call 07700 900123</p></body></html>`, { keepText: true });
  assert.ok(problems.some((p) => /phone/.test(p)), problems.join());
  assert.ok(problems.some((p) => /token/.test(p)), problems.join());
  assert.ok(problems.some((p) => /email/.test(p)), problems.join());
});
