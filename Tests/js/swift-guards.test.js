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

test("tony's phone (18 Dec): signed out, the top bar shows only the moon and Hush (no +, heart or settings) and there is no tab bar", () => {
  const bar = read("HushTopBar.swift");
  const actions = bar.match(/if showActions \{([\s\S]*?)\n\s*\}/);
  assert.ok(actions, "the right-hand buttons sit behind showActions");
  for (const label of ["New post", "Activity", "Hush settings"]) {
    assert.ok(actions[1].includes('"' + label + '"'), label + " is hidden while signed out");
    assert.equal(bar.split('"' + label + '"').length, 2, label + " appears only once");
  }
  const content = read("ContentView.swift");
  assert.match(content, /HushTopBar\(showActions: tabs\.showBar/, "the top bar's buttons follow the signed-in state");
  assert.match(content, /if tabs\.showBar && !keyboardUp && !tabs\.viewingStory \{[\s\S]{0,200}?HushTabBar/, "the tab bar shows only when signed in");
  assert.match(read("NativeTabs.swift"), /var showBar: Bool \{ state\.loggedIn \|\| forceBar \}/);
});

test("tony (19 Dec, mockup A): while a story is open the tab bar steps aside for its reply row", () => {
  assert.match(read("NativeTabs.swift"), /let story = first == "stories"/);
  assert.match(read("NativeTabs.swift"), /var viewingStory: Bool \{ storyTabs\.contains\(selected\) \}/);
});

test("tony's phone (18 Dec): the tab bar steps aside while the keyboard is up, so the comment box sits on the keyboard", () => {
  const content = read("ContentView.swift");
  assert.match(content, /keyboardWillShowNotification[\s\S]*?keyboardUp = true/);
  assert.match(content, /keyboardWillHideNotification[\s\S]*?keyboardUp = false/);
});

test("tony (18 Dec, again 19 Dec after trying the dot): the loading moon breathes (scale and opacity), never spins or shrinks to a dot", () => {
  const src = read("MoonLoader.swift");
  assert.doesNotMatch(src, /rotation/, "no rotation");
  assert.match(src, /static let cycle: CFTimeInterval = 2\.4/);
  assert.match(src, /static let minScale = 0\.9\d/);
});

test("tony's phone (18 Dec): signed out, the app starts over on Home's login form (the same one hush.js sends stuck pages to) and the Activity page goes", () => {
  const tabs = read("NativeTabs.swift");
  const js = fs.readFileSync(path.join(DIR, "Resources/hush.js"), "utf8");
  const swiftLogin = fs.readFileSync(path.join(DIR, "NativeTabs.swift"), "utf8").match(/static let login = URL\(string: "https:\/\/www\.instagram\.com([^"]+)"\)/);
  const jsLogin = js.match(/var SIGNIN_URL = "([^"]+)"/);
  assert.ok(swiftLogin && jsLogin, "both name the login form");
  assert.equal(swiftLogin[1], jsLogin[1]);
  assert.match(tabs, /if !self\.state\.loggedOut \{ self\.resetForSignOut\(\) \}/, "a sign-out resets the tabs");
  assert.match(tabs, /!home\.showsSignIn \{ home\.load\(Self\.login\) \}/, "never reloads over a sign-in screen");
  assert.doesNotMatch(tabs, /self\.notice = \.signedOut/, "no signed-out card (tony, 18 Dec)");
  assert.match(read("ContentView.swift"), /guard tabs\.showBar else \{\s*if activity\.isStarted \{ activity\.stop\(\) \}/, "the preloaded Activity page is dropped");
});

test("tony's phone (18 Dec 22:17): search said \"isn't answering\" for Messi; people now come from Instagram's own search page first", () => {
  const src = read("AccountSearch.swift");
  assert.match(src, /page\.search\(q\)/, "live search asks Instagram's own search page");
  assert.match(src, /case \.unavailable:[\s\S]*AccountSearchClient\.search\(q\)/, "the JSON search is only the backup");
  const view = read("AccountSearchView.swift");
  assert.match(view, /AccountSearchModel\.live\(\)/, "the screen uses the live model");
  assert.match(view, /WebSearchPageHost/, "the search page is in the window, so WebKit keeps running it");
});

test("tony's phone (18 Dec 23:56): the hidden search page can't take the keyboard from Hush's search field", () => {
  const js = fs.readFileSync(path.join(__dirname, "../../Hush/Resources/search-page.js"), "utf8").replace(/\/\/.*$/gm, "");
  assert.doesNotMatch(js, /\.focus\(/, "search-page.js never focuses Instagram's box");
  const page = read("WebSearchPage.swift");
  assert.match(page, /class KeyboardlessWebView: WKWebView/);
  assert.match(page, /KeyboardlessWebView\(frame:/, "the search page uses it");
  assert.match(page, /canBecomeFirstResponder: Bool \{ false \}/);
  const view = read("AccountSearchView.swift");
  assert.match(view, /if keyboardShown && !focused \{ focused = true \}/, "typing comes back to the field if anything takes it");
});

test("tony (18 Dec 23:57): 'Why I made Hush' row uses a lightbulb, not his photo", () => {
  const src = read("SettingsView.swift");
  assert.match(src, /Label\("Why I made Hush", systemImage: "lightbulb"\)/);
});

test("tony's recording (19 Dec): the tab bar highlight changes at once, no colour fade", () => {
  assert.doesNotMatch(code("NativeTabs.swift"), /\.animation\(|withAnimation/, "tab highlight is instant");
});

test("tony's recording (19 Dec): pages opened from search, Activity, lists and the Home tab open in place, not by a full reload", () => {
  const tabs = read("NativeTabs.swift");
  const open = (name) => {
    const m = tabs.match(new RegExp("func " + name + "\\([\\s\\S]*?\\n    \\}"));
    assert.ok(m, name + " exists");
    return m[0];
  };
  for (const f of ["openInHome", "openInSelected", "openInMessages"]) {
    assert.match(open(f), /\.open\(url\)/, f + " opens in place");
    assert.doesNotMatch(open(f), /\.load\(url\)/, f + " never reloads the whole site");
  }
  const web = read("InstagramWebView.swift");
  const root = web.match(/func goToRoot\([\s\S]*?\n    \}/);
  assert.ok(root, "goToRoot exists");
  assert.match(root[0], /open\(root\)/, "tapping Home on another page opens the feed in place");
  assert.doesNotMatch(root[0], /load\(URLRequest/, "…never a full reload");
});

test("tony (19 Dec 17:33): 'What are you here for?' is mockup B, once a day, only on an ordinary open", () => {
  const view = read("ContentView.swift");
  assert.match(view, /HereFor\.shouldShow\(\)/, "asks the once-a-day rule");
  assert.match(view, /HereFor\.markShown\(\)/, "records the day when shown");
  assert.match(view, /tabs\.selected == \.home/, "not when Hush opened onto Messages (alert, shortcut, remembered chat)");
  assert.match(view, /hereForPending = true/, "only after Hush comes back from the background");
  const sheet = read("HereForSheet.swift");
  assert.match(sheet, /"What are you here for\?"/);
  assert.match(sheet, /choice\("Messages"[\s\S]*choice\("Feed"/, "two buttons, Messages first");
  assert.match(sheet, /\.height\(260\)/, "a short sheet over the feed, not a full screen");
});
