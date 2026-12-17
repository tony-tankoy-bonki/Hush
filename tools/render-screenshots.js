// Renders the home screen (caught-up and with followed posts) in light and dark mode
// with hush.js applied, so every IPA ships with screenshots to check alignment.
//   OUT=screenshots node tools/render-screenshots.js   (WebKit; BROWSER=chromium CHROME_PATH=... locally)
const pw = require('playwright');
const fs = require('fs');
const path = require('path');
const R = path.join(__dirname, '..');
const OUT = process.env.OUT || path.join(R, 'screenshots');
const ENGINE = process.env.BROWSER || 'webkit';
fs.mkdirSync(OUT, { recursive: true });
const SRC = fs.readFileSync(R + '/InstaHush/Resources/hush.js', 'utf8');
const BASE = fs.readFileSync(R + '/Tests/js/fixtures/home-foryou.html', 'utf8');
const post = (user, color, caption, likes) => `
  <article style="height:auto;padding-bottom:12px">
    <div style="display:flex;align-items:center;gap:10px;padding:10px 12px">
      <div style="width:32px;height:32px;border-radius:50%;background:linear-gradient(45deg,#f9ce34,#ee2a7b,#6228d7)"></div>
      <a href="/${user}/" style="color:inherit;text-decoration:none;font-weight:600">${user}</a></div>
    <a href="/p/${user}1/"><div style="width:100%;aspect-ratio:1/1;background:${color}"></div></a>
    <div style="padding:8px 12px;font-weight:600">${likes} likes</div>
    <div style="padding:0 12px"><b>${user}</b> ${caption}</div>
  </article>`;
const FEED = BASE.replace('<div data-fixture="feed">', '<div data-fixture="feed">' +
  post('maya.k', 'linear-gradient(135deg,#ffb88c,#de6262)', 'sunset walk with the dog 🌅', 128) +
  post('jordan_r', 'linear-gradient(135deg,#43cea2,#185a9d)', 'finally finished the mural', 342));
(async () => {
  const b = await pw[ENGINE].launch(process.env.CHROME_PATH ? { executablePath: process.env.CHROME_PATH } : {});
  const out = [];
  for (const scheme of ['light', 'dark']) {
    for (const [name, html, waitEmpty] of [['caught-up', BASE, true], ['feed', FEED, false]]) {
      const ctx = await b.newContext({ viewport: { width: 393, height: 852 }, deviceScaleFactor: 2, colorScheme: scheme });
      const p = await ctx.newPage();
      await p.route('https://www.instagram.com/**', r => r.fulfill({ status: 200, contentType: 'text/html', body: html }));
      await p.addInitScript('window.__instahush={};'); await p.addInitScript(SRC);
      await p.goto('https://www.instagram.com/');
      if (waitEmpty) await p.waitForSelector('#__ih-empty'); else await p.waitForTimeout(2000);
      await p.waitForTimeout(200);
      if (!waitEmpty && await p.$('#__ih-empty')) throw new Error('empty state shown on a feed with posts');
      const f = path.join(OUT, `${name}-${scheme}.png`);
      await p.screenshot({ path: f }); out.push(f); await ctx.close();
    }
  }
  await b.close(); console.log(out.join('\n'));
})();
