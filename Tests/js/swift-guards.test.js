// Source guards for Swift behaviour that tony reported from his phone and that
// XCTest can't see (SwiftUI layout) or that only runs on a Mac. They read the
// Swift files, so they run on Linux with the other JS tests.
// SWIFT_DIR points them at another copy (e.g. an older commit's InstaHush/) to
// check that each one fails before its fix.
const test = require("node:test");
const assert = require("node:assert");
const fs = require("node:fs");
const path = require("node:path");

const DIR = process.env.SWIFT_DIR || path.join(__dirname, "../../Hush");
const files = fs.readdirSync(DIR).filter((f) => f.endsWith(".swift"));
// Code only: line comments dropped, so a comment that mentions isHidden is fine.
const code = (f) => fs.readFileSync(path.join(DIR, f), "utf8").replace(/\/\/.*$/gm, "");
const read = (name) => {
  const f = files.find((x) => x === name);
  assert.ok(f, name + " exists");
  return code(f);
};

test("tony's phone (17 Dec, b4cb6b4): no white flash on tab switch, web view is see-through on the system background", () => {
  const src = read("InstagramWebView.swift");
  assert.match(src, /\.isOpaque\s*=\s*false/, "web view is not opaque (WebKit's default is white)");
  assert.match(src, /webView\.backgroundColor\s*=\s*\.systemBackground/, "web view background is the system background");
  assert.match(src, /scrollView\.backgroundColor\s*=\s*\.systemBackground/, "scroll view background is the system background");
});

test("tony's phone (17 Dec, b4cb6b4): tabs in the background are never isHidden (WebKit shows a blank frame when they come back)", () => {
  for (const f of files) assert.doesNotMatch(code(f), /\.isHidden\s*=/, f + " sets isHidden");
});

test("tony's phone (17 Dec, b4cb6b4): the tab stack has the system background and switches tabs by opacity", () => {
  const src = read("ContentView.swift");
  const stack = src.match(/ZStack\s*\{[\s\S]*?ForEach\(tabs\.opened\)[\s\S]*?\n\s*\}\s*\n([\s\S]*?)\.onAppear/);
  assert.ok(stack, "ContentView keeps every opened tab in one ZStack");
  assert.match(stack[0], /\.opacity\(tabs\.selected == tab \? 1 : 0\)/, "inactive tabs are see-through, not removed or hidden");
  assert.match(stack[1], /\.background\(Color\(uiColor:\s*\.systemBackground\)\)/, "behind every tab: the system background, never white");
});

test("tony (16 Dec, ff69b35): iOS's alerts pop-up never shows over Instagram's page, only from Hush's own screen or the Settings switch", () => {
  const callers = files.filter((f) => f !== "MessageAlerts.swift" && /requestPermission\(/.test(code(f))).sort();
  assert.deepEqual(callers, ["AlertsPromptView.swift", "SettingsView.swift"]);
  const content = read("ContentView.swift");
  assert.match(content, /AlertsPromptView\(\)/, "Hush's own prompt screen is shown");
  assert.match(content, /isLoggedIn\(\)/, "and only after login");
  assert.match(read("AlertsPromptView.swift"), /\.background\(Color\(\.systemBackground\)\)/, "on a clean, solid screen");
});

test("tony (17 Dec, 51c0dd2): Hush is the biggest thing at the top (bold wordmark of at least 28pt)", () => {
  const src = read("HushTopBar.swift");
  const m = src.match(/Text\("Hush"\)\s*\.font\(\.system\(size:\s*(\d+),\s*weight:\s*\.(\w+)/);
  assert.ok(m, "the Hush wordmark has a fixed system font");
  assert.ok(Number(m[1]) >= 28, "wordmark size " + m[1]);
  assert.equal(m[2], "bold");
});

test("tony's recording + request (17 Dec, 5186ca0, fceaf32): no page or tab fades (the snapshot cross-fade blinked the old page)", () => {
  for (const f of files) assert.doesNotMatch(code(f), /snapshotView\(/, f + " takes a snapshot to fade");
  assert.doesNotMatch(read("ContentView.swift"), /\.transition\(|\.animation\(|withAnimation/, "tab switches are instant");
});
