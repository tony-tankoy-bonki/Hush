// Hush hide rules. Injected at document start into instagram.com.
// Settings come from window.__instahush (set by the app before this file runs).
// Hush is one fixed calm experience with no switches: the app always passes
// the values in DEFAULTS. The settings object stays as internal config, so a
// future daily limit (limitFeed) or remote rules can still use it.
// Live updates: the app calls window.__instahushApply(newSettings).
// Remote rules (data only, never code): window.__instahushRules, see docs/RULES.md.
//
// Selectors lean on link targets (href), roles, aria-labels, landmarks and
// visible text, never Instagram's class names, which are generated and change
// often. GUESS: text matches are Instagram's current English web labels.
(function (root) {
  "use strict";

  var DEFAULTS = {
    hideReels: true,
    allowSingleReels: true, // a reel a friend sends you in DMs still plays, on its own
    hideExplore: true,
    hideSuggested: true,
    limitFeed: false, // internal: room for a future daily limit
    feedLimit: 20,
    hideStories: false, // the Stories bar stays
    followingFeed: true, // home opens on the Following feed
    hideAds: false // off: hiding Instagram's ads is the likeliest App Store / Meta objection
  };

  var SUGGESTED_TEXT = [
    "suggested for you",
    "suggested posts",
    "suggested reels",
    "suggestions for you",
    "more accounts"
  ];

  function merge(settings) {
    var out = {};
    for (var k in DEFAULTS) out[k] = DEFAULTS[k];
    if (settings) for (var j in settings) if (settings[j] !== undefined) out[j] = settings[j];
    return out;
  }

  // ---- Remote rules: data only ----
  // The app may set window.__instahushRules from a validated JSON file (bundled
  // rules.json, or the copy published with the app's web pages). It is never
  // code: only CSS selectors, short heading texts and path prefixes, each
  // checked here again. Remote rules only ADD to the built-in ones, and the
  // DM-safety rules always win. See docs/RULES.md.
  var RULE_LIMITS = { selectors: 50, selectorLength: 200, headings: 30, headingLength: 60, paths: 20, pathLength: 100, matches: 30 };
  // Never blockable: home, DMs, login, account checks, a single reel or post
  // someone sends you, and a story.
  var PROTECTED_PATHS = ["/", "/direct/", "/accounts/", "/challenge/", "/reel/", "/p/", "/stories/"];
  // A selector that names the page itself, DMs or a text box is refused outright.
  var PROTECTED_SELECTOR = /(^|[\s>+~,(])(html|body|head|main|textarea|input)(?![\w-])|:root|:scope|:host|role\s*=\s*["']?\s*(main|row|grid|textbox)|direct|contenteditable|__ih-/i;
  // What a remote rule may never hide, or hide anything around (the CSS form is
  // in REMOTE_GUARD, the scan's in remoteSafe).
  var REMOTE_KEEP = "main, [role='main'], article, a[href*='/direct/'], [role='row'], [role='grid'], textarea, input, [contenteditable]";
  var REMOTE_GUARD = ":not(body, main, [role='main'], #__ih-empty, :has(" + REMOTE_KEEP + "))" +
    ":not([role='row'] *, [role='grid'] *, #__ih-empty *)";
  var NO_RULES = { hideSelectors: [], hideHeadings: [], blockPaths: [], rejected: 0 };
  var remote = NO_RULES;
  // Selectors that matched far too much on a page: dropped for this session.
  var brokenSel = {};

  function balanced(s) {
    var q2 = 0, q1 = 0, round = 0, square = 0;
    for (var i = 0; i < s.length; i++) {
      var c = s.charAt(i);
      if (c === '"' && !(q1 % 2)) q2++;
      else if (c === "'" && !(q2 % 2)) q1++;
      else if (q1 % 2 || q2 % 2) continue;
      else if (c === "(") round++;
      else if (c === ")") { if (--round < 0) return false; }
      else if (c === "[") square++;
      else if (c === "]") { if (--square < 0) return false; }
    }
    return !(q1 % 2) && !(q2 % 2) && round === 0 && square === 0;
  }

  function validSelector(sel, doc) {
    if (typeof sel !== "string") return null;
    sel = sel.trim();
    if (!sel || sel.length > RULE_LIMITS.selectorLength) return null;
    // No way out of the selector into CSS: no blocks, rules, at-rules,
    // markup, escapes, comments or line breaks.
    if (/[{}<;@\\\u0000-\u001f\u007f]/.test(sel) || sel.indexOf("/*") !== -1 || sel.indexOf("*/") !== -1) return null;
    if (!balanced(sel)) return null;
    // Must name something specific (an attribute, id or class): a bare "div"
    // or "*" would take the whole page.
    if (!/[\[#.]/.test(sel)) return null;
    if (PROTECTED_SELECTOR.test(sel)) return null;
    var d = doc || (typeof document !== "undefined" ? document : null);
    if (!d || !d.createDocumentFragment) return null;
    try { d.createDocumentFragment().querySelector(sel); } catch (e) { return null; }
    return sel;
  }

  function validHeading(h) {
    if (typeof h !== "string") return null;
    var t = h.replace(/\s+/g, " ").trim().toLowerCase();
    // Two words or more, so a rule can never match a lone "Like" or "Follow".
    if (t.length < 3 || t.length > RULE_LIMITS.headingLength || t.indexOf(" ") === -1) return null;
    if (/[<>{}]/.test(t)) return null;
    return t;
  }

  function validPath(p) {
    if (typeof p !== "string" || p.length < 2 || p.length > RULE_LIMITS.pathLength) return null;
    if (!/^\/[A-Za-z0-9\/_-]+$/.test(p) || p.indexOf("//") !== -1) return null;
    p = p.toLowerCase();
    for (var i = 0; i < PROTECTED_PATHS.length; i++) {
      var keep = PROTECTED_PATHS[i];
      // Not a prefix of a protected page ("/d" would block "/direct/"), nor inside one.
      if (keep.indexOf(p) === 0 || (keep !== "/" && p.indexOf(keep) === 0)) return null;
    }
    return p;
  }

  function validateRules(raw, doc) {
    var out = { hideSelectors: [], hideHeadings: [], blockPaths: [], rejected: 0 };
    if (!raw || typeof raw !== "object" || raw.version !== 1) return out;
    function each(list, max, check, dest) {
      if (list === undefined) return;
      if (!Array.isArray(list)) { out.rejected++; return; }
      for (var i = 0; i < list.length; i++) {
        var v = i < max ? check(list[i], doc) : null;
        if (v === null) out.rejected++;
        else if (dest.indexOf(v) === -1) dest.push(v);
      }
    }
    each(raw.hideSelectors, RULE_LIMITS.selectors, validSelector, out.hideSelectors);
    each(raw.hideHeadings, RULE_LIMITS.headings, validHeading, out.hideHeadings);
    each(raw.blockPaths, RULE_LIMITS.paths, validPath, out.blockPaths);
    return out;
  }

  // Texts whose block is hidden: the built-in ones plus remote headings.
  var labelText = SUGGESTED_TEXT.slice();
  function setRules(raw, doc) {
    remote = raw ? validateRules(raw, doc) : NO_RULES;
    brokenSel = {};
    labelText = SUGGESTED_TEXT.slice();
    for (var i = 0; i < remote.hideHeadings.length; i++) {
      if (labelText.indexOf(remote.hideHeadings[i]) === -1) labelText.push(remote.hideHeadings[i]);
    }
    return remote;
  }

  // Path rules. Kept identical to URLBlocker.swift (plus remote blockPaths).
  function shouldBlockPath(path, s) {
    s = merge(s);
    path = (path || "/").toLowerCase();
    for (var r = 0; r < remote.blockPaths.length; r++) if (path.indexOf(remote.blockPaths[r]) === 0) return true;
    if (s.hideReels) {
      if (/^\/reels(\/|$)/.test(path)) return true; // /reels/, /reels/ID (the endless Reels feed)
      if (/^\/reel(\/|$)/.test(path) && !s.allowSingleReels) return true; // /reel/ID
      if (/^\/[^\/]+\/reels\/?$/.test(path)) return true; // /username/reels/ profile tab
    }
    if (s.hideExplore) {
      if (/^\/explore(\/|$)/.test(path) && !/^\/explore\/search(\/|$)/.test(path)) return true;
    }
    return false;
  }

  // Links that open a page we hide (nav items, profile Reels tab).
  function linkRules(s) {
    var rules = [];
    if (s.hideReels) {
      rules.push(
        'a[href="/reels/"]',
        'a[href^="/reels/"]',
        'a[href$="/reels/"]' // profile Reels tab
      );
      if (!s.allowSingleReels) rules.push('a[href^="/reel/"]');
    }
    if (s.hideExplore) {
      rules.push('a[href="/explore/"]', 'a[href^="/explore/people"]');
    }
    // Remote blockPaths: their links go too, outside chats (paths are only
    // [a-z0-9/_-], checked in validPath, so they're safe inside quotes).
    for (var i = 0; i < remote.blockPaths.length; i++) {
      rules.push('html:not(.__ih-chat) a[href^="' + remote.blockPaths[i] + '"]');
    }
    return rules;
  }

  // Remote hideSelectors as CSS, so they're hidden from the first paint. Each
  // is its own rule (one a browser can't read drops only itself), and the
  // guard keeps the page, posts, DMs and text boxes out of reach.
  function remoteCSS() {
    var css = "";
    for (var i = 0; i < remote.hideSelectors.length; i++) {
      var sel = remote.hideSelectors[i];
      if (brokenSel[sel]) continue;
      css += "html:not(.__ih-chat) :is(" + sel + ")" + REMOTE_GUARD + " { display: none !important; }\n";
    }
    return css;
  }

  // The scan's side of the same guard (and a fallback where :has isn't known).
  function remoteSafe(doc, el) {
    if (el === doc.body || el === doc.documentElement || el === doc.head) return false;
    if (el.matches("main, [role='main'], #__ih-empty") || el.closest("[role='row'], [role='grid'], #__ih-empty")) return false;
    return !el.querySelector(REMOTE_KEEP);
  }
  var cssDirty = false;
  function applyRemoteSelectors(doc) {
    if (inChat(doc)) return;
    var list = remote.hideSelectors;
    for (var i = 0; i < list.length; i++) {
      var sel = list[i];
      if (brokenSel[sel]) continue;
      var found;
      try { found = doc.querySelectorAll(sel); } catch (e) { found = null; }
      // Too broad for a "hide this block" rule: drop it for the session.
      if (!found || found.length > RULE_LIMITS.matches) { brokenSel[sel] = true; cssDirty = true; continue; }
      for (var j = 0; j < found.length; j++) if (remoteSafe(doc, found[j])) hide(found[j]);
    }
  }

  // Hush bar: settings, heart and + are 44pt buttons from 6pt off the right
  // edge, so its + is centred 116pt from the right. Instagram's + (48pt link,
  // measured on tony's account) is centred 68pt from the right. Both are laid
  // out from the right, so one shift fits every iPhone width.
  var PLUS_SHIFT = 48;
  // Story open and close fades (watchStoryFade), in ms.
  var STORY_FADE_IN = 260, STORY_FADE_BACK = 200, STORY_WAIT_MAX = 450;
  // Page open and back fades (watchPageFade), in ms. tony picked "Soft fade"
  // (19 Dec) for opening a profile from search and going back to Home.
  var PAGE_FADE_IN = 220, PAGE_WAIT_MAX = 500, RETURN_CARD_MS = 1500;
  function buildCSS(s) {
    var rules = linkRules(s);
    if (s.hideStories) {
      // Only the stories tray. A story someone sends you in DMs (or replies to),
      // and the story page it opens, stay visible.
      rules.push(
        'html:not(.__ih-viewing-story):not(.__ih-chat) a[href^="/stories/"]:not([role="row"] a):not([role="grid"] a)',
        'html:not(.__ih-viewing-story):not(.__ih-chat) [role="menu"] :is(ul, [role="list"]):has(a[href^="/stories/"])'
      );
    }
    var css = rules.length ? rules.join(",\n") + " { display: none !important; }\n" : "";
    css += remoteCSS();
    css += ".__ih-hidden { display: none !important; }\n";
    css += ".__ih-feedtitle { visibility: hidden !important; }\n";
    // A bar (bottom nav, profile tabs) that lost items: share the width out evenly
    // so the remaining icons stay centred and equally spaced, with no empty slot.
    css +=
      ".__ih-navrow { display: flex !important; justify-content: space-around !important; }\n" +
      ".__ih-navrow > :not(.__ih-hidden) { flex: 1 1 0 !important; min-width: 0 !important; max-width: none !important;" +
      " width: auto !important; display: flex !important; justify-content: center !important; align-items: center !important;" +
      " margin-left: 0 !important; margin-right: 0 !important; }\n";
    css +=
      ".__ih-empty { position: fixed; left: 0; right: 0; top: 0; bottom: 0; z-index: 0; background: Canvas;" +
      " display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 10px; padding: 0 40px;" +
      " text-align: center; font: 15px -apple-system, system-ui, sans-serif; color: inherit; }\n" +
      ".__ih-empty svg { width: 72px !important; height: 72px !important; flex: none !important; margin-bottom: 6px; }\n" +
      ".__ih-empty b { font-size: 20px; font-weight: 600; }\n" +
      ".__ih-empty span { opacity: 0.6; line-height: 1.4; max-width: 280px; }\n" +
      ".__ih-empty a { text-decoration: none; }\n" +
      ".__ih-btn { margin-top: 14px; background: #5856D6; color: #fff !important; font-weight: 600;" +
      " padding: 11px 28px; border-radius: 10px; }\n" +
      // Indigo at >= 4.5:1 on the page background, light and dark.
      ".__ih-link { color: #5856D6 !important; font-weight: 600; padding: 8px; }\n" +
      "@media (prefers-color-scheme: dark) { .__ih-link { color: #A5A3F3 !important; } }\n";
    css +=
      ".__ih-endcard { padding: 40px 24px; text-align: center; font: 15px -apple-system, sans-serif;" +
      " color: #737373; }\n.__ih-endcard b { display: block; font-size: 18px; color: inherit; margin-bottom: 6px; }\n" +
      "@media (prefers-color-scheme: dark) { .__ih-endcard { color: #A8A8A8; } }\n";
    // The app draws its own tab bar once you're logged in; hide Instagram's.
    // Hide the whole fixed bar (its background and top line too), not just the
    // row of icons, or an empty strip is left above the app's bar.
    if (s.nativeTabs) css += "html.__ih-in .__ih-tabbar, html.__ih-in .__ih-tabbox { display: none !important; }\n";
    // A story's reply box (markStoryReply): Hush's filled pill, not an outline.
    // Messages inbox (tony, 19 Dec, mockup A): Instagram's "yourname ⌄"
    // button opens its switch-accounts page, which reads as signed out and
    // throws you to Home behind the Instagram logo. It becomes a plain
    // "Messages" title you can't tap, and the "Messages" label above the chat
    // list goes so it isn't said twice ("Requests" keeps its place).
    css += ".__ih-accttitle { pointer-events: none !important; font-size: 0 !important; }\n" +
      ".__ih-accttitle > * { display: none !important; }\n" +
      ".__ih-accttitle::before { content: \"Messages\"; font-size: 16px; font-weight: 700; line-height: 20px; }\n" +
      ".__ih-inboxlabel { visibility: hidden !important; }\n";
    if (s.nativeTabs) css += "html.__ih-viewing-story .__ih-replypill { border: none !important; outline: none !important;" +
      " background: rgba(118, 118, 128, 0.24) !important; border-radius: 22px !important; }\n" +
      "html.__ih-viewing-story .__ih-replypill::placeholder, html.__ih-viewing-story .__ih-replypill ::placeholder" +
      " { color: #8E8E93 !important; opacity: 1 !important; }\n";
    // Opening a story (tony, 19 Dec, picked "Soft fade in"): the page stays
    // out of sight while Instagram's black loading frame and spinner are up,
    // then the story fades in while easing up to full size. Closing it fades
    // the feed back in. See watchStoryFade. Opacity only with Reduce Motion.
    if (s.nativeTabs) css += "html.__ih-story-wait body { opacity: 0 !important; }\n" +
      "html.__ih-story-pop body { transform-origin: 50% 50vh; animation: __ihStoryIn " + STORY_FADE_IN + "ms cubic-bezier(0.2, 0.8, 0.2, 1) both; }\n" +
      "html.__ih-story-back body { animation: __ihFadeIn " + STORY_FADE_BACK + "ms ease-out both; }\n" +
      "@keyframes __ihStoryIn { from { opacity: 0; transform: scale(0.96); } to { opacity: 1; transform: none; } }\n" +
      "@keyframes __ihFadeIn { from { opacity: 0; } to { opacity: 1; } }\n" +
      "@media (prefers-reduced-motion: reduce) { html.__ih-story-pop body { animation-name: __ihFadeIn; } }\n";
    // Moving between pages (a profile opened from search, Back to Home): the
    // page stays out of sight until the new one is drawn (no blank screen, no
    // half-drawn profile, no caught-up card popping in), then fades in while
    // easing up to full size. Scaling only from the top of the page: a scaled
    // body would carry Instagram's fixed header with it. See watchPageFade.
    if (s.nativeTabs) css += "html.__ih-page-wait body { opacity: 0 !important; }\n" +
      "html.__ih-page-in body { animation: __ihFadeIn " + PAGE_FADE_IN + "ms ease-out both; }\n" +
      "html.__ih-page-in.__ih-page-grow body { transform-origin: 50% 0; animation-name: __ihPageIn;" +
      " animation-timing-function: cubic-bezier(0.2, 0.8, 0.2, 1); }\n" +
      "@keyframes __ihPageIn { from { opacity: 0; transform: scale(0.985); } to { opacity: 1; transform: none; } }\n" +
      "@media (prefers-reduced-motion: reduce) { html.__ih-page-in.__ih-page-grow body { animation-name: __ihFadeIn; } }\n";
    // Option D: Instagram's + and heart live in the Hush bar, so its own header row goes.
    // Taken out of the page and made invisible, but not display:none: Instagram
    // only opens its + menu for a control that has a real box on screen. It
    // sits at the top, right under the Hush bar's own +.
    // It sits just above the screen, nudged left so Instagram's + lines up with
    // the Hush bar's +: its menu then opens right under the Hush bar's +.
    if (s.nativeTabs) css += "html.__ih-in .__ih-igheader { position: fixed !important; top: 0 !important; left: 0 !important;" +
      " right: 0 !important; margin: 0 !important; opacity: 0 !important; pointer-events: none !important; z-index: -1 !important;" +
      " transform: translate(-" + PLUS_SHIFT + "px, -100%) !important; }\n" +
      // Things Instagram pins under its own header (the Suggested | More
      // accounts tabs) move up to the top, or they leave a gap.
      "html.__ih-in .__ih-top0 { top: 0 !important; }\n" +
      "html.__ih-in .__ih-top0[style*='--ih-shift'] { top: 0 !important; margin-top: var(--ih-shift) !important; }\n" +
      "html.__ih-in .__ih-tabspace { padding-top: var(--ih-tabspace) !important; }\n" +
      // The first post moved up to close a gap Instagram keeps above it.
      "html.__ih-in .__ih-pull { margin-top: var(--ih-pull) !important; }\n" +
      // Pinned to the bottom above Instagram's (hidden) bar: down to the bottom.
      "html.__ih-in .__ih-bottom0 { bottom: 0 !important; }\n" +
      // Instagram keeps room (margin) under the page for its bottom bar, which the app hides.
      // (.__ih-tabprev: the box just before it, marked by markActiveTab; a
      // universal :has() here made every change to the page costlier to style.)
      "html.__ih-in .__ih-tabbox + *, html.__ih-in .__ih-tabprev { margin-bottom: 0 !important; }\n";
    // Instagram's red "new follower / like" pill that floats under its heart
    // (tony's phone, 19 Dec): hidden; the Hush bar's heart shows an indigo dot
    // instead (see markActivityNews). visibility, so it is still found next scan.
    if (s.nativeTabs) css += "html.__ih-in .__ih-actpill { visibility: hidden !important; pointer-events: none !important; }\n";
    // Instagram's own splash (see reportReady): never shown.
    // (visibility, not display: real content that mounts inside it is still measured.)
    css += ".__ih-splash { visibility: hidden !important; }\n";
    // Instagram's grey placeholder rows on account lists (see markSkeletons).
    css += ".__ih-skel { visibility: hidden !important; }\n";
    // A picture that comes in after the page is shown fades in rather than
    // popping in (see markLateImages). Not with Reduce Motion on.
    css += "img.__ih-imgwait { opacity: 0 !important; }\n";
    css += "img.__ih-imgin { transition: opacity .2s ease-out !important; }\n";
    css += "@media (prefers-reduced-motion: reduce) { img.__ih-imgin { transition: none !important; } }\n";
    // The Activity sheet: Instagram's "< Notifications" row stays as the heading; its back chevron goes.
    css += "html.__ih-sheet .__ih-sheetback, html.__ih-sheet svg[aria-label=\"Back\"], html.__ih-sheet svg[aria-label=\"Go back\"] { visibility: hidden !important; pointer-events: none !important; }\n";
    // The app's own Post / Story menu: Instagram's little + menu still opens
    // (and works) but is never seen. Not display:none, so it still lays out.
    css += "html.__ih-creating [role='menu'], html.__ih-creating [role='listbox'], html.__ih-creating [role='dialog'], .__ih-ghost" +
      " { opacity: 0 !important; pointer-events: none !important; }\n";
    // While the app's Post / Story menu works (and a moment after): any photo
    // input sits just under the + (top right), so iOS anchors its file chooser
    // there instead of the far left. Not display:none (iOS needs a real box).
    css += "html.__ih-picker input[type='file'] { position: fixed !important; top: 96px !important; right: 12px !important;" +
      " left: auto !important; bottom: auto !important; width: 44px !important; height: 44px !important; opacity: 0.01 !important;" +
      " display: block !important; z-index: 1 !important; visibility: visible !important; }\n";
    // Bottom tabs: the current one is indigo, colour fades on change.
    css +=
      ".__ih-tabbar a svg { transition: color 0.2s ease-out; }\n" +
      ".__ih-tabbar a.__ih-active svg { color: #5856D6 !important; }\n" +
      "@media (prefers-color-scheme: dark) { .__ih-tabbar a.__ih-active svg { color: #A5A3F3 !important; } }\n";
    return css;
  }

  function textOf(el) {
    return (el.textContent || "").toLowerCase();
  }

  // A post carries a "Suggested for you" (or remote heading) label of its own:
  // a short text that is exactly the label, not a caption that mentions it.
  function hasSuggestedLabel(el) {
    var labels = scanText ? scanText.suggested : [];
    for (var i = 0; i < labels.length; i++) if (el.contains(labels[i])) return true;
    return false;
  }

  // Each short text inside el (trimmed, lower case), until fn returns true.
  function someText(el, fn) {
    var doc = el.ownerDocument;
    var walker = doc.createTreeWalker(el, 4 /* SHOW_TEXT */);
    var n;
    while ((n = walker.nextNode())) {
      var v = n.nodeValue;
      if (!v || v.length > 64) continue;
      if (fn(v.trim().toLowerCase(), n)) return true;
    }
    return false;
  }

  // Ads carry a small "Sponsored" (or "Ad") label under the account name.
  // GUESS: matches Instagram's current English web labels.
  var AD_LABELS = ["sponsored", "ad", "paid partnership"];
  function isSponsored(article) {
    var v = articleVerdict(article);
    if (v.ad === undefined) v.ad = someText(article, function (t) { return AD_LABELS.indexOf(t) !== -1; });
    return v.ad;
  }
  // Each article's text is walked once, not on every scan: its verdicts (ad,
  // Follow button) are kept until its text changes (a label added, "Follow"
  // turned "Following", a button swapped in), told by the length of its text
  // and how many elements it has (both counted natively, cheaply).
  var verdicts = typeof WeakMap === "function" ? new WeakMap() : null;
  function articleVerdict(article) {
    var len = (article.textContent || "").length + ":" + article.getElementsByTagName("*").length;
    var v = verdicts && verdicts.get(article);
    if (!v || v.len !== len) {
      v = { len: len, ad: undefined, follow: undefined };
      if (verdicts) verdicts.set(article, v);
    }
    return v;
  }

  // A Follow button by the account name: any control (button, role=button or
  // role=link, or something focusable) whose whole text is "Follow".
  function hasFollowButton(article) {
    var v = articleVerdict(article);
    if (v.follow === undefined) v.follow = someText(article, function (t, n) {
      if (t !== "follow") return false;
      var c = n.parentElement && n.parentElement.closest(FOLLOW_SEL + ", [role='link']");
      return !!(c && article.contains(c) && (c.textContent || "").trim().toLowerCase() === "follow");
    });
    return v.follow;
  }

  // The feed header says "For you"; with suggestions hidden it really is your
  // following feed, so say so. Only the text node changes, so Instagram's page
  // code keeps working.
  function relabelFeedHeader(doc, s) {
    if (!isFeedPage(doc)) return;
    var titles = scanText ? scanText.titles : [];
    for (var i = 0; i < titles.length; i++) {
      var n = titles[i];
      var t = (n.nodeValue || "").trim().toLowerCase();
      var el = n.parentElement;
      if (!el || el.closest("article, #__ih-empty, [role='tablist']")) continue;
      // In the app the title is hidden with the whole header row; changing its
      // text there would only upset Instagram's page (React hydration error).
      if (t === "for you" && s.hideSuggested && !s.nativeTabs) n.nodeValue = n.nodeValue.replace(/for you/i, "Following");
      // The title block: climb while it doesn't take in the + / heart buttons.
      var block = el;
      while (block.parentElement && block.parentElement !== doc.body &&
             !block.parentElement.querySelector(HEADER_CONTROLS) &&
             !block.parentElement.matches("main, [role='main'], section, header") &&
             (block.parentElement.textContent || "").trim().length <= 20) block = block.parentElement;
      if (!block.classList.contains("__ih-feedtitle")) block.classList.add("__ih-feedtitle");
      return;
    }
  }

  // When everything left in the feed is hidden, show a calm "all caught up"
  // screen instead of a blank page.
  var MOON_SVG = '<svg width="64" height="64" viewBox="0 0 64 64" aria-hidden="true">' +
    '<defs><linearGradient id="__ih-g" x1="0" y1="0" x2="1" y2="1">' +
    '<stop offset="0" stop-color="#6C6AE6"/><stop offset="1" stop-color="#504ACC"/></linearGradient>' +
    '<mask id="__ih-m"><rect width="64" height="64" fill="#fff"/><circle cx="40" cy="22" r="17" fill="#000"/></mask></defs>' +
    '<circle cx="31" cy="34" r="21" fill="url(#__ih-g)" mask="url(#__ih-m)"/></svg>';

  function hasVisibleMedia(doc) {
    // Anywhere on the page: Instagram's + flow (photo preview, canvas) opens
    // outside <main>.
    var m = doc.querySelectorAll("img, video, canvas");
    for (var i = 0; i < m.length; i++) {
      if (m[i].closest(".__ih-hidden, #__ih-empty")) continue;
      var r = m[i].getBoundingClientRect();
      if (r.width > 150 && r.height > 150) return true;
    }
    return false;
  }

  // Something big of Instagram's open over the page: a sheet or dialog, or a
  // pinned layer with a photo or picker (the + flow). A small menu (the +
  // "Post / Story" menu) doesn't count: it is drawn above the caught-up page
  // anyway, and stepping aside for it left a blank screen behind the menu.
  function dialogOpen(doc) {
    var view = doc.defaultView;
    var vw = (view && view.innerWidth) || 0, vh = (view && view.innerHeight) || 0;
    var d = doc.querySelectorAll("[role='dialog'], [aria-modal='true'], dialog[open]");
    for (var i = 0; i < d.length; i++) {
      if (d[i].closest(".__ih-hidden, #__ih-empty")) continue;
      // A full-screen dismissal surface can wrap a compact Post/Story menu.
      // Keep the card under it, but yield to real editors and media pickers.
      var menu = d[i].querySelector("[role='menu']");
      if (menu && vw && vh && !d[i].querySelector("img, video, canvas, input:not([type='file']), textarea, [contenteditable='true']")) {
        var mr = menu.getBoundingClientRect();
        if (mr.width > 0 && mr.height > 0 && mr.width * mr.height < vw * vh * 0.2) continue;
      }
      var r = d[i].getBoundingClientRect();
      if (r.width > 0 && r.height > 0 && (!vw || !vh || r.width * r.height >= vw * vh * 0.2)) return true;
    }
    if (!vw || !vh || !view.getComputedStyle || !doc.body) return false;
    var layers = doc.querySelectorAll("body > *, body > * > *");
    for (var j = 0; j < layers.length; j++) {
      var el = layers[j];
      if (el.id === "__ih-empty" || /^(SCRIPT|STYLE|LINK|META)$/.test(el.tagName)) continue;
      if (el.classList.contains("__ih-hidden") || el.classList.contains("__ih-tabbox") || el.classList.contains("__ih-igheader")) continue;
      var pos = view.getComputedStyle(el).position;
      if (pos !== "fixed" && pos !== "absolute") continue;
      var b = el.getBoundingClientRect();
      if (b.width * b.height > vw * vh * 0.3 && el.querySelector("img, video, canvas, input:not([type='file'])")) return true;
    }
    return false;
  }

  var EMPTY_DELAY_MS = 1500;
  // tony's phone (18 Dec): "You're all caught up", then his own post arrived.
  // The feed comes in after the page has loaded, so the card also waits for:
  // the page to finish loading, no loading spinner, EMPTY_DELAY_MS with
  // nothing new added to the page, and at least EMPTY_FLOOR_MS since it began.
  var EMPTY_FLOOR_MS = 3000;
  var EMPTY_AGAIN_MS = 500;
  var LOADING = "[role='progressbar'], [aria-busy='true'], svg[aria-label^='Loading' i], [data-visualcompletion='loading-state']";
  function feedStillLoading(doc) {
    if (doc.readyState !== "complete") return true;
    var l;
    try { l = doc.querySelectorAll(LOADING); } catch (e) { l = []; }
    for (var i = 0; i < l.length; i++) {
      if (l[i].closest(".__ih-hidden, #__ih-empty")) continue;
      if (l[i].getClientRects && l[i].getClientRects().length) return true;
    }
    return false;
  }
  function updateEmptyState(doc, s, articles) {
    var card = doc.getElementById("__ih-empty");
    var anyVisible = false;
    for (var i = 0; i < articles.length; i++) if (!articles[i].classList.contains("__ih-hidden")) { anyVisible = true; break; }
    // Never over a signed-out page (tony's phone, 18 Dec: the card covered
    // Meta's password page after logging out, so you couldn't sign in).
    var loggedOut = !!doc.querySelector('a[href*="/accounts/login"], input[name="password"]') ||
      signingIn(doc) || pageState(doc).loggedOut;
    // Posts aren't always <article>: never cover a page that still shows a
    // big photo or video.
    // Never over an open Instagram sheet (e.g. "Save your login info?"), or
    // its buttons can't be tapped.
    // With suggestions switched on, a list of accounts to follow is content too.
    var followShown = false;
    if (!s.hideSuggested) {
      var fb = scanText ? scanText.follow : [];
      for (var f = 0; f < fb.length; f++) if (!fb[f].closest(".__ih-hidden")) { followShown = true; break; }
    }
    var show = isFeedPage(doc) && !anyVisible && !followShown && !loggedOut && !dialogOpen(doc) && !hasVisibleMedia(doc);
    if (!show) {
      doc.__ihEmptySince = 0;
      if (card) card.parentNode.removeChild(card);
      return;
    }
    if (card) {
      var parent = emptyCardParent(doc);
      if (card.parentNode !== parent) parent.appendChild(card);
      placeEmptyCard(doc, card);
      return;
    }
    // Wait until the feed has stayed empty for a moment, so it never flashes
    // while posts are still loading.
    var now = Date.now();
    // Anything added to the page (posts on their way) starts the wait again.
    var size = doc.body ? doc.body.getElementsByTagName("*").length : 0;
    if (!doc.__ihEmptySince || doc.__ihEmptySize !== size || feedStillLoading(doc)) {
      doc.__ihEmptySince = now;
      doc.__ihEmptySize = size;
    }
    // tony's recording (19 Dec): back on Home, Instagram refreshed the feed
    // and the screen sat blank for ~2s before the card came back. Once this
    // page has been caught up, a short settle is enough.
    var wait = (doc.__ihCaughtUpOnce ? EMPTY_AGAIN_MS : EMPTY_DELAY_MS) - (now - doc.__ihEmptySince);
    var perf = doc.defaultView && doc.defaultView.performance;
    if (perf && typeof perf.now === "function") wait = Math.max(wait, EMPTY_FLOOR_MS - perf.now());
    // tony's recording (19 Dec, back from a profile opened from search): the
    // screen sat blank, then the card popped in. Coming back to a feed that
    // was already caught up, the card is there at once (behind the page
    // fade); it goes again by itself if new posts turn up.
    if (doc.__ihCaughtUpOnce && doc.__ihReturnAt && now - doc.__ihReturnAt < RETURN_CARD_MS) wait = 0;
    if (wait > 0) {
      var view = doc.defaultView;
      if (view && !doc.__ihEmptyTimer) {
        doc.__ihEmptyTimer = view.setTimeout(function () {
          doc.__ihEmptyTimer = 0;
          updateEmptyState(doc, curSettings || s, doc.querySelectorAll("article"));
        }, wait + 20);
      }
      return;
    }
    card = doc.createElement("div");
    card.id = "__ih-empty";
    card.className = "__ih-empty";
    card.addEventListener("click", function (e) {
      var a = e.target.closest && e.target.closest("a.__ih-btn");
      var view = doc.defaultView;
      var h = view && view.webkit && view.webkit.messageHandlers && view.webkit.messageHandlers.hush;
      if (!a || !curSettings || !curSettings.nativeTabs || !h) return;
      // In the app, Messages is its own tab.
      e.preventDefault();
      try { h.postMessage({ openTab: "messages" }); } catch (err) {}
    });
    card.innerHTML = MOON_SVG +
      "<b>You're all caught up</b>" +
      "<span>You've seen the latest posts from people you follow.</span>" +
      '<a class="__ih-btn" href="/direct/inbox/">Messages</a>' +
      '<a class="__ih-link" href="' + (s.followingFeed ? "/?variant=following" : "/") + '">Refresh</a>';
    // Inside Instagram's own page (main), on layer 0: it covers the empty feed, but
    // Instagram's menus and pop-ups (the + "Post / Story" menu, "Save your login
    // info?") are drawn after main in the same layer, so they stay on top and tappable.
    emptyCardParent(doc).appendChild(card);
    placeEmptyCard(doc, card);
    doc.__ihCaughtUpOnce = true;
    // Tell the app: a soft tap, and the calm moment it waits for (see CalmMoments.swift).
    var hv = doc.defaultView;
    var hh = hv && hv.webkit && hv.webkit.messageHandlers && hv.webkit.messageHandlers.hush;
    if (hh) try { hh.postMessage({ caughtUp: true }); } catch (err) {}
  }

  // The caught-up screen is a solid page under Instagram's header (Following,
  // +, heart), so nothing Instagram still shows can ever show through it.
  function pageBackground(doc) {
    var view = doc.defaultView;
    var els = [doc.body, doc.documentElement];
    for (var i = 0; i < els.length; i++) {
      if (!els[i] || !view || !view.getComputedStyle) continue;
      var c = view.getComputedStyle(els[i]).backgroundColor;
      if (c && c !== "transparent" && !/rgba\(.*,\s*0\)$/.test(c)) return c;
    }
    return "Canvas";
  }
  function feedHeaderBottom(doc) {
    var view = doc.defaultView;
    var limit = ((view && view.innerHeight) || 800) * 0.4;
    var titles = scanText ? scanText.titles : [];
    for (var i = 0; i < titles.length; i++) {
      var n = titles[i];
      var el = n.parentElement;
      if (!el || el.closest("article, .__ih-hidden, .__ih-igheader, #__ih-empty")) continue;
      // Climb to the whole header row (the label's line with + and heart):
      // the tallest short block around the label.
      var b = el.getBoundingClientRect().bottom;
      for (var p = el.parentElement; p && p !== doc.body; p = p.parentElement) {
        if (p.matches("main, [role='main'], section") || p.querySelector("article, [role='tablist'], main")) break;
        var r = p.getBoundingClientRect();
        if (r.height > 120) break;
        if (r.bottom > b) b = r.bottom;
      }
      if (b > 0 && b < limit) return Math.round(b);
    }
    return 0;
  }
  function emptyCardParent(doc) {
    if (doc.__ihCardInBody && doc.body) return doc.body;
    return doc.querySelector("main, [role='main']") || doc.body || doc.documentElement;
  }
  function placeEmptyCard(doc, card) {
    var top = feedHeaderBottom(doc) + "px";
    if (card.style.top !== top) card.style.top = top;
    // If Instagram's main has a transform (or similar), a fixed card is laid out
    // inside it and can collapse: then sit in the page body instead.
    var view = doc.defaultView;
    if (card.parentNode !== doc.body && doc.body && view && view.innerHeight &&
        card.getBoundingClientRect().height < view.innerHeight * 0.5) {
      doc.__ihCardInBody = true;
      doc.body.appendChild(card);
    }
    var bg = pageBackground(doc);
    if (card.style.backgroundColor !== bg) card.style.background = bg;
  }

  // Hiding is diffed: each scan marks what it hides, and only elements whose
  // state changed are touched, so the page isn't un-hidden and re-hidden (and
  // re-laid out) on every change Instagram makes.
  var scanId = 0;
  var curSettings = null;
  // Steps after the mid-scan un-hide (tab strip, nav slots, banner, feed gap)
  // are "late": they're only un-hidden at the end of the scan, so they aren't
  // shown and re-hidden on every scan.
  var lateHides = false;
  function hide(el) {
    if (!el || !el.classList) return;
    el.__ihMark = scanId;
    el.__ihLate = lateHides;
    if (!el.classList.contains("__ih-hidden")) el.classList.add("__ih-hidden");
  }
  function unhideStale(doc, keepLate) {
    var prev = doc.querySelectorAll(".__ih-hidden");
    for (var p = 0; p < prev.length; p++) {
      var e = prev[p];
      if (e.__ihMark === scanId || (keepLate && e.__ihLate)) continue;
      e.classList.remove("__ih-hidden");
    }
  }

  // One pass over the page's visible text per scan finds the Follow buttons,
  // "Suggested for you" labels and the feed title together.
  var scanText = null;
  // Instagram's own nags: the web "Turn on notifications" pop-up (the app has
  // its own alerts) and the "Use the app" banner.
  var PROMPT_TEXT = ["turn on notifications", "use the app", "add instagram to your home screen?"];
  // Instagram web prompts the app replaces: title -> its dismiss button.
  var PROMPT_DISMISS = { "turn on notifications": "not now", "add instagram to your home screen?": "cancel" };
  // The "get the app" banner comes in several wordings (tony's Activity sheet,
  // 18 Dec: "Open in app"). GUESS: Instagram's current English web labels.
  var APP_PROMPT = /^(?:(?:use|open|get|try|download|switch to|continue in|open in|see this in|view in) (?:the )?(?:instagram )?app|(?:open|get) instagram|(?:open|continue|view) in (?:the )?instagram(?: app)?)[.!]?$/;
  function isPromptText(t) { return PROMPT_TEXT.indexOf(t) !== -1 || APP_PROMPT.test(t); }
  // Links that only lead to the App Store or the Instagram app.
  // (App Store hosts matched by parts: no dotted names in our strings.)
  var APP_LINK = "a[href*='//apps'][href*='apple'], a[href*='itunes'][href*='apple'], a[href^='itms'], a[href^='instagram:'], a[href*='/download']";
  function handlePrompts(doc, s) {
    var view = doc.defaultView;
    var vh = (view && view.innerHeight) || 0;
    var els = scanText ? scanText.prompts : [];
    for (var i = 0; i < els.length; i++) {
      var el = els[i], t = (el.textContent || "").trim().toLowerCase();
      if (el.closest("[role='row'], [role='grid'], [role='listitem']")) continue;
      if (PROMPT_DISMISS[t]) {
        if (el.closest("button, [role='button'], a")) continue; // a title, not a button
        // Only Instagram's own prompt: a dialog titled this, with Turn On and
        // Not Now buttons. Tap Not Now (never hide it: its backdrop would stay).
        if (!s.nativeTabs) continue;
        // Not while the page is still parsing: its buttons may not work yet,
        // and a prompt is only ever tapped once.
        if (doc.readyState === "loading") continue;
        var dlg = el.closest("[role='dialog'], [aria-modal='true'], dialog");
        if (!dlg || dlg.__ihDismissed) continue;
        var btns = dlg.querySelectorAll("button, [role='button']");
        var notNow = null, turnOn = t !== "turn on notifications";
        for (var b = 0; b < btns.length; b++) {
          var bt = (btns[b].textContent || "").trim().toLowerCase();
          if (bt === PROMPT_DISMISS[t] || bt === "not now") notNow = notNow || btns[b];
          if (bt === "turn on") turnOn = true;
        }
        if (!notNow || !turnOn) continue;
        dlg.__ihDismissed = true;
        notNow.click();
      } else {
        // "Use the app" / "Open in app": a short bar at the bottom of the screen.
        if (inChat(doc)) continue;
        if (el.closest("article, li, [role='dialog'], [aria-modal='true'], dialog")) continue;
        var banner = appBannerOf(doc, el, vh, s);
        if (banner) { banner.__ihBanner = true; hide(banner); }
      }
    }
  }

  // The banner around an app prompt's text: a pinned bar (fixed or sticky) in
  // the lower part of the screen, or, in the app, a small block in the page
  // that offers only the app (e.g. at the end of the short Activity sheet).
  // Never the page: Instagram wraps it all in <section>, so no closest("section").
  var BANNER_STOP = "main, article, [role='main'], .__ih-tabbar, textarea, input, [contenteditable='true']";
  function appBannerOf(doc, el, vh, s) {
    var view = doc.defaultView;
    var cur = el;
    for (var k = 0; k < 8 && cur && cur !== doc.body; k++) {
      if (cur.matches("main, article, [role='main']") || cur.querySelector(BANNER_STOP)) break;
      var pos = view && view.getComputedStyle ? view.getComputedStyle(cur).position : "";
      if (pos === "fixed" || pos === "sticky") {
        // Once hidden it measures 0, so keep hiding what we hid.
        if (cur.classList.contains("__ih-hidden") && cur.__ihBanner) return cur;
        var r = cur.getBoundingClientRect();
        // At the bottom, just above the space Instagram keeps for its own
        // (hidden) bottom bar, or anywhere in the lower half (a sheet's
        // screen is shorter). A logo and two lines can be ~130pt tall.
        if (r.height > 0 && r.height <= 160 && (!vh || r.bottom >= vh - 80 || r.top >= vh * 0.5)) return cur;
        return null;
      }
      cur = cur.parentElement;
    }
    // In the page itself: only in the app (logged in, or the Activity sheet),
    // never on the signed-out welcome page ("Open Instagram" sits in its middle).
    var root = doc.documentElement;
    if (!s.sheet && !root.classList.contains("__ih-sheet") && !root.classList.contains("__ih-in")) return null;
    var STOP = STRUCTURE + ", section, ul, li, [role='list'], [role='listitem'], [role='row'], [role='grid'], [role='dialog'], " +
      "a[href^='/']:not([href='/']), .__ih-tabbar, .__ih-tabbox, .__ih-igheader, .__ih-sheetback, #__ih-empty";
    var block = el;
    while (block.parentElement && block.parentElement !== doc.body) {
      var p = block.parentElement;
      if (p.matches(STOP) || p.querySelector(STOP)) break;
      if ((p.textContent || "").trim().length > 100) break;
      var ph = p.getBoundingClientRect().height;
      if (ph > 160 && !(p.classList.contains("__ih-hidden") && p.__ihBanner)) break;
      block = p;
    }
    if (block.classList.contains("__ih-hidden") && block.__ihBanner) return block;
    if (block === el && !el.closest("a, button, [role='button'], [role='link']")) return null;
    // It offers only the app: a link to the App Store or the app, or the
    // prompt is a button of its own.
    if (!block.querySelector(APP_LINK) && !block.matches(APP_LINK) && !el.closest("a, button, [role='button'], [role='link']")) return null;
    var br = block.getBoundingClientRect();
    if (!(br.height > 0) || br.height > 160) return null;
    var y = br.top + ((view && view.scrollY) || 0);
    if (y < 80) return null; // never a header row with an "Open app" button
    return block;
  }

  // Instagram lifts things pinned to the bottom (the comment box, a chat's
  // composer) above its own bottom bar. The app hides that bar, so they'd
  // float with an empty strip under them: bring them down to the bottom.
  function dropBarOffsets(doc, s) {
    var root = doc.documentElement;
    var on = s.nativeTabs && root.classList.contains("__ih-in");
    var old = doc.querySelectorAll(".__ih-bottom0");
    var keep = [];
    var view = doc.defaultView;
    if (on && view && view.getComputedStyle) {
      var fields = doc.querySelectorAll("textarea, input[type='text'], input:not([type]), [contenteditable='true'], [role='textbox']");
      for (var i = 0; i < fields.length && i < 20; i++) {
        var cur = fields[i];
        for (var k = 0; k < 8 && cur && cur !== doc.body; k++) {
          if (cur.matches("main, [role='main'], [role='dialog']")) break;
          var cs = view.getComputedStyle(cur);
          if (cs.position === "fixed" || cs.position === "sticky") {
            var b = cur.classList.contains("__ih-bottom0") ? cur.__ihBottom : parseFloat(cs.bottom);
            if (b >= 40 && b <= 70) { cur.__ihBottom = b; keep.push(cur); }
            break;
          }
          cur = cur.parentElement;
        }
      }
    }
    for (var o = 0; o < old.length; o++) if (keep.indexOf(old[o]) === -1) old[o].classList.remove("__ih-bottom0");
    for (var n = 0; n < keep.length; n++) if (!keep[n].classList.contains("__ih-bottom0")) keep[n].classList.add("__ih-bottom0");
  }

  function indexText(doc) {
    var out = { follow: [], suggested: [], titles: [], prompts: [], notif: [] };
    if (!doc.body) return out;
    // A chat can hold thousands of messages and changes on every keystroke;
    // there only pop-ups need reading.
    if (/^\/direct\/t\//.test((doc.location && doc.location.pathname) || "")) {
      var ds = doc.querySelectorAll("[role='dialog'], [aria-modal='true'], dialog");
      for (var d = 0; d < ds.length; d++) walkText(ds[d], out);
      return out;
    }
    walkText(doc.body, out);
    return out;
  }
  function walkText(root, out) {
    var doc = root.ownerDocument;
    var walker = doc.createTreeWalker(root, 4 /* SHOW_TEXT */, {
      acceptNode: function (n) {
        var p = n.parentNode;
        return p && /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE)$/.test(p.nodeName) ? 2 : 1;
      }
    });
    var n;
    while ((n = walker.nextNode())) {
      var v = n.nodeValue;
      if (!v || v.length > 64) continue; // labels are short (remote headings <= 60)
      var t = v.trim().toLowerCase();
      if (!t) continue;
      var el = n.parentElement;
      if (!el || el.id === "__ih-empty" || el.closest("#__ih-empty")) continue;
      if (FOLLOW_TEXT.test(t)) {
        var b = el.closest(FOLLOW_SEL);
        if (b && out.follow.indexOf(b) === -1) out.follow.push(b);
      } else if (labelText.indexOf(t) !== -1) {
        out.suggested.push(el);
      }
      if (t === "for you" || t === "following") out.titles.push(n);
      if (isPromptText(t)) out.prompts.push(el);
      if (t === "notifications") out.notif.push(el);
    }
  }

  // Climb from a "Suggested for you" label to the biggest ancestor that holds no
  // page structure (posts, main, nav, header, tabs). Instagram wraps the whole page
  // in a <section>, so closest("section") would hide everything.
  var STRUCTURE = "article, main, nav, header, [role='main'], [role='tablist'], [role='navigation']";
  // Logged in, Instagram's + is <a href="#"> with svg[aria-label="Create"].
  var HEADER_CONTROLS = 'a[href^="/create"], a[href*="/notifications"], a[href*="/direct/"], ' +
    '[aria-label="Create"], [aria-label="New post"], [aria-label="Notifications"]';
  function isHuge(el) {
    var view = el.ownerDocument && el.ownerDocument.defaultView;
    if (!view || !el.getBoundingClientRect) return false;
    var h = el.getBoundingClientRect().height;
    return h > 0 && h > (view.innerHeight || 800) * 0.8;
  }

  var CHAT_ITEM = "[role='row'], [role='grid'], [role='listitem'], [role='dialog']";
  function inChat(doc) { return /^\/direct\//.test((doc.location && doc.location.pathname) || ""); }
  function suggestedBlockOf(el, stopAt) {
    var cur = el;
    while (cur.parentElement && cur.parentElement !== stopAt) {
      var p = cur.parentElement;
      if (p.matches(STRUCTURE) || p.querySelector(STRUCTURE)) break;
      if (p.matches("[role='row'], [role='grid']")) break;
      // Never take the page header (+, heart, messages) with it.
      if (p.querySelector(HEADER_CONTROLS)) break;
      // Never hide something most of a screen tall: a suggestions strip is short,
      // so a block that big is the feed itself (Instagram doesn't always use <article>).
      if (isHuge(p)) break;
      cur = p;
    }
    return cur;
  }

  // The one account row around a Follow button: climb while the parent still
  // holds just this one Follow button and only a little text, so we never
  // reach the list, the header or the page.
  var FOLLOW_SEL = "button, [role='button'], [tabindex]";
  var FOLLOW_TEXT = /^follow( back)?$/;
  function countFollow(el) {
    var n = 0, list = scanText ? scanText.follow : [];
    for (var i = 0; i < list.length; i++) if (el.contains(list[i])) n++;
    return n;
  }
  function distinctLinks(el) {
    var seen = {}, n = 0, as = el.querySelectorAll("a[href]");
    for (var i = 0; i < as.length; i++) { var h = as[i].getAttribute("href"); if (!seen[h]) { seen[h] = 1; n++; } }
    return n;
  }
  function followRowOf(btn, stopAt) {
    var cur = btn;
    while (cur.parentElement && cur.parentElement !== stopAt) {
      var p = cur.parentElement;
      if (p.matches(STRUCTURE) || p.querySelector(STRUCTURE)) break;
      // A row links its account and maybe one "Followed by" friend, no more.
      if (countFollow(p) > 1 || (p.textContent || "").length > 200 || distinctLinks(p) > 2 || p.querySelector(HEADER_CONTROLS)) break;
      cur = p;
    }
    return cur === btn ? null : cur;
  }

  // The app's Activity sheet (the heart): window.__instahushSheet = "activity".
  // Never a feed there, so no caught-up screen or end card.
  function sheetMode(doc) {
    return !!(doc.documentElement && doc.documentElement.classList.contains("__ih-sheet"));
  }
  // Pages that list accounts (Activity, a profile's Followers / Following),
  // where suggestions come after a "Suggested for you" heading in the same list.
  var FOLLOW_LISTS = /^\/(notifications|[^\/]+\/(followers|following))(\/|$)/;
  // Account lists the app shows in its own sheet (ListPage in ListSheet.swift):
  // /NAME/followers/, /NAME/following/ (and mutualOnly), /p/CODE/liked_by/.
  var LIST_RESERVED = /^(p|reel|reels|explore|direct|accounts|stories|notifications|challenge|tv)$/i;
  function isListPath(path) {
    var parts = String(path || "").split("/").filter(Boolean);
    if ((parts.length === 2 || parts.length === 3) && !LIST_RESERVED.test(parts[0]) &&
        /^(followers|following)$/i.test(parts[1])) {
      return parts.length === 2 || /^mutualonly$/i.test(parts[2]);
    }
    if (parts.length === 4 && !LIST_RESERVED.test(parts[0])) parts = parts.slice(1);
    return parts.length === 3 && /^p$/i.test(parts[0]) && /^liked_by$/i.test(parts[2]);
  }
  function isFeedPage(doc) {
    if (sheetMode(doc)) return false;
    var p = (doc.location && doc.location.pathname) || "/";
    return p === "/" || p === "";
  }

  function scan(doc, s) {
    // Recompute from scratch so turning a setting off un-hides what it hid.
    // Synchronous, so the page never paints in between.
    scanId++;
    scanning = true;
    try { scanSteps(doc, s); } finally { scanning = false; }
  }
  // True while a scan runs: the page state it works out holds for the scan.
  var scanning = false;
  function scanSteps(doc, s) {
    lateHides = false;
    curSettings = s;
    if (s.sheet && doc.documentElement && !sheetMode(doc)) doc.documentElement.classList.add("__ih-sheet");
    scanText = indexText(doc);

    var articles = doc.querySelectorAll("article");
    var visible = 0;
    var limitHit = false;

    // On the feed, Instagram shows one "Suggested posts" header and then plain,
    // unlabeled posts after it. Everything after that header is suggested.
    var suggestedStart = null;
    if (s.hideSuggested && isFeedPage(doc)) {
      // Found by its text (whatever tag Instagram uses), from the one text pass.
      var heads = scanText.suggested;
      for (var h = 0; h < heads.length; h++) {
        if (heads[h].children.length <= 2 && textOf(heads[h]).trim() === "suggested posts" && !heads[h].closest("article")) {
          suggestedStart = heads[h];
          break;
        }
      }
    }

    for (var i = 0; i < articles.length; i++) {
      var a = articles[i];
      var hideIt = false;
      // Never in a chat: a message can read "Suggested for you".
      if (s.hideSuggested && !inChat(doc) && hasSuggestedLabel(a)) hideIt = true;
      // "For you" mixes in posts from accounts you don't follow; those show a
      // Follow button by the name. Hiding them leaves only people you follow.
      if (s.hideSuggested && isFeedPage(doc) && hasFollowButton(a)) hideIt = true;
      // Only in the feed: a reel or post a friend sends you stays visible even if
      // it's a paid partnership.
      if (s.hideAds && isFeedPage(doc) && isSponsored(a)) hideIt = true;
      if (suggestedStart && (suggestedStart.compareDocumentPosition(a) & 4)) hideIt = true; // 4 = FOLLOWING
      // Feed posts that are Reels link to /reel/ID. Only in the feed: on /reel/ID
      // itself (a reel someone sent you) the article IS the reel you opened.
      if (s.hideReels && isFeedPage(doc) && a.querySelector('a[href^="/reel/"]')) hideIt = true;
      if (!hideIt && s.limitFeed && isFeedPage(doc)) {
        if (visible >= s.feedLimit) {
          hideIt = true;
          limitHit = true;
        } else {
          visible++;
        }
      }
      if (hideIt) hide(a);
      else a.classList.remove("__ih-hidden");
    }

    if (s.hideSuggested) safe(function () {
      // "Suggested for you" account carousels and sections outside articles.
      var labels = scanText.suggested;
      for (var j = 0; j < labels.length; j++) {
        var el = labels[j];
        if (el.children.length > 2) continue; // only small label elements
        // A chat message can read "Suggested for you": never hide a chat.
        if (inChat(doc) || el.closest(CHAT_ITEM)) continue;
        // Activity and follow lists mix real rows and suggestions in one list: hide
        // only the heading here (the rows after it are handled below).
        if (FOLLOW_LISTS.test((doc.location && doc.location.pathname) || "")) {
          var head = el;
          while (head.parentElement && (head.parentElement.textContent || "").trim().length <= 40 &&
                 !head.parentElement.querySelector("a[href], button, [role='button']")) head = head.parentElement;
          hide(head);
          continue;
        }
        var section = el.closest("article") || suggestedBlockOf(el, doc.body);
        if (section && section !== doc.body && section.tagName !== "MAIN") hide(section);
      }
    });

    if (s.hideSuggested && isFeedPage(doc)) safe(function () {
      // With few follows, Instagram fills the feed with a list of accounts to
      // follow (not posts). Hide each of those rows.
      var btns = scanText.follow;
      for (var b = 0; b < btns.length; b++) {
        if (btns[b].closest("article, header, nav, [role='dialog']")) continue;
        var row = followRowOf(btns[b], doc.body);
        if (row) hide(row);
      }
    });

    // Activity, and the Followers / Following lists of a profile: Instagram
    // adds account suggestions after a "Suggested for you" heading.
    if (s.hideSuggested && FOLLOW_LISTS.test((doc.location && doc.location.pathname) || "")) safe(function () {
      // Activity: real "started following you" rows have Follow Back buttons and
      // stay. Account suggestions come after a "Suggested for you" heading.
      var first = scanText.suggested[0];
      if (!first) return;
      var btns = scanText.follow;
      for (var b = 0; b < btns.length; b++) {
        if (!(first.compareDocumentPosition(btns[b]) & 4)) continue; // 4 = after it
        var row = followRowOf(btns[b], doc.body);
        if (row) hide(row);
      }
    });

    // Remote hideSelectors (data from rules.json), with the same guards as their CSS.
    safe(function () { applyRemoteSelectors(doc); });

    // Show again whatever this scan no longer hides (e.g. a setting turned off),
    // before the steps below look at what's visible.
    unhideStale(doc, true);
    lateHides = true;

    if (s.hideSuggested && isFeedPage(doc)) {
      // The "Suggested for you | More accounts" tab strip: once its tabs are
      // hidden, hide the strip (and its underline) too.
      var lists = doc.querySelectorAll("[role='tablist']");
      for (var tl = 0; tl < lists.length; tl++) {
        var tabsIn = lists[tl].querySelectorAll("[role='tab']");
        var allHidden = tabsIn.length > 0;
        for (var ti = 0; ti < tabsIn.length; ti++) if (!tabsIn[ti].closest(".__ih-hidden")) allHidden = false;
        if (allHidden) hide(lists[tl]);
      }
    }

    // Each step runs on its own: if Instagram's page trips one, the others
    // (and the caught-up screen) still work.
    safe(function () { fixSharedReelLinks(doc, s); });
    safe(function () { collapseNavSlots(doc, s); });
    safe(function () { markActiveTab(doc); });
    safe(function () { markIgHeader(doc, s); });
    safe(function () { markActivityNews(doc, s); });
    safe(function () { markSheetHeader(doc, s); });
    safe(function () { markStoryReply(doc, s); });
    safe(function () { markInboxTitle(doc); });
    safe(function () { handlePrompts(doc, s); });
    safe(function () { dropBarOffsets(doc, s); });
    safe(function () { reportState(doc); });
    safe(function () { handleSignedOut(doc, s); });
    safe(function () { updateEndCard(doc, s, limitHit, articles); });
    safe(function () { relabelFeedHeader(doc, s); });
    safe(function () { collapseFeedGap(doc, articles); });
    lateHides = false;
    unhideStale(doc, false);
    // After blocks that fill in again have come back, so it never covers them.
    safe(function () { pullFirstPostUp(doc, articles); });
    safe(function () { updateEmptyState(doc, s, articles); });
    safe(function () { markSkeletons(doc); });
    safe(function () { reportReady(doc); });
    safe(function () { markLateImages(doc); });
    safe(function () { checkPosted(doc); });
  }

  function safe(fn) {
    try { fn(); } catch (e) { if (typeof console !== "undefined") console.error("[Hush]", e); }
  }

  // True if el shows anything: visible text, a picture, video or control.
  // Things we hid don't count.
  function showsSomething(el) {
    if (el.nodeType === 3) return /\S/.test(el.nodeValue);
    if (el.nodeType !== 1) return false;
    if (el.classList.contains("__ih-hidden")) return false;
    // Hidden by our CSS rules (e.g. the stories tray with Hide Stories on).
    var view = el.ownerDocument && el.ownerDocument.defaultView;
    if (view && view.getComputedStyle && view.getComputedStyle(el).display === "none") return false;
    if (/^(IMG|VIDEO|CANVAS|SVG|INPUT|BUTTON|TEXTAREA|IFRAME)$/i.test(el.tagName)) return true;
    for (var c = el.firstChild; c; c = c.nextSibling) if (showsSomething(c)) return true;
    return false;
  }

  // On the feed, a block above the first post that is left empty once we hide
  // stories or suggestions (Instagram keeps its height) becomes a big blank gap.
  function firstPost(doc, articles) {
    if (!isFeedPage(doc)) return null;
    var main = doc.querySelector("main");
    var first = null;
    for (var i = 0; i < articles.length; i++) if (!articles[i].classList.contains("__ih-hidden")) { first = articles[i]; break; }
    if (!main || !first || !main.contains(first)) return null;
    return { main: main, first: first };
  }

  function scrollTop(doc) {
    var view = doc.defaultView || doc.ownerDocument && doc.ownerDocument.defaultView;
    var se = (doc.ownerDocument || doc).scrollingElement;
    return (view && view.scrollY) || (se && se.scrollTop) || 0;
  }

  function collapseFeedGap(doc, articles) {
    var f = firstPost(doc, articles);
    if (!f) return;
    var main = f.main, first = f.first;
    var atTop = scrollTop(doc) < 40;
    var emptiedBy = ".__ih-hidden, " + linkRules(curSettings).concat("a[href^='/stories/']").join(", ");
    for (var node = first; node && node !== main; node = node.parentElement) {
      for (var sib = node.previousElementSibling; sib; sib = sib.previousElementSibling) {
        if (sib.id === "__ih-empty" || sib.tagName === "STYLE" || sib.tagName === "SCRIPT") continue;
        // At the top of the feed any empty block above the first post (an
        // emptied or never-filled stories tray, a placeholder Instagram keeps
        // its height for) collapses. Once you have scrolled, a recycled feed
        // keeps a bare spacer above the first post: hiding that would make the
        // feed jump, so then only blocks we already collapsed, or ones emptied
        // by what we hid, go. Judged by contents, not our own mark, so a tray
        // that fills in later comes back.
        if (!atTop && !sib.classList.contains("__ih-hidden") &&
            (!sib.firstElementChild || !sib.querySelector(emptiedBy))) continue;
        var has = false;
        for (var c = sib.firstChild; c; c = c.nextSibling) if (showsSomething(c)) { has = true; break; }
        if (!has) hide(sib);
      }
    }
  }

  // Whatever else still holds space above the first post (padding Instagram
  // keeps for its stories tray or header, a box we can't see into): at the top
  // of the feed, with nothing visible in that space, move the feed column up
  // so the post starts right under the Hush bar. Measured only at the top, so
  // a recycled feed never jumps mid-scroll; anything that later shows up
  // above the post (a stories tray filling in) undoes it.
  function pullFirstPostUp(doc, articles) {
    var f = firstPost(doc, articles);
    var old = doc.querySelectorAll(".__ih-pull");
    var col = null;
    if (f) {
      col = f.first;
      while (col.parentElement && col.parentElement !== f.main) col = col.parentElement;
    }
    // Off the feed, or a different column: nothing stays pulled.
    for (var i = 0; i < old.length; i++) if (old[i] !== col) unpull(old[i]);
    if (!col) return;
    var first = f.first;
    var root = (doc.ownerDocument || doc).documentElement;
    var view = doc.defaultView;
    if (!root || !root.classList.contains("__ih-in") || !view || typeof doc.elementFromPoint !== "function") {
      if (col.classList.contains("__ih-pull")) unpull(col);
      return;
    }
    var scrolled = scrollTop(doc);
    var pulled = col.classList.contains("__ih-pull");
    // A pinned strip (Suggested for you | More accounts) needs the room above
    // the post: never pull under it.
    if (doc.querySelector(".__ih-top0, .__ih-tabspace") || dialogOpen(doc)) {
      if (pulled) unpull(col);
      return;
    }
    // Once you've scrolled, leave things as they are: measuring mid-scroll
    // would move the feed under your finger.
    if (scrolled !== 0) return;
    var r = first.getBoundingClientRect();
    var xs = [r.left + 12, (r.left + r.right) / 2, r.right - 12];
    var clear = function (bottom) {
      for (var y = 2; y < bottom; y += 12) {
        for (var k = 0; k < xs.length; k++) {
          var hit = doc.elementFromPoint(xs[k], y);
          if (!hit || hit.contains(first) || first.contains(hit) || hit.closest(".__ih-hidden")) continue;
          if (showsSomething(hit)) return false;
        }
      }
      return true;
    };
    if (pulled) {
      // Still right at the top with nothing over it: keep it.
      if (Math.abs(r.top) <= 1 && clear(3)) return;
      unpull(col);
      r = first.getBoundingClientRect();
    }
    var top = r.top;
    if (top <= 4 || top > view.innerHeight * 0.5 || !clear(top)) return;
    var margin = parseFloat(view.getComputedStyle(col).marginTop) || 0;
    col.style.setProperty("--ih-pull", Math.round(margin - top) + "px");
    col.classList.add("__ih-pull");
  }

  function unpull(el) {
    el.classList.remove("__ih-pull");
    el.style.removeProperty("--ih-pull");
  }


  // A reel a friend sends in DMs can link to /reels/ID/ (the endless Reels viewer).
  // Point it at /reel/ID/ instead, which plays just that one reel.
  function fixSharedReelLinks(doc, s) {
    if (!s.hideReels || !s.allowSingleReels) return;
    // In a chat every /reels/ link is something a friend sent.
    var d = doc.ownerDocument || doc;
    var links = doc.querySelectorAll(inChat(d) ? 'a[href^="/reels/"]' :
      '[role="row"] a[href^="/reels/"], [role="grid"] a[href^="/reels/"]');
    for (var i = 0; i < links.length; i++) {
      var m = /^\/reels\/([A-Za-z0-9_-]+)\/?/.exec(links[i].getAttribute("href"));
      if (m && m[1] !== "audio") links[i].setAttribute("href", "/reel/" + m[1] + "/");
    }
  }

  var INTERACTIVE = "a[href], button, [role='button'], [role='tab'], [role='link']";

  // The "slot" of a hidden nav link: the biggest ancestor that holds no other
  // button or link. Hiding only the <a> leaves its slot behind as an empty gap.
  function slotOf(a, stopAt) {
    var cur = a;
    while (cur.parentElement && cur.parentElement !== stopAt) {
      var items = cur.parentElement.querySelectorAll(INTERACTIVE);
      var outside = false;
      for (var i = 0; i < items.length; i++) if (items[i] !== cur && !cur.contains(items[i])) { outside = true; break; }
      if (outside) break;
      cur = cur.parentElement;
    }
    return cur;
  }

  // A bar of tabs: at most 8 slots, little text, short, and every slot holds
  // a link or button. A list of accounts, posts or chats is none of these.
  function isNavRow(row) {
    var kids = row.children;
    if (kids.length > 8 || (row.textContent || "").trim().length > 80) return false;
    if (row.querySelector("input, textarea, video, article")) return false;
    for (var k = 0; k < kids.length; k++) {
      if (!kids[k].matches(INTERACTIVE) && !kids[k].querySelector(INTERACTIVE)) return false;
    }
    var r = row.getBoundingClientRect ? row.getBoundingClientRect() : null;
    return !(r && r.height > 120);
  }

  function collapseNavSlots(doc, s) {
    var oldRows = doc.querySelectorAll(".__ih-navrow");
    for (var r = 0; r < oldRows.length; r++) oldRows[r].classList.remove("__ih-navrow");
    var rules = linkRules(s);
    if (!rules.length || !doc.body) return;
    var links = doc.querySelectorAll(rules.join(","));
    for (var i = 0; i < links.length; i++) {
      var a = links[i];
      // Links inside posts or messages are content, not navigation.
      if (a.closest("article, [role='row'], [role='listitem']")) continue;
      var slot = slotOf(a, doc.body);
      var row = slot.parentElement;
      if (!row || row === doc.body || row.children.length < 3) continue;
      // A nav slot is an icon and maybe a short label, never a whole region.
      if ((slot.textContent || "").trim().length > 30) continue;
      // Hide the link's slot either way, but only even out a real bar: a few
      // short icon slots, not a list. (tony, 19 Dec: the "Suggested for you |
      // See all" row of the Following list turned the whole list into columns.)
      hide(slot);
      if (isNavRow(row)) row.classList.add("__ih-navrow");
    }
  }

  // The tab for the page you're on turns Hush indigo (fading, see buildCSS).
  // The tab bar is found from its Messages link, so it works on every page,
  // not only where Hush hid a tab.
  function firstSegment(path) { return (String(path || "").split("/")[1] || ""); }
  var HOME_LINK = 'a[href="/"], a[href^="/?"]';
  function findTabBar(doc) {
    // Logged out, Instagram's links can go through the login page
    // (/accounts/login/?next=/direct/inbox/), so match "direct" anywhere.
    var dms = doc.querySelectorAll('a[href*="/direct/"], a[href*="%2Fdirect%2F"]');
    for (var i = 0; i < dms.length; i++) {
      if (dms[i].closest("article, [role='row'], [role='listitem'], [role='dialog']")) continue;
      for (var p = dms[i].parentElement; p && p !== doc.body; p = p.parentElement) {
        if (p.matches("main, [role='main']")) break;
        // Never the page itself: a tab bar holds no page content or header. (On a
        // fresh load the whole app root can have few links and no height yet.)
        if (p.querySelector("main, [role='main'], header, article")) break;
        var count = p.querySelectorAll("a[href]").length;
        if (count > 8) break; // a list of chats, not a tab bar
        if (!p.querySelector(HOME_LINK) || count < 3) continue;
        // A tab bar is short and sits at the bottom of the screen.
        var r = p.getBoundingClientRect();
        var vh = (doc.defaultView && doc.defaultView.innerHeight) || 800;
        if (r.height > 0 && (r.height > 120 || r.top < vh * 0.6)) continue;
        return p;
      }
    }
    // Fallback: the bar we already evened out after hiding tabs.
    return doc.querySelector(".__ih-navrow");
  }
  // The pinned container around the tab bar: the nearest fixed or sticky
  // ancestor (a few levels up) that holds no page content.
  function tabBoxOf(doc, bar) {
    var view = doc.defaultView;
    var cur = bar;
    for (var i = 0; i < 6 && cur && cur !== doc.body; i++) {
      if (cur.matches("main, article, header, [role='main']") || cur.querySelector("main, article, header, [role='main']")) break;
      var pos = view && view.getComputedStyle ? view.getComputedStyle(cur).position : "";
      if (pos === "fixed" || pos === "sticky") return cur;
      cur = cur.parentElement;
    }
    return bar;
  }

  // The tab bar rarely changes, so reuse the one found last time while it's
  // still on the page and still looks like a tab bar.
  function cachedTabBar(doc) {
    var bar = doc.__ihBar;
    if (bar && bar.isConnected && bar.querySelector('a[href*="/direct/"], a[href*="%2Fdirect%2F"]') &&
        bar.querySelector(HOME_LINK) && !bar.querySelector("main, [role='main'], header, article")) return bar;
    bar = findTabBar(doc);
    doc.__ihBar = bar;
    doc.__ihBox = null;
    return bar;
  }

  // Instagram's own header row on the feed (+, "For you", heart). In the app
  // these controls are in the Hush bar, so the whole row (and an empty spacer
  // that holds its height, if any) is hidden.
  // Real logged-in page (17 Dec): <header> (fixed) holds the title on the left
  // and, on the right, + (<a href="#"> with svg[aria-label="Create"]) and the
  // heart (<a href="/notifications/">), inside nav > div wrappers that hold
  // its height in the page.
  var CREATE_SEL = 'a[href^="/create"], [aria-label="Create"], [aria-label="New post"]';
  var ACTIVITY_SEL = 'a[href*="/notifications"], [aria-label="Notifications"]';
  function controls(doc, sel) {
    var found = doc.querySelectorAll(sel), out = [], inHeader = [];
    for (var i = 0; i < found.length; i++) {
      var el = found[i].closest("a, [role='link'], [role='button'], button") || found[i];
      if (el.closest("article, [role='dialog'], .__ih-tabbar, .__ih-tabbox")) continue;
      if (out.indexOf(el) !== -1 || inHeader.indexOf(el) !== -1) continue;
      (el.closest("header") ? inHeader : out).push(el);
    }
    return inHeader.concat(out); // Instagram's header first
  }
  var NOT_HEADER = "article, [role='tablist'], main, [role='main'], .__ih-tabbar, .__ih-tabbox, #__ih-empty";
  function igHeaderRow(doc) {
    var create = controls(doc, CREATE_SEL);
    for (var i = 0; i < create.length; i++) {
      var row = create[i].parentElement;
      while (row && row !== doc.body && !row.querySelector(ACTIVITY_SEL)) {
        if (row.matches("main, [role='main'], section")) { row = null; break; }
        row = row.parentElement;
      }
      if (!row || row === doc.body || row.matches("main, [role='main'], section")) continue;
      if (row.querySelector(NOT_HEADER)) continue;
      if (row.querySelectorAll("a[href]").length > 6) continue;
      if (row.getBoundingClientRect().height > 120) continue;
      return row;
    }
    return null;
  }
  function markIgHeader(doc, s) {
    var old = doc.querySelectorAll(".__ih-igheader");
    var keep = [];
    // Notifications can mount a fresh copy of the feed header during routing.
    var activityHeader = s.nativeTabs && /^\/notifications(?:\/|$)/.test(doc.location.pathname) && igHeaderRow(doc);
    if (s.nativeTabs && !isFeedPage(doc) && !activityHeader) {
      // Leaving the feed (e.g. heart): Instagram keeps the feed header for a
      // moment; keep it hidden so it doesn't flash.
      for (var q = 0; q < old.length; q++) {
        if (old[q].isConnected && (old[q].querySelector(CREATE_SEL) || old[q].__ihSpacer)) keep.push(old[q]);
      }
    } else if (s.nativeTabs) {
      var row = activityHeader || igHeaderRow(doc);
      if (row) {
        // Take the whole header (title too) and the wrappers holding its
        // height: the highest ancestor that is still only the header.
        var box = row;
        var cur = row.parentElement;
        for (var i = 0; i < 8 && cur && cur !== doc.body; i++) {
          if (cur.matches("main, [role='main'], section, body") || cur.querySelector(NOT_HEADER)) break;
          if (cur.querySelectorAll("a[href]").length > 6) break;
          if (cur.getBoundingClientRect().height > 120) break;
          box = cur;
          cur = cur.parentElement;
        }
        keep.push(box);
        var sibs = box.parentElement ? box.parentElement.children : [];
        for (var j = 0; j < sibs.length; j++) {
          var sb = sibs[j];
          if (sb === box || /^(SCRIPT|STYLE)$/.test(sb.tagName) || sb.matches(NOT_HEADER)) continue;
          if ((sb.textContent || "").trim() || sb.querySelector("a, img, svg, video, button, input, [role]")) continue;
          var h = sb.getBoundingClientRect().height;
          // Once hidden a spacer measures 0: keep the one we already hid.
          if ((h > 0 && h <= 120) || sb.classList.contains("__ih-igheader")) { sb.__ihSpacer = true; keep.push(sb); }
        }
      }
    }
    for (var o = 0; o < old.length; o++) {
      if (keep.indexOf(old[o]) !== -1) continue;
      old[o].classList.remove("__ih-igheader");
      // Only take off an aria-hidden we put there ourselves.
      if (old[o].__ihAria) { old[o].removeAttribute("aria-hidden"); delete old[o].__ihAria; }
    }
    for (var k = 0; k < keep.length; k++) {
      if (!keep[k].classList.contains("__ih-igheader")) keep[k].classList.add("__ih-igheader");
      // Invisible, so VoiceOver mustn't read it either (the Hush bar has its own + and heart).
      if (keep[k].getAttribute("aria-hidden") !== "true") { keep[k].setAttribute("aria-hidden", "true"); keep[k].__ihAria = true; }
    }
    markPinnedUnderHeader(doc, s, keep.length > 0);
  }

  // New activity (a follower, a like): Instagram shows a red pill with a
  // person or heart and a count under its heart, for a few seconds, and may put
  // a red dot on the heart itself (tony's phone, 19 Dec 2026). Its header is
  // hidden under the Hush bar, so the pill floated out of line. Hush hides the
  // pill and tells the app, which puts a quiet indigo dot on its own heart
  // until Activity is opened. Markup unknown: found by look (a small solid red
  // box near the top right with a number or icon), never by class names.
  function isRed(cs) {
    var m = /rgba?\(\s*(\d+)[,\s]+(\d+)[,\s]+(\d+)(?:[,\s\/]+([\d.]+))?/.exec(cs.backgroundColor || "");
    if (!m) return false;
    var a = m[4] === undefined ? 1 : parseFloat(m[4]);
    return a >= 0.6 && +m[1] >= 200 && +m[2] <= 110 && +m[3] <= 130;
  }
  var PILL_SKIP = "article, main, [role='main'], [role='dialog'], .__ih-tabbar, .__ih-tabbox, #__ih-empty";
  function activityPill(el, view, w) {
    for (var cur = el, n = 0; cur && n < 6 && cur !== cur.ownerDocument.body; n++, cur = cur.parentElement) {
      if (cur.closest(PILL_SKIP)) return null;
      var r = cur.getBoundingClientRect();
      if (r.width < 18 || r.width > 220 || r.height < 14 || r.height > 70) continue;
      if (r.top > 170 || r.left + r.width / 2 < w * 0.45) continue;
      if (!isRed(view.getComputedStyle(cur))) continue;
      if (!/\d/.test(cur.textContent || "") && !cur.querySelector("svg, img")) continue;
      // The whole pill (with its little arrow): the highest box still pill-sized.
      var box = cur;
      for (var up = cur.parentElement, k = 0; up && k < 3 && up !== up.ownerDocument.body; up = up.parentElement, k++) {
        var ur = up.getBoundingClientRect();
        if (ur.width > 240 || ur.height > 90 || up.closest(PILL_SKIP) || up.querySelector("a[href]")) break;
        box = up;
      }
      return box;
    }
    return null;
  }
  function markActivityNews(doc, s) {
    if (!s.nativeTabs) return;
    var view = doc.defaultView;
    if (!view || !view.getComputedStyle || !doc.documentElement.classList.contains("__ih-in")) return;
    var now = Date.now();
    // Cheap: a few times a second at most, with one catch-up look after.
    if (doc.__ihActAt && now - doc.__ihActAt < 600) {
      if (!doc.__ihActTimer) doc.__ihActTimer = view.setTimeout(function () {
        doc.__ihActTimer = 0;
        safe(function () { markActivityNews(doc, s); });
      }, 600 - (now - doc.__ihActAt));
      return;
    }
    doc.__ihActAt = now;
    var found = false;
    // Already hidden, still there.
    var hidden = doc.querySelectorAll(".__ih-actpill");
    for (var i = 0; i < hidden.length; i++) if (hidden[i].isConnected) found = true;
    // A red dot or count on Instagram's own (hidden) heart.
    var hearts = doc.querySelectorAll(ACTIVITY_SEL);
    for (var h = 0; h < hearts.length && !found; h++) {
      var link = hearts[h].closest("a") || hearts[h];
      if (link.closest("article, [role='dialog']")) continue;
      var parts = link.querySelectorAll("div, span");
      for (var p = 0; p < parts.length; p++) {
        var pr = parts[p].getBoundingClientRect();
        if (pr.width >= 4 && pr.width <= 30 && pr.height >= 4 && pr.height <= 30 && isRed(view.getComputedStyle(parts[p]))) { found = true; break; }
      }
    }
    // The floating pill: look at the top right of the page.
    var w = view.innerWidth || 390;
    if (doc.elementsFromPoint) {
      var seen = [];
      for (var y = 8; y <= 160; y += 12) {
        for (var x = Math.round(w * 0.5); x < w - 4; x += 16) {
          var stack = doc.elementsFromPoint(x, y);
          for (var e = 0; e < stack.length && e < 4; e++) {
            var el = stack[e];
            if (seen.indexOf(el) !== -1 || el === doc.body || el === doc.documentElement) continue;
            seen.push(el);
            var pill = activityPill(el, view, w);
            if (pill && !pill.classList.contains("__ih-actpill")) {
              pill.classList.add("__ih-actpill");
              pill.setAttribute("aria-hidden", "true");
              found = true;
            }
          }
        }
      }
    }
    if (found === !!doc.__ihActNew) return;
    doc.__ihActNew = found;
    if (!found) return; // the dot stays until Activity is opened
    var hh = view.webkit && view.webkit.messageHandlers && view.webkit.messageHandlers.hush;
    if (hh) try { hh.postMessage({ activityNew: true }); } catch (err) {}
  }

  // In the Activity sheet the app's bar carries the Hush logo and Done.
  // Instagram's own "<  Notifications" row stays as the page's heading, but
  // its back chevron does nothing useful there (tony's phone, 18 Dec): hide
  // just that control (visibility, so the title keeps its place). The real DOM
  // is unknown, so besides aria labels it is found by where it sits: a small
  // icon-only link or button (an svg, no text) in the top-left corner.
  var SHEET_BACK_ARIA = "[aria-label='Back'], [aria-label='Go back']";
  var SHEET_CONTROL = "a, button, [role='button'], [role='link']";
  var NOT_SHEET_BACK = "article, li, [role='listitem'], [role='row'], [role='dialog'], .__ih-hidden, #__ih-empty, .__ih-tabbar, .__ih-tabbox";
  function normText(el) { return (el.textContent || "").replace(/\s+/g, " ").trim().toLowerCase(); }
  // The small clickable thing around a candidate icon, or null.
  function sheetBackBox(doc, c) {
    if (!c || c === doc.body || c === doc.documentElement || c.closest(NOT_SHEET_BACK)) return null;
    var ctrl = c.closest(SHEET_CONTROL);
    if (!ctrl && !c.matches(SHEET_BACK_ARIA)) return null;
    ctrl = ctrl || c;
    if (normText(ctrl) || !(ctrl.matches("svg") || ctrl.querySelector("svg, img"))) return null;
    var r = ctrl.getBoundingClientRect();
    if (!(r.width > 0 && r.height > 0) || r.top >= 90 || r.left >= 80 || r.width > 96 || r.height > 80) return null;
    // A wrapper that is only this icon (it may hold the hit area).
    var box = ctrl;
    for (var p = ctrl.parentElement, j = 0; j < 3 && p && p !== doc.body; j++, p = p.parentElement) {
      var pr = p.getBoundingClientRect();
      if (normText(p) || pr.width > 96 || pr.height > 80 || p.querySelectorAll("a, button, [role='button'], [role='link']").length > 1) break;
      box = p;
    }
    return box;
  }
  function findSheetBack(doc) {
    var i, box, c;
    var aria = doc.querySelectorAll(SHEET_BACK_ARIA);
    for (i = 0; i < aria.length; i++) if ((box = sheetBackBox(doc, aria[i]))) return box;
    var best = null, bestLeft = 1e9;
    var svgs = doc.querySelectorAll("svg");
    for (i = 0; i < svgs.length && i < 80; i++) {
      var r = svgs[i].getBoundingClientRect();
      if (!(r.width > 0) || r.top >= 90 || r.left >= 80 || r.width >= 80 || r.height >= 80) continue;
      if ((box = sheetBackBox(doc, svgs[i])) && r.left < bestLeft) { best = box; bestLeft = r.left; }
    }
    if (best) return best;
    if (doc.elementFromPoint) {
      c = doc.elementFromPoint(28, 28);
      if (c && (box = sheetBackBox(doc, c))) return box;
    }
    return null;
  }
  // A story you opened (tony, 19 Dec, mockup A): the app's tab bar steps
  // aside and Instagram's reply row takes its place, in Hush's style: a
  // filled grey pill with no outline that says "Reply to name…". Only the
  // box's frame and placeholder change; typing, the heart and send are
  // Instagram's own.
  function storyReplyLabel(path) {
    var m = /^\/stories\/([a-zA-Z0-9._]{1,30})\//.exec(path || "");
    return m && m[1] !== "highlights" ? "Reply to " + m[1] + "\u2026" : "";
  }
  // The opened story's picture or video can be shown: one that fills most of
  // the screen's width has loaded (a picture) or has a frame (a video).
  function storyMediaReady(doc) {
    var view = doc.defaultView;
    var minW = ((view && view.innerWidth) || 0) * 0.5;
    var els = doc.querySelectorAll("img, video");
    for (var i = 0; i < els.length; i++) {
      var el = els[i];
      // Feed posts are articles: one still on the page doesn't count.
      if (el.closest("article") || el.getBoundingClientRect().width < minW) continue;
      if (el.tagName === "VIDEO" ? el.readyState >= 2 : el.complete && el.naturalWidth > 0) return true;
    }
    return false;
  }
  function markStoryReply(doc, s) {
    if (!s.nativeTabs || !doc.documentElement.classList.contains("__ih-viewing-story")) return;
    var view = doc.defaultView;
    var box = doc.querySelector('textarea, [role="textbox"][contenteditable="true"]');
    if (!box || !view) return;
    var label = storyReplyLabel(view.location.pathname);
    if (label && box.tagName === "TEXTAREA" && box.getAttribute("placeholder") !== label) {
      box.setAttribute("placeholder", label);
    }
    if (box.closest(".__ih-replypill")) return;
    // The outlined frame is one of the few blocks around the box, or else the
    // box itself (its own default border doesn't count while a frame exists).
    var frame = null;
    for (var el = box.parentElement, i = 0; el && el !== doc.body && i < 5; el = el.parentElement, i++) {
      var cs = view.getComputedStyle(el);
      if (parseFloat(cs.borderTopWidth) > 0 && cs.borderTopStyle !== "none") { frame = el; break; }
    }
    (frame || box).classList.add("__ih-replypill");
  }

  // The account button at the top of the Messages inbox: a short name with a
  // chevron (or the name of your own profile), above the search box and not
  // inside the chat list.
  var ACCOUNT_NAME = /^[A-Za-z0-9._]{1,30}$/;
  function inboxPath(doc) { return /^\/direct\/inbox(\/|$)/.test((doc.location && doc.location.pathname) || ""); }
  function findAccountTitle(doc) {
    var search = doc.querySelector("input");
    var mine = (pageState(doc).profile || "").replace(/^\/|\/$/g, "");
    var cands = doc.querySelectorAll("[role='button'], button, a");
    for (var i = 0; i < cands.length && i < 200; i++) {
      var el = cands[i];
      if (el.closest(CHAT_ITEM + ", .__ih-hidden, .__ih-tabbox, .__ih-tabbar, nav")) continue;
      if (search && (search.compareDocumentPosition(el) & 4)) break; // after the search box
      var t = (el.textContent || "").trim();
      if (!ACCOUNT_NAME.test(t)) continue;
      var chev = el.querySelector("svg[aria-label*='hevron'], svg[aria-label*='Down']");
      if (chev || (mine && t === mine)) return el;
    }
    return null;
  }
  function findInboxLabel(doc) {
    var els = doc.querySelectorAll("span, h1, h2, h3, div");
    for (var i = 0; i < els.length && i < 1500; i++) {
      var el = els[i];
      if (el.children.length || (el.textContent || "").trim() !== "Messages") continue;
      if (el.closest(CHAT_ITEM + ", .__ih-accttitle, .__ih-tabbox, nav")) continue;
      for (var up = el.parentElement, k = 0; up && up !== doc.body && k < 4; up = up.parentElement, k++) {
        if (/^Messages\s*Requests(\s*\(\d+\))?$/.test((up.textContent || "").trim().replace(/\s+/g, " "))) return el;
      }
    }
    return null;
  }
  function markInboxTitle(doc) {
    var onInbox = inboxPath(doc);
    var pairs = [["__ih-accttitle", onInbox ? findAccountTitle : null], ["__ih-inboxlabel", onInbox ? findInboxLabel : null]];
    for (var p = 0; p < pairs.length; p++) {
      var cls = pairs[p][0];
      var keep = pairs[p][1] ? (doc.querySelector("." + cls) || pairs[p][1](doc)) : null;
      var old = doc.querySelectorAll("." + cls);
      for (var x = 0; x < old.length; x++) if (old[x] !== keep) old[x].classList.remove(cls);
      if (keep && !keep.classList.contains(cls)) keep.classList.add(cls);
    }
    var title = doc.querySelector(".__ih-accttitle");
    if (title && title.getAttribute("aria-label") !== "Messages") {
      title.setAttribute("aria-label", "Messages");
      title.setAttribute("aria-disabled", "true");
      title.setAttribute("tabindex", "-1");
    }
  }

  function markSheetHeader(doc, s) {
    var old = doc.querySelectorAll(".__ih-sheetback");
    var keep = null;
    if (sheetMode(doc)) {
      // Hidden it still measures the same: keep the one we hid while it's there.
      for (var q = 0; q < old.length && !keep; q++) if (old[q].isConnected && sheetBackBox(doc, old[q])) keep = old[q];
      keep = keep || findSheetBack(doc);
    }
    for (var x = 0; x < old.length; x++) {
      if (old[x] === keep) continue;
      old[x].classList.remove("__ih-sheetback");
      if (old[x].__ihAria) { old[x].removeAttribute("aria-hidden"); delete old[x].__ihAria; }
    }
    if (keep) {
      if (!keep.classList.contains("__ih-sheetback")) keep.classList.add("__ih-sheetback");
      if (keep.getAttribute("aria-hidden") !== "true") { keep.setAttribute("aria-hidden", "true"); keep.__ihAria = true; }
    }
  }

  // Instagram pins some blocks (the Suggested | More accounts tabs) just
  // under its own header, e.g. sticky with top: 45px. With that header gone
  // they'd stop 45px down and leave a gap under the Hush bar.
  function markPinnedUnderHeader(doc, s, headerHidden) {
    var old = doc.querySelectorAll(".__ih-top0");
    var previousSpace = doc.querySelectorAll(".__ih-tabspace");
    var spaced = [];
    var keep = [];
    var view = doc.defaultView;
    if (headerHidden && view && view.getComputedStyle) {
      // Instagram's tabs may sit in the page or in its own fixed top bar.
      var starts = doc.querySelectorAll("[role='tablist']");
      for (var i = 0; i < starts.length; i++) {
        if (starts[i].closest("article, [role='dialog'], .__ih-hidden, .__ih-tabbox")) continue;
        var cur = starts[i];
        for (var k = 0; k < 5 && cur && !cur.matches("main, [role='main'], body"); k++) {
          var cs = view.getComputedStyle(cur);
          if (cs.position === "sticky" || cs.position === "fixed") {
            // Standalone strips can be fixed or sticky. A shared bar can
            // also change into a standalone strip without replacing its node.
            var shift = 0;
            // Or one fixed bar holding Instagram's (invisible) header row and,
            // under it, the tabs: shift the bar up by the header's height.
            if (cs.position === "fixed" && cur.querySelector(".__ih-igheader, " + CREATE_SEL)) {
              var off = starts[i].getBoundingClientRect().top - cur.getBoundingClientRect().top;
              if (off >= 30 && off <= 70) {
                shift = -Math.round(off);
              }
            }
            var top = cur.classList.contains("__ih-top0") ? cur.__ihTop : parseFloat(cs.top);
            if (!shift && cur.classList.contains("__ih-top0")) {
              // The cached top can be stale: a bar kept for its shift (top 0)
              // may since have become a strip pinned under the header. Read
              // its real top without our rule (class changes aren't observed).
              cur.classList.remove("__ih-top0");
              top = parseFloat(view.getComputedStyle(cur).top);
              cur.classList.add("__ih-top0");
            }
            if (shift || (top >= 30 && top <= 70)) {
              cur.__ihTop = top;
              if (shift) cur.style.setProperty("--ih-shift", shift + "px");
              else cur.style.removeProperty("--ih-shift");
              keep.push(cur);
              // Fixed strips occupy no flow space. Align the next block's
              // content edge to the strip, accounting for existing padding
              // and scroll. Sticky strips already occupy their own height.
              var next = cur.nextElementSibling;
              if (cs.position === "fixed" && next && isFeedPage(doc) &&
                  !s.hideSuggested && /suggested for you|more accounts/i.test(starts[i].textContent)) {
                var height = starts[i].getBoundingClientRect().height;
                var origin = next.getBoundingClientRect().top + view.scrollY;
                if (height > 0 && height <= 100 && Math.abs(origin) <= height && next.getClientRects().length) {
                  var pad = Math.max(0, Math.ceil(height - origin)) + "px";
                  if (next.style.getPropertyValue("--ih-tabspace") !== pad) next.style.setProperty("--ih-tabspace", pad);
                  next.classList.add("__ih-tabspace");
                  spaced.push(next);
                }
              }
            }
            break;
          }
          cur = cur.parentElement;
        }
      }
    }
    for (var p = 0; p < previousSpace.length; p++) {
      if (spaced.indexOf(previousSpace[p]) !== -1) continue;
      previousSpace[p].classList.remove("__ih-tabspace");
      previousSpace[p].style.removeProperty("--ih-tabspace");
    }
    for (var o = 0; o < old.length; o++) {
      if (keep.indexOf(old[o]) !== -1) continue;
      old[o].classList.remove("__ih-top0");
      old[o].style.removeProperty("--ih-shift");
      delete old[o].__ihTop;
    }
    for (var n = 0; n < keep.length; n++) if (!keep[n].classList.contains("__ih-top0")) keep[n].classList.add("__ih-top0");
  }

  // The Hush bar's + and heart: tap Instagram's own control (so its own flow
  // runs), or open the page directly if this page doesn't have it.
  // Instagram's + opens the photo picker straight from the feed, so with no +
  // on this page the app goes to the feed first and asks again ("missing").
  // A full tap (pointer, touch-like mouse events, then click): Instagram's +
  // menu doesn't open on a bare .click().
  function tap(doc, el) {
    var view = doc.defaultView;
    var r = el.getBoundingClientRect();
    var o = { bubbles: true, cancelable: true, composed: true, view: view, button: 0,
              clientX: r.left + r.width / 2, clientY: r.top + r.height / 2 };
    function fire(type, Ctor) {
      try { el.dispatchEvent(new Ctor(type, o)); } catch (e) {}
    }
    var P = view && view.PointerEvent, M = view && view.MouseEvent;
    // Instagram's touch path opens the photo picker even for a hidden +.
    var touchEnd = null;
    try {
      var t = new view.Touch({ identifier: 1, target: el, clientX: o.clientX, clientY: o.clientY });
      var to = { bubbles: true, cancelable: true, composed: true, view: view };
      el.dispatchEvent(new view.TouchEvent("touchstart", Object.assign({ touches: [t], targetTouches: [t], changedTouches: [t] }, to)));
      touchEnd = function () { el.dispatchEvent(new view.TouchEvent("touchend", Object.assign({ touches: [], targetTouches: [], changedTouches: [t] }, to))); };
    } catch (e) {}
    if (P) { o.pointerId = 1; o.pointerType = "touch"; o.isPrimary = true; fire("pointerdown", P); }
    if (M) fire("mousedown", M);
    if (P) fire("pointerup", P);
    if (touchEnd) try { touchEnd(); } catch (e) {}
    if (M) fire("mouseup", M);
    // Instagram's + is <a href="#">: don't also jump to "/#" (an extra Back step).
    if (el.getAttribute && el.getAttribute("href") === "#") {
      el.addEventListener("click", function (e) { e.preventDefault(); }, { once: true });
    }
    el.click();
  }
  function actionControls(doc, sel) {
    var found = controls(doc, sel);
    if (!found.length) {
      // Instagram's own (hidden) bottom bar may have the + instead.
      var inBar = doc.querySelectorAll(".__ih-tabbox " + sel.split(", ").join(", .__ih-tabbox "));
      for (var i = 0; i < inBar.length; i++) found.push(inBar[i].closest("a, [role='link'], [role='button'], button") || inBar[i]);
    }
    return found;
  }
  function runAction(doc, kind) {
    if (CREATE_ITEMS[kind]) return runCreate(doc, kind);
    var sel = kind === "create" ? CREATE_SEL : ACTIVITY_SEL;
    var found = actionControls(doc, sel);
    if (found.length) { tap(doc, found[0]); return "clicked"; }
    if (kind === "activity" && doc.location) { doc.location.assign("/notifications/"); return "opened"; }
    return "missing";
  }

  // Opening a page from the app (search, Activity, a list, the Home tab) the
  // way Instagram's own links do, without reloading the whole site (tony,
  // 19 Dec: every tap from search showed Instagram's logo screen, twice).
  // A link Instagram drew for that page (e.g. its own hidden Home tab) is
  // tapped. Otherwise the address changes in place and Instagram's router is
  // told (as Back does); softGoCheck then makes sure the page really changed
  // and does the full load if not. Returns "same", "clicked", "routed", or
  // "missing" (the app then loads the page as before).
  function softTarget(win, path) {
    if (typeof path !== "string" || path.charAt(0) !== "/" || path.charAt(1) === "/") return null;
    try {
      var u = new win.URL(path, win.location.href);
      return u.origin === win.location.origin ? u : null;
    } catch (e) { return null; }
  }
  function trimSlash(p) { return String(p || "").replace(/\/+$/, "") || "/"; }
  function samePlace(a, b) { return trimSlash(a.pathname) === trimSlash(b.pathname) && a.search === b.search; }
  function mainParts(doc) {
    var main = doc.querySelector("main, [role='main']");
    if (!main) return null;
    var kids = [];
    var text = "";
    for (var c = main.firstElementChild; c; c = c.nextElementSibling) {
      if (/^__ih/.test(c.id || "")) continue;
      kids.push(c);
      text += c.textContent || "";
    }
    return { main: main, kids: kids, text: text };
  }
  // "(2) Inbox • Direct" and "Inbox • Direct" are the same page.
  function pageTitle(doc) { return String(doc.title || "").replace(/^\(\d+\)\s*/, ""); }
  function softGo(doc, path) {
    var win = doc.defaultView;
    if (!win || !win.location || !win.history || !doc.body) return "missing";
    var target = softTarget(win, path);
    if (!target) return "missing";
    if (shouldBlockPath(target.pathname, win.__instahush || {})) return "missing";
    if (samePlace(target, win.location)) return "same";
    var go = { path: target.pathname + target.search, place: target, title: pageTitle(doc), parts: mainParts(doc) };
    var links = doc.querySelectorAll("a[href]");
    for (var i = 0; i < links.length; i++) {
      var href = links[i].getAttribute("href");
      if (!href || href.charAt(0) !== "/" || links[i].closest("article, [role='dialog'], #__ih-empty")) continue;
      var u = softTarget(win, href);
      if (u && samePlace(u, target)) {
        go.from = new win.URL(win.location.href);
        doc.__ihGo = go;
        tap(doc, links[i]);
        return "clicked";
      }
    }
    doc.__ihGo = go;
    try {
      win.history.pushState(null, "", go.path);
      win.dispatchEvent(new win.PopStateEvent("popstate", { state: null }));
    } catch (e) {
      doc.__ihGo = null;
      return "missing";
    }
    return "routed";
  }
  // After softGo: "ok" (the page changed, or you went elsewhere), "waiting",
  // or, on the last look (`final`) with nothing changed, "reloaded": the page
  // loads in full, in place of the address softGo added. Instagram may keep
  // the old page up while the new one's data arrives, so only the last look
  // ever reloads.
  function softGoCheck(doc, final) {
    var win = doc.defaultView;
    var go = doc.__ihGo;
    if (!go || !win || !win.location) return "ok";
    if (!samePlace(go.place, win.location)) {
      // A tapped link that never left the page: load it, on the last look.
      if (go.from && samePlace(go.from, win.location)) {
        if (!final) return "waiting";
        doc.__ihGo = null;
        win.location.assign(go.path);
        return "reloaded";
      }
      doc.__ihGo = null;
      return "ok";
    }
    var now = mainParts(doc);
    var was = go.parts;
    var moved;
    if (!was && !now) moved = false; // no main on either: can't tell, so the title decides
    else if (!was || !now) moved = true;
    else {
      moved = now.main !== was.main || now.kids.length !== was.kids.length || now.text !== was.text;
      for (var i = 0; !moved && i < was.kids.length; i++) {
        if (!was.kids[i].isConnected || now.kids[i] !== was.kids[i]) moved = true;
      }
    }
    var renamed = pageTitle(doc) !== go.title;
    if ((moved || (!was && !now)) && renamed) { doc.__ihGo = null; return "ok"; }
    if (!final) return "waiting";
    // Some pages keep the title (Home's two feeds): drawn content is enough.
    if (moved && now && (now.main.textContent || "").trim().length > 20) { doc.__ihGo = null; return "ok"; }
    doc.__ihGo = null;
    win.location.replace(go.path);
    return "reloaded";
  }

  // The app's own Post / Story menu (from the Hush bar's +): tap Instagram's
  // +, then its "Post" or "Story" item, with Instagram's own little menu kept
  // invisible the whole time (html.__ih-creating, then .__ih-ghost on the
  // menu). Post opens Instagram's photo picker. Returns "clicked" (or
  // "missing" with no + on the page) at once; the rest happens as the menu
  // appears. window.__instahushCreateState ends as "tapped", or "nomenu" if
  // no menu came (Instagram may have gone straight to its picker).
  var CREATE_ITEMS = { createPost: "post", createStory: "story" };
  var CREATE_WAIT_MS = 1500;
  var GHOST_MS = 1500;
  var PICKER_MS = 3000;
  var MENU_ITEM = "a, button, [role='button'], [role='menuitem'], [role='link'], [tabindex]";
  // Instagram's menu: a "Post" and a "Story" item together in one small
  // block (so a comment box's own "Post" button never counts).
  function createMenu(doc, want) {
    if (!doc.body) return null;
    var found = { post: [], story: [] };
    var walker = doc.createTreeWalker(doc.body, 4 /* SHOW_TEXT */);
    var n;
    while ((n = walker.nextNode())) {
      var v = n.nodeValue;
      if (!v || v.length > 16) continue;
      var t = v.trim().toLowerCase();
      if (t !== "post" && t !== "story") continue;
      var el = n.parentElement;
      if (!el || el.closest("article, .__ih-hidden, #__ih-empty") || !el.getClientRects().length) continue;
      found[t].push(el);
    }
    var other = want === "post" ? "story" : "post";
    for (var i = 0; i < found[want].length; i++) {
      for (var j = 0; j < found[other].length; j++) {
        var menu = found[want][i].parentElement;
        while (menu && !menu.contains(found[other][j])) menu = menu.parentElement;
        if (!menu || menu === doc.body || menu === doc.documentElement) continue;
        if ((menu.textContent || "").trim().length > 40 || menu.querySelector("main, [role='main'], article")) continue;
        // A small popup only (not a page-sized block that happens to hold both words).
        var mr = menu.getBoundingClientRect();
        if ((mr.width || mr.height) && (mr.width > 300 || mr.height > 200)) continue;
        // The real control around the label (Instagram's handler is on it).
        var item = found[want][i], c = item;
        for (; c && c !== menu; c = c.parentElement) if (c.matches(MENU_ITEM)) { item = c; break; }
        return { item: item, menu: menu };
      }
    }
    return null;
  }
  // The layer the menu sits in (a full-screen catcher, say), up to anything
  // that holds the page itself.
  function menuLayer(doc, menu) {
    var g = menu;
    while (g.parentElement && g.parentElement !== doc.body &&
           !g.parentElement.querySelector("main, [role='main'], article, .__ih-tabbar, #__ih-empty")) g = g.parentElement;
    return g;
  }
  // html.__ih-picker: photo inputs parked under the + (see the CSS), for as
  // long as a Post / Story run needs, plus a moment after.
  function pickerOn(doc) {
    if (doc.__ihPickerTimer && doc.defaultView) doc.defaultView.clearTimeout(doc.__ihPickerTimer);
    doc.__ihPickerTimer = 0;
    doc.documentElement.classList.add("__ih-picker");
  }
  function pickerOff(doc, delay) {
    var view = doc.defaultView;
    if (view && doc.__ihPickerTimer) view.clearTimeout(doc.__ihPickerTimer);
    var off = function () { doc.__ihPickerTimer = 0; doc.documentElement.classList.remove("__ih-picker"); };
    if (delay && view) doc.__ihPickerTimer = view.setTimeout(off, delay); else off();
  }
  // ---- The app's photo picker ----
  // Instagram's uploads (Post, Story, a chat's photo button) open a file
  // input, and WebKit shows its small Photo Library / Take Photo / Choose
  // File menu beside it. In the app the input asks the app instead, which
  // shows the full-screen iOS photo picker and hands the chosen photos and
  // videos back here (window.__instahushPicked), as if picked in the page.
  function setupPicker(win, doc) {
    if (!win.__instahushNative || !win.HTMLInputElement || win.__ihPickerReady) return;
    win.__ihPickerReady = true;
    var pending = null, files = [], parts = [];
    function ask(input) {
      var h = win.webkit && win.webkit.messageHandlers && win.webkit.messageHandlers.hush;
      if (!h || !input || input.type !== "file" || input.disabled) return false;
      try { h.postMessage({ pick: { accept: String(input.accept || ""), multiple: !!input.multiple } }); } catch (e) { return false; }
      pending = input;
      doc.__ihPicking = true;
      return true;
    }
    function done() { pending = null; files = []; parts = []; doc.__ihPicking = false; }
    var proto = win.HTMLInputElement.prototype;
    var click = proto.click;
    proto.click = function () {
      if (this.type === "file" && ask(this)) return;
      return click.apply(this, arguments);
    };
    if (typeof proto.showPicker === "function") {
      var show = proto.showPicker;
      proto.showPicker = function () {
        if (this.type === "file" && ask(this)) return;
        return show.apply(this, arguments);
      };
    }
    // A tap on the input itself or on its label.
    doc.addEventListener("click", function (e) {
      var t = e.target;
      if (!t || !t.closest) return;
      var input = t.closest("input[type='file']");
      if (!input) {
        var label = t.closest("label");
        if (label && label.control && label.control.type === "file") input = label.control;
      }
      if (input && ask(input)) e.preventDefault();
    }, true);
    win.__instahushPicked = {
      file: function (i, name, type) { files[i] = { name: name, type: type }; parts[i] = []; },
      add: function (i, b64) {
        var bin = win.atob(b64), u = new Uint8Array(bin.length);
        for (var k = 0; k < bin.length; k++) u[k] = bin.charCodeAt(k);
        parts[i].push(u);
      },
      finish: function () {
        var input = pending, list = [];
        for (var i = 0; i < files.length; i++) {
          if (files[i]) list.push(new win.File(parts[i], files[i].name, { type: files[i].type, lastModified: Date.now() }));
        }
        done();
        if (!input || !list.length) return "none";
        try {
          var dt = new win.DataTransfer();
          for (var j = 0; j < list.length; j++) dt.items.add(list[j]);
          input.files = dt.files;
        } catch (e) { return "failed"; }
        // Photos for a post or story (never a chat's or the profile photo's):
        // keep the create flow going (see checkPosted).
        var p = (win.location && win.location.pathname) || "";
        if (!/^\/(direct|accounts)\//.test(p)) {
          var f = createFlow(doc);
          if (f && !f.sent && Date.now() - f.t < POSTED_WINDOW_MS) { f.t = Date.now(); saveFlow(doc, f); }
          else startCreateFlow(doc, "");
        }
        input.dispatchEvent(new win.Event("input", { bubbles: true }));
        input.dispatchEvent(new win.Event("change", { bubbles: true }));
        return "done";
      },
      cancel: function () {
        done();
        // Instagram's + menu may still be open (invisible): close it.
        var m = createMenu(doc, "post");
        if (m) {
          var esc = { key: "Escape", code: "Escape", keyCode: 27, bubbles: true };
          doc.dispatchEvent(new win.KeyboardEvent("keydown", esc));
          tap(doc, menuLayer(doc, m.menu));
        }
        return "cancelled";
      }
    };
  }

  function runCreate(doc, kind) {
    var want = CREATE_ITEMS[kind];
    var found = actionControls(doc, CREATE_SEL);
    if (!found.length) return "missing";
    // A new Post / Story: the app's "Posted" moment may follow (see checkPosted).
    startCreateFlow(doc, want);
    var view = doc.defaultView;
    var root = doc.documentElement;
    if (doc.__ihCreating) doc.__ihCreating.stop("cancelled");
    var job = { done: false };
    var obs = null, timer = 0, poll = 0;
    job.stop = function (state) {
      if (job.done) return;
      job.done = true;
      if (obs) obs.disconnect();
      if (timer) view.clearTimeout(timer);
      if (poll) view.clearInterval(poll);
      if (doc.__ihCreating === job) doc.__ihCreating = null;
      root.classList.remove("__ih-creating");
      // The file chooser opens right after the item tap: keep inputs anchored a while.
      pickerOff(doc, state === "tapped" ? PICKER_MS : 0);
      if (view) view.__instahushCreateState = state;
    };
    function check() {
      if (job.done) return;
      var m = createMenu(doc, want);
      if (!m) return;
      // Still invisible after the class comes off, until Instagram closes it.
      var layer = menuLayer(doc, m.menu);
      layer.classList.add("__ih-ghost");
      try { tapItem(m, layer); } finally { job.stop("tapped"); }
    }
    // Tap the item, then make sure it took: if no file input was clicked and
    // the popup is still there, try the next clickable ancestor; once it is
    // done, close Instagram's dropdown (it stays open behind the file chooser),
    // and always drop the ghost class by GHOST_MS.
    function tapItem(m, layer) {
      var opened = false;
      var onClick = function (e) {
        var t = e.target;
        if (t && t.tagName === "INPUT" && t.type === "file") opened = true;
      };
      doc.addEventListener("click", onClick, true);
      // Instagram may click a detached input; that never reaches the document.
      var proto = view && view.HTMLInputElement && view.HTMLInputElement.prototype, orig = null, wrapped = null;
      if (proto) {
        orig = proto.click;
        wrapped = function () { if (this.type === "file") opened = true; return orig.apply(this, arguments); };
        try { proto.click = wrapped; } catch (e) { orig = null; }
      }
      var present = function () { return layer.isConnected && m.menu.isConnected && m.menu.getClientRects().length > 0; };
      var done = false;
      var finish = function () {
        if (done) return;
        done = true;
        layer.classList.remove("__ih-ghost");
        doc.removeEventListener("click", onClick, true);
        if (orig && proto.click === wrapped) proto.click = orig;
      };
      tap(doc, m.item);
      if (!view) { finish(); return; }
      view.setTimeout(function () {
        if (opened || !present()) return;
        var up = m.item.parentElement;
        var next = up && up !== m.menu ? up.closest(MENU_ITEM) : null;
        if (!next || !m.menu.contains(next)) next = up && up !== doc.body ? up : null;
        if (next) { try { tap(doc, next); } catch (e) {} }
      }, 400);
      view.setTimeout(function () {
        if (!present()) return;
        // Still open (Instagram keeps it up behind the chooser): Escape, then
        // a tap outside it, while it is still invisible.
        try {
          ["keydown", "keyup"].forEach(function (t) {
            var ev = new view.KeyboardEvent(t, { key: "Escape", code: "Escape", keyCode: 27, which: 27, bubbles: true, cancelable: true });
            doc.dispatchEvent(ev);
            if (doc.body) doc.body.dispatchEvent(ev);
          });
          if (present() && doc.body) tap(doc, doc.body);
        } catch (e) {}
      }, 900);
      view.setTimeout(finish, GHOST_MS);
    }
    doc.__ihCreating = job;
    root.classList.add("__ih-creating");
    pickerOn(doc);
    if (view) view.__instahushCreateState = "pending";
    try { tap(doc, found[0]); } catch (e) { job.stop("missing"); return "missing"; }
    check();
    if (!job.done) {
      if (!view) { job.stop("nomenu"); return "clicked"; }
      // MutationObserver callbacks run before the next paint, so the menu is
      // found (and tapped) before it could ever be drawn.
      obs = new view.MutationObserver(check);
      obs.observe(root, { childList: true, subtree: true, characterData: true });
      poll = view.setInterval(check, 100);
      timer = view.setTimeout(function () { job.stop("nomenu"); }, CREATE_WAIT_MS);
    }
    return "clicked";
  }

  // ---- Shared: the app's "Posted" moment ----
  // After a story or post is shared, Instagram's page stays on its editor
  // with a small "Uploading..." then "Posted" bar (or a "Your post has been
  // shared." dialog). The app shows its own calm "Posted" screen and goes back
  // to the feed instead: hush.js tells it once per create flow,
  // { posted: "story" | "post" }.
  // Never a false alarm: only during a create flow (the app's Post / Story,
  // the photo picker for one, or Instagram's /create/ pages), for at most
  // POSTED_WINDOW_MS after it was last seen, never in a chat or the
  // Activity sheet, never from a post's caption, a link or a text box, and a
  // bare "Posted" / "Shared" only on the composer itself.
  // GUESS: Instagram's current English web wording.
  var POSTED_WINDOW_MS = 120000;
  var POSTED_KEY = "__ih_create";
  var POSTED_MAX_TEXT = 40;
  var POSTED_LONG = /^(your (story|post|reel) (was|has been) (shared|posted)|(post|story|reel) shared)\.?$/i;
  var POSTED_SHORT = /^(posted|shared)\.?$/i;
  var POSTED_UPLOADING = /^(uploading|sharing|posting)\s*(\.\.\.|\u2026)?$/i;
  var POSTED_FAILED = /^(upload failed|couldn'?t (upload|share|post)|could not (upload|share|post)|something went wrong|try again|retry)\b/i;
  var POSTED_COMPOSER = /^(add to (your )?story|share)$/i;
  var POSTED_START = /^\s*(upload|shar|post|your|add|could|something|try|retry|story|reel)/i;
  var POSTED_SKIP = "article, a[href]:not([href='#']), textarea, input, [contenteditable]:not([contenteditable='false']), [role='textbox'], .__ih-hidden, #__ih-empty, #__ih-endcard";
  var POSTED_NOTICE = "[role='dialog'], [role='alertdialog'], [role='alert'], [role='status'], [aria-live], header, [role='banner']";

  // The current create flow { t, kind, up, sent }, kept in sessionStorage so
  // a full page load in the middle of it keeps it.
  function createFlow(doc) {
    if (doc.__ihFlow !== undefined) return doc.__ihFlow;
    var f = null;
    try { f = JSON.parse(doc.defaultView.sessionStorage.getItem(POSTED_KEY) || "null"); } catch (e) {}
    doc.__ihFlow = f && typeof f.t === "number" ? f : null;
    return doc.__ihFlow;
  }
  function saveFlow(doc, f) {
    doc.__ihFlow = f;
    try {
      var ss = doc.defaultView.sessionStorage;
      if (f) ss.setItem(POSTED_KEY, JSON.stringify(f)); else ss.removeItem(POSTED_KEY);
    } catch (e) {}
  }
  function startCreateFlow(doc, kind) {
    saveFlow(doc, { t: Date.now(), kind: kind === "story" || kind === "post" ? kind : "", up: false, sent: false });
  }
  function postedVisible(doc, el) {
    var r = el.getBoundingClientRect();
    var view = doc.defaultView;
    if (!(r.width > 0 && r.height > 0) || r.bottom <= 0 || r.top >= view.innerHeight) return null;
    if (view.getComputedStyle(el).visibility === "hidden") return null;
    return r;
  }
  // Where a notice sits: a dialog, banner, toast or live region, a bar at the
  // top, something pinned (fixed or sticky), or the middle of the screen.
  function postedNoticePlace(doc, el, r) {
    if (el.closest(POSTED_NOTICE)) return true;
    var view = doc.defaultView, vh = view.innerHeight, vw = view.innerWidth;
    if (r.bottom <= Math.min(140, vh * 0.25)) return true;
    var cx = (r.left + r.right) / 2, cy = (r.top + r.bottom) / 2;
    if (Math.abs(cy - vh / 2) < vh * 0.2 && Math.abs(cx - vw / 2) < vw * 0.25) return true;
    for (var p = el; p && p !== doc.body; p = p.parentElement) {
      var pos = view.getComputedStyle(p).position;
      if (pos === "fixed" || pos === "sticky") return true;
    }
    return false;
  }
  function checkPosted(doc) {
    if (sheetMode(doc) || inChat(doc) || !doc.body || !doc.defaultView) return;
    var path = (doc.location && doc.location.pathname) || "/";
    var onCreate = /^\/create\//.test(path);
    var f = createFlow(doc);
    var now = Date.now();
    var entered = onCreate && doc.__ihWasCreate === false;
    doc.__ihWasCreate = onCreate;
    if (onCreate) {
      // Instagram's own create pages start a flow too (e.g. "Your story" in
      // the tray) and keep it going while you edit, however long that takes.
      // A page load that lands on the same composer after the message was
      // sent is not a new flow.
      if (!f || (f.sent && entered) || (!f.sent && now - f.t >= POSTED_WINDOW_MS)) {
        startCreateFlow(doc, /story/i.test(path) ? "story" : "");
        f = createFlow(doc);
      } else if (!f.sent && now - f.t > 1000) {
        f.t = now;
        saveFlow(doc, f);
      }
    }
    if (!f || f.sent || now - f.t >= POSTED_WINDOW_MS) return;

    var uploading = false, failed = false, composer = false, composerStory = false;
    var longHit = null, shortHit = null;
    var token = (doc.__ihPostedScan = (doc.__ihPostedScan || 0) + 1);
    var walker = doc.createTreeWalker(doc.body, 4 /* SHOW_TEXT */);
    var n, count = 0;
    while ((n = walker.nextNode()) && count++ < 4000) {
      var v = n.nodeValue;
      // Cheap first: only texts that start like one of the phrases.
      if (!v || v.length > 200 || !POSTED_START.test(v)) continue;
      var el = n.parentElement;
      if (!el || el.__ihPostedScan === token) continue;
      el.__ihPostedScan = token;
      var t = (el.textContent || "").replace(/\s+/g, " ").trim();
      if (!t || t.length > POSTED_MAX_TEXT) continue;
      var isUp = POSTED_UPLOADING.test(t), isFail = POSTED_FAILED.test(t);
      var isLong = POSTED_LONG.test(t), isShort = POSTED_SHORT.test(t), isComposer = POSTED_COMPOSER.test(t);
      if (!isUp && !isFail && !isLong && !isShort && !isComposer) continue;
      var r = postedVisible(doc, el);
      if (!r) continue;
      if (isComposer) {
        if (el.closest("button, [role='button'], a, [role='link']") && !el.closest("article")) {
          composer = true;
          if (/story/i.test(t)) composerStory = true;
        }
        continue;
      }
      if (el.closest(POSTED_SKIP)) continue;
      if (isUp) uploading = true;
      else if (isFail) failed = true;
      else if (postedNoticePlace(doc, el, r)) {
        if (isLong && !longHit) longHit = t;
        else if (isShort && !shortHit) shortHit = t;
      }
    }

    if (failed) {
      if (f.up) { f.up = false; saveFlow(doc, f); }
      return;
    }
    var success = !!longHit ||
      (!!shortHit && (onCreate || /\/stor(y|ies)\b/i.test(path) || composer || f.up ||
                      doc.documentElement.classList.contains("__ih-creating")));
    if (uploading && !success) {
      if (!f.up) { f.up = true; saveFlow(doc, f); }
      return;
    }
    // "Uploading..." went away and Instagram went back to the feed.
    if (!success && f.up && !uploading && (path === "/" || path === "")) success = true;
    if (!success) return;

    var kind = f.kind;
    if (!kind) {
      kind = /story/i.test(path) || /story/i.test(longHit || "") || composerStory ? "story" : "post";
    }
    f.sent = true;
    f.sentAt = now;
    saveFlow(doc, f);
    var view = doc.defaultView;
    view.__instahushPosted = kind;
    var h = view.webkit && view.webkit.messageHandlers && view.webkit.messageHandlers.hush;
    if (h) try { h.postMessage({ posted: kind }); } catch (e) {}
  }

  function markActiveTab(doc) {
    var old = doc.querySelectorAll(".__ih-tabbar");
    var bar = cachedTabBar(doc);
    for (var o = 0; o < old.length; o++) if (old[o] !== bar) old[o].classList.remove("__ih-tabbar");
    var oldBox = doc.querySelectorAll(".__ih-tabbox");
    var box = null;
    if (bar) {
      box = doc.__ihBox && doc.__ihBox.isConnected && doc.__ihBox.contains(bar) ? doc.__ihBox : tabBoxOf(doc, bar);
      doc.__ihBox = box;
    }
    for (var ob = 0; ob < oldBox.length; ob++) if (oldBox[ob] !== box) oldBox[ob].classList.remove("__ih-tabbox");
    if (box && !box.classList.contains("__ih-tabbox")) box.classList.add("__ih-tabbox");
    // The element just before the box (Instagram's room for its own bar).
    var prev = box ? box.previousElementSibling : null;
    var oldPrev = doc.querySelectorAll(".__ih-tabprev");
    for (var op = 0; op < oldPrev.length; op++) if (oldPrev[op] !== prev) oldPrev[op].classList.remove("__ih-tabprev");
    if (prev && !prev.classList.contains("__ih-tabprev")) prev.classList.add("__ih-tabprev");
    if (!bar) return;
    bar.classList.add("__ih-tabbar");
    var here = firstSegment(doc.location ? doc.location.pathname : "");
    var links = bar.querySelectorAll("a[href]");
    for (var i = 0; i < links.length; i++) {
      var there;
      try {
        var u = new URL(links[i].getAttribute("href"), "https://www.instagram.com/");
        var next = u.searchParams.get("next");
        there = firstSegment(next && /^\//.test(next) ? next : u.pathname);
      } catch (e) { continue; }
      var on = there === here;
      if (links[i].classList.contains("__ih-active") !== on) links[i].classList.toggle("__ih-active", on);
    }
  }

  // Tell the app whether you're logged in and where your profile is, so it can
  // show its own tab bar. Sent only when something changes.
  var NOT_PROFILE = /^(|direct|explore|reels|reel|create|notifications|accounts|stories|p)$/;
  function pageState(doc) {
    var bar = doc.querySelector(".__ih-tabbar");
    var loggedOut = !!doc.querySelector(SIGNED_OUT_LINK) ||
      (!bar && (signedOutLanding(doc) || !!appSheetText(doc) || signInForm(doc)));
    var profile = "";
    if (bar) {
      var links = bar.querySelectorAll("a[href]");
      for (var i = 0; i < links.length; i++) {
        var h = links[i].getAttribute("href") || "";
        if (/^\/[^\/?#]+\/?$/.test(h) && !NOT_PROFILE.test(firstSegment(h))) profile = h;
      }
    }
    // A way in is showing: the app never reloads over it (resetForSignOut).
    var signIn = loggedOut && !bar && (signInForm(doc) || signingIn(doc) || signedOutLanding(doc) ||
      /^\/accounts\/(?:login|onetap)(?:\/|$)/i.test((doc.location && doc.location.pathname) || ""));
    return { loggedIn: !loggedOut && !!bar, loggedOut: loggedOut, signIn: signIn, profile: profile };
  }
  var SIGNED_OUT_LINK = 'a[href*="/accounts/login"], a[href*="/accounts/emailsignup"], a[href*="/accounts/signup"], input[name="password"]';
  // Signed out, a profile (tony's phone, 18 Dec: /tonybxy/) sits under
  // Instagram's sheet "See full profile in the app / Use the app to see more
  // about tonybxy. / Open Instagram / Sign up". Its title or line, or null.
  var APP_SHEET = /^(?:see (?:the )?full (?:profile|post|photo|video) (?:in|on) (?:the )?(?:instagram )?app|use the (?:instagram )?app to see more\b.{0,60})$/;
  function appSheetText(doc) {
    var els = doc.querySelectorAll("h1, h2, h3, span, div, p");
    for (var i = 0; i < els.length && i < 1500; i++) {
      var e = els[i];
      if (e.children.length > 3) continue;
      var t = normText(e);
      if (t.length < 20 || t.length > 90) continue;
      if (APP_SHEET.test(t) && !e.closest("article, .__ih-tabbar")) return e;
    }
    return null;
  }
  // Instagram's signed-out welcome page ("Open Instagram", "Log In or Sign
  // Up") has no login link or form: its Log In and Sign Up are buttons.
  // Its saved-profile chooser after logging out (tony's phone, 18 Dec:
  // photo, "tonybxy", "Continue", "Use another profile", "Create new
  // account", "Meta") has none either, nor does Meta's "Log in to your Meta
  // Account" password page until its form is drawn.
  var SIGNED_OUT_TITLE = /^(?:log in to your meta account|log in to instagram|log into instagram)$/;
  function signedOutLanding(doc) {
    var els = doc.querySelectorAll("button, [role='button'], a, span, div[dir], h1, h2, h3");
    var login = false, signup = false, other = false, create = false;
    for (var i = 0; i < els.length && i < 600; i++) {
      if (els[i].children.length > 2) continue;
      var t = (els[i].textContent || "").trim().toLowerCase().replace(/\s+/g, " ");
      if (t.length > 30) continue;
      if (SIGNED_OUT_TITLE.test(t)) return true;
      if (t.length > 20) continue;
      if (t === "log in" || t === "log into instagram") login = true;
      else if (t === "sign up") signup = true;
      else if (t === "use another profile" || t === "use another account" || t === "switch accounts") other = true;
      else if (t === "create new account") create = true;
      if ((login && signup) || (other && create)) return true;
    }
    return false;
  }
  // A password box is a sign-in form, except on pages you use signed in
  // (change password, account settings).
  var SIGNIN_FORM = "input[type='password'], input[autocomplete='current-password']";
  var SIGNED_IN_FORMS = /^\/accounts\/(?!login|onetap|signup|emailsignup|password\/reset)/i;
  function signInForm(doc) {
    var path = (doc.location && doc.location.pathname) || "/";
    return !SIGNED_IN_FORMS.test(path) && !!doc.querySelector(SIGNIN_FORM);
  }
  // Logged in last time (this tab's session, or the app's hint): while a page
  // is still loading its header can arrive before the tab bar that proves
  // you're logged in, so keep the logged-in look (Instagram's header row
  // hidden under the Hush bar) until the page says otherwise, or until a
  // moment after it has loaded (doc.__ihStickyIn, see install). No flash.
  var IN_KEY = "__ih_in";
  var rememberedIn = null;
  function readRememberedIn(win) {
    if (win.__instahushLoggedIn === true) return true;
    try { return win.sessionStorage.getItem(IN_KEY) === "1"; } catch (e) { return false; }
  }
  function rememberIn(win, on) {
    if (rememberedIn === on) return;
    rememberedIn = on;
    try { win.sessionStorage.setItem(IN_KEY, on ? "1" : "0"); } catch (e) {}
  }
  // pageState once per scan (several steps ask). Outside a scan (a timer),
  // worked out afresh.
  function scanPageState(doc) {
    var c = doc.__ihPageState;
    if (scanning && c && c.id === scanId) return c.st;
    var st = pageState(doc);
    doc.__ihPageState = scanning ? { id: scanId, st: st } : null;
    return st;
  }
  function reportState(doc) {
    var st = scanPageState(doc);
    var view0 = doc.defaultView;
    if (view0 && st.loggedIn) rememberIn(view0, true);
    else if (view0 && st.loggedOut) rememberIn(view0, false);
    var on = st.loggedIn || !!(view0 && view0.__instahushPreview) ||
      (!st.loggedOut && rememberedIn === true && !!doc.__ihStickyIn);
    doc.documentElement.classList.toggle("__ih-in", on);
    var key = st.loggedIn + "|" + st.loggedOut + "|" + st.signIn + "|" + st.profile;
    if (doc.__ihState === key) return;
    doc.__ihState = key;
    var view = doc.defaultView;
    var h = view && view.webkit && view.webkit.messageHandlers && view.webkit.messageHandlers.hush;
    if (h) try { h.postMessage(st); } catch (e) {}
  }

  // Signed out on a page with no way to sign in (a profile, post or chat
  // under Instagram's "See full profile in the app" sheet, tony's phone 18
  // Dec): the sheet is hidden and the page goes to the login form, once.
  // Never on the login, sign-up, password or challenge pages, the welcome
  // page ("/"), or while a login form is showing.
  // A sessionStorage note stops a loop if Instagram sends us back.
  var SIGNIN_KEY = "__ih_signin";
  var SIGNIN_URL = "/accounts/login/?next=%2F";
  var SIGNIN_AGAIN = 10000; // ms before the same tab may be sent there again
  var SIGNIN_FREE = /^\/(?:accounts|challenge|privacy|legal|about)(?:\/|$)/i;
  // The sheet's whole overlay (backdrop and all): the outermost pinned box
  // around its text that holds none of the page itself.
  function appSheetBox(doc, el) {
    var view = doc.defaultView;
    var box = null;
    for (var p = el; p && p !== doc.body && p !== doc.documentElement; p = p.parentElement) {
      if (p.querySelector("main, [role='main'], article, .__ih-tabbar")) break;
      var pos = view && view.getComputedStyle ? view.getComputedStyle(p).position : "";
      if (pos === "fixed" || p.matches("[role='dialog'], [aria-modal='true'], dialog")) box = p;
    }
    return box;
  }
  function signingIn(doc) {
    return !!doc.querySelector("input[type='password'], input[name='password'], input[name='username'], input[autocomplete='current-password']");
  }
  function handleSignedOut(doc, s) {
    var root = doc.documentElement;
    // Signed in (our tab state) never: a bio or caption saying "log in" is no sign.
    if (root.classList.contains("__ih-in")) return;
    var st = scanPageState(doc);
    if (!st.loggedOut) return;
    var sheetEl = appSheetText(doc);
    if (sheetEl) {
      var box = appSheetBox(doc, sheetEl);
      if (box) hide(box);
    }
    var win = doc.defaultView;
    if (!s.nativeTabs || s.sheet || !win || win.__instahushPreview || doc.__ihSigninSent) return;
    if (doc.readyState === "loading") return;
    var path = (doc.location && doc.location.pathname) || "/";
    if (SIGNIN_FREE.test(path) || signingIn(doc) || signInForm(doc)) return;
    // Only the app sheet's dead end goes to the login form. Any other
    // signed-out page (the welcome page, the "Continue" chooser, Meta's
    // password page, a step while signing in) is a way in or on its way
    // somewhere: sending it to the login form could undo a sign-in (tony's
    // phone, 18 Dec: signed in, then back on the login screen).
    if (!sheetEl) return;
    var now = Date.now();
    try {
      var last = JSON.parse(win.sessionStorage.getItem(SIGNIN_KEY) || "null");
      if (last && typeof last.t === "number" && now - last.t >= 0 && now - last.t < SIGNIN_AGAIN) return;
      win.sessionStorage.setItem(SIGNIN_KEY, JSON.stringify({ t: now, from: path }));
    } catch (e) { return; } // no note, no way to stop a loop: stay
    doc.__ihSigninSent = true;
    doc.location.replace(SIGNIN_URL);
  }

  // Ready: the page shows real content, not Instagram's own splash (a lone
  // big logo with "from Meta") or its grey skeleton. Said once per document to
  // the app ({ready: true}), which keeps its moon up until then, and as the
  // class __ih-ready. The splash is hidden (visibility) whenever it is seen,
  // so it never shows even if the app's moon is gone.
  var READY_BARS = ".__ih-tabbar, .__ih-tabbox, .__ih-igheader, .__ih-sheetback, .__ih-hidden";
  var SPLASH_BREAK = "article, main, [role='main'], a[href], input, textarea, button, [role='button'], [role='tablist'], .__ih-tabbar, #__ih-empty";
  function splashBox(doc, el) {
    var box = el;
    for (var p = el.parentElement; p && p !== doc.body && p !== doc.documentElement; p = p.parentElement) {
      if (p.querySelector(SPLASH_BREAK)) break;
      box = p;
    }
    return box;
  }
  // The "from Meta" line of Instagram's splash, or null.
  function fromMetaEl(doc) {
    var els = doc.querySelectorAll("span, div, p");
    for (var i = 0; i < els.length && i < 600; i++) {
      var e = els[i];
      if (e.children.length > 2) continue;
      var t = normText(e);
      if (t.length > 12) continue;
      if (t === "from meta") return e;
      if (t === "from" && e.parentElement && e.parentElement.querySelector("[aria-label='Meta'], [alt='Meta']")) return e;
    }
    return null;
  }
  // A big Instagram logo (the splash's), or null.
  function bigLogoEl(doc) {
    var els = doc.querySelectorAll("svg[aria-label='Instagram'], img[aria-label='Instagram'], img[alt='Instagram']");
    for (var i = 0; i < els.length; i++) {
      var r = els[i].getBoundingClientRect();
      if (r.width >= 60 && r.height >= 60 && !els[i].closest(READY_BARS)) return els[i];
    }
    return null;
  }
  // Real things on the page: a post, a row with a link, a picture, a box to type in.
  function realContent(doc) {
    var arts = doc.querySelectorAll("article");
    for (var a = 0; a < arts.length; a++) if (!arts[a].classList.contains("__ih-hidden")) return true;
    if (doc.getElementById("__ih-empty")) return true;
    // On the feed only a post (or the caught-up card) counts: the stories
    // tray comes first, and the posts are still grey boxes then.
    if (isFeedPage(doc)) return false;
    // Followers, Following, Likes: the search box and heading come first, the
    // people only later (tony's recording, 19 Dec).
    if (onListPage(doc)) return listReady(doc);
    var els = doc.querySelectorAll("a[href], img, video, textarea, input:not([type='hidden'])");
    for (var i = 0; i < els.length && i < 300; i++) {
      var e = els[i];
      if (e.closest(READY_BARS)) continue;
      var r = e.getBoundingClientRect();
      if (!(r.width > 0 && r.height > 0)) continue;
      var tag = e.tagName;
      if (tag === "A") {
        if (r.height >= 20 && (normText(e).length >= 2 || e.querySelector("img"))) return true;
      } else if (tag === "IMG" || tag === "VIDEO") {
        if (r.width >= 40 && r.height >= 40 && !/^instagram$/i.test(e.getAttribute("aria-label") || e.getAttribute("alt") || "")) return true;
      } else return true;
    }
    var m = doc.querySelector("main, [role='main']");
    return !!(m && normText(m).length >= 30);
  }
  // An account list: Followers, Following or a post's Likes, in the app's
  // list sheet or in a tab.
  function onListPage(doc) {
    var view = doc.defaultView;
    if (view && sheetKind(view) === "list") return true;
    return isListPath((doc.location && doc.location.pathname) || "");
  }
  // Pages where Instagram's grey placeholder rows are hidden (see markSkeletons).
  function skeletonPage(doc) {
    var view = doc.defaultView;
    return onListPage(doc) || !!(view && sheetKind(view) === "activity") || skeletonWaitPage(doc);
  }
  // The Messages inbox and a profile: their grey placeholder shows while they
  // load, so `ready` also waits (a moment) for it to go (see waitingForPictures).
  // Not the account lists: there a few grey rows can stay stuck under a short list.
  var PROFILE_TAB = /^\/[\w.]+\/(reels|tagged)\/?$/;
  function skeletonWaitPage(doc) {
    if (sheetMode(doc)) return false;
    var p = (doc.location && doc.location.pathname) || "";
    if (/^\/direct\/inbox(\/|$)/.test(p)) return true;
    return (profilePath(p) || PROFILE_TAB.test(p)) && !LIST_RESERVED.test(p.split("/")[1] || "");
  }
  // Not a person row: the page heading, its Followers | Following tabs, our bars.
  var LIST_CHROME = READY_BARS + ", header, [role='tablist'], [role='tab'], .__ih-skel";
  // "No followers", "You'll see all the people who follow you here", ...
  var LIST_EMPTY = /\bno (followers|following|one|users|likes|results|people)\b|people who (follow|you follow)|you[\u2019']ll see|you will see|when (someone|people)|hasn[\u2019']t liked|isn[\u2019']t following|not following anyone|has no followers|no one has liked|nothing (to see|here)/;
  var LIST_EMPTY_MS = 1500;
  // A profile path: "/name/" (also a full instagram.com link), not a list or a post.
  function profilePath(href) {
    var parts = String(href || "").replace(/^https?:\/\/[^\/]+/i, "").split(/[?#]/)[0].split("/").filter(Boolean);
    return parts.length === 1 && !LIST_RESERVED.test(parts[0]) && /^[\w.]+$/.test(parts[0]);
  }
  // At least one real person in the list: a link to someone's profile with
  // their name, or a round picture next to some text. The search box, the
  // heading and grey placeholder rows never count.
  function listRowShown(doc) {
    var els = doc.querySelectorAll("a[href], img");
    for (var i = 0; i < els.length && i < 300; i++) {
      var e = els[i];
      if (e.closest(LIST_CHROME)) continue;
      var r = e.getBoundingClientRect();
      if (!(r.width > 0 && r.height > 0)) continue;
      if (e.tagName === "A") {
        if (profilePath(e.getAttribute("href")) && normText(e).length >= 2) return true;
        continue;
      }
      if (r.width < 40 || r.height < 40 || /^instagram$/i.test(e.getAttribute("alt") || e.getAttribute("aria-label") || "")) continue;
      // Text in the same row: a few levels up, still row-sized.
      for (var p = e.parentElement, n = 0; p && p !== doc.body && n < 5; p = p.parentElement, n++) {
        if (p.getBoundingClientRect().height > 160) break;
        if (normText(p).length >= 2) return true;
      }
    }
    return false;
  }
  // The list page's text, less its heading and tabs.
  function listPageText(doc) {
    var m = doc.querySelector("main, [role='main']") || doc.body;
    if (!m) return "";
    var t = normText(m);
    var chrome = m.querySelectorAll("header, [role='tablist']");
    for (var i = 0; i < chrome.length && i < 20; i++) {
      var c = normText(chrome[i]);
      if (c) t = t.replace(c, "");
    }
    return t.replace(/\s+/g, " ").trim();
  }
  function listReady(doc) {
    if (listRowShown(doc)) return true;
    var text = listPageText(doc);
    // Instagram says the list is empty.
    if (LIST_EMPTY.test(text)) return true;
    // Some other message with no rows: fine after a short wait, unless grey
    // placeholder rows are still there (the list is still on its way).
    var now = Date.now();
    if (!doc.__ihListSince) doc.__ihListSince = now;
    if (text.length < 30 || doc.querySelector(".__ih-skel")) return false;
    var wait = LIST_EMPTY_MS - (now - doc.__ihListSince);
    if (wait <= 0) return true;
    var view = doc.defaultView;
    if (view && !doc.__ihListTimer) {
      doc.__ihListTimer = view.setTimeout(function () {
        doc.__ihListTimer = 0;
        safe(function () { reportReady(doc); });
      }, wait + 20);
    }
    return false;
  }

  // Instagram's grey placeholder rows (a grey circle and two grey bars, no
  // text) on account lists: shown while the list loads, and a few stay stuck
  // under a short list. Marked __ih-skel and made invisible. Visibility, not
  // display:none: Instagram may load the next part of a long list when its
  // placeholder scrolls into view, so it keeps its place.
  // A row is never marked if it holds anything real, and loses the mark as
  // soon as something real shows up in it.
  var SKEL_CONTENT = "a, img, video, picture, canvas, iframe, svg, input, textarea, select, button, label, " +
    "[role='button'], [role='link'], [role='img'], [role='checkbox'], [contenteditable], [aria-label], " +
    READY_BARS + ", [id^='__ih'], .__ih-empty, .__ih-endcard";
  var SKEL_ROW_MAX = 120;
  var SKEL_ROW_SHAPES = 4;
  function skelFree(el) {
    return !normText(el) && !el.matches(SKEL_CONTENT) && !el.querySelector(SKEL_CONTENT);
  }
  // An empty, row-sized box with a fill colour (or a shimmer gradient).
  function greyBox(view, el) {
    var r = el.getBoundingClientRect();
    if (r.width < 6 || r.height < 6 || r.height > SKEL_ROW_MAX) return false;
    var cs = view.getComputedStyle(el);
    var bg = cs.backgroundColor || "";
    var filled = bg && bg !== "transparent" && !/^rgba\(.*,\s*0\)$/.test(bg);
    return filled || /gradient\(/.test(cs.backgroundImage || "");
  }
  function markSkeletons(doc) {
    var old = doc.querySelectorAll(".__ih-skel");
    var on = skeletonPage(doc);
    // Something real came in (or we left the list): show it again.
    for (var o = 0; o < old.length; o++) if (!on || !skelFree(old[o])) old[o].classList.remove("__ih-skel");
    if (!on || !doc.body) return;
    var view = doc.defaultView;
    if (!view || !view.getComputedStyle) return;
    var leaves = doc.body.querySelectorAll("div:empty, span:empty, i:empty");
    var greys = [];
    for (var i = 0; i < leaves.length && i < 300; i++) {
      var e = leaves[i];
      if (e.closest(".__ih-skel, " + READY_BARS + ", [id^='__ih']")) continue;
      if (greyBox(view, e)) greys.push(e);
      if (greys.length >= 150) break;
    }
    var rows = [];
    for (var g = 0; g < greys.length; g++) {
      // Climb to the placeholder row: still nothing real in it, still row-sized.
      // One row holds a few grey shapes; more means the box around several rows.
      var row = null, count = 0;
      for (var p = greys[g].parentElement, n = 0; p && p !== doc.body && n < 6; p = p.parentElement, n++) {
        if (!skelFree(p) || p.getBoundingClientRect().height > SKEL_ROW_MAX) break;
        var c = 0;
        for (var k = 0; k < greys.length && c <= SKEL_ROW_SHAPES; k++) if (p.contains(greys[k])) c++;
        if (c > SKEL_ROW_SHAPES) break;
        row = p;
        count = c;
      }
      // A placeholder row is at least two grey shapes (circle and bars), never
      // a lone divider or a coloured dot.
      if (row && count >= 2 && rows.indexOf(row) === -1) rows.push(row);
    }
    for (var w = 0; w < rows.length; w++) rows[w].classList.add("__ih-skel");
  }

  // Marks (and so hides) the splash if it is showing; true then.
  // real: a function (worked out only if needed).
  function markSplash(doc, real, signedOut) {
    var old = doc.querySelectorAll(".__ih-splash");
    var boxes = [];
    // (The signed-out pages end with a "from Meta" footer: not a splash.)
    if (!signedOut && !doc.querySelector("article") && !doc.getElementById("__ih-empty")) {
      // Hidden, the logo measures 0: keep hiding it while nothing real is there.
      if (!real()) for (var k = 0; k < old.length; k++) if (old[k].isConnected) boxes.push(old[k]);
      var from = fromMetaEl(doc);
      var logo = bigLogoEl(doc);
      // A lone big logo alone is the splash only while nothing real is there
      // (the signed-out page has a big logo too).
      var fb = from && splashBox(doc, from);
      if (fb && boxes.indexOf(fb) === -1) boxes.push(fb);
      var lb = logo && (from || !real()) && splashBox(doc, logo);
      if (lb && boxes.indexOf(lb) === -1) boxes.push(lb);
    }
    for (var o = 0; o < old.length; o++) if (boxes.indexOf(old[o]) === -1) old[o].classList.remove("__ih-splash");
    for (var b = 0; b < boxes.length; b++) if (!boxes[b].classList.contains("__ih-splash")) boxes[b].classList.add("__ih-splash");
    return boxes.length > 0;
  }
  function reportReady(doc) {
    var ready = !!doc.__ihReady;
    // Ready already, no splash marked and a post (or the card) up: nothing
    // left to look for (markSplash would find nothing either).
    if (ready && !doc.querySelector(".__ih-splash") &&
        (doc.querySelector("article") || doc.getElementById("__ih-empty"))) return;
    var state = scanPageState(doc);
    var isReal;
    var real = function () {
      if (isReal === undefined) isReal = state.loggedOut || realContent(doc);
      return isReal;
    };
    if (!ready) real();
    var splash = markSplash(doc, real, state.loggedOut);
    if (ready || splash || !real()) return;
    if (!state.loggedOut && waitingForPictures(doc)) return;
    doc.__ihReady = true;
    doc.documentElement.classList.add("__ih-ready");
    var view = doc.defaultView;
    var h = view && view.webkit && view.webkit.messageHandlers && view.webkit.messageHandlers.hush;
    if (h) try { h.postMessage({ ready: true }); } catch (e) {}
    // Pictures still on their way now fade in when they arrive.
    safe(function () { markLateImages(doc); });
  }

  // Real content is there, but its first screen of pictures (a post's photo,
  // the avatars in the inbox) is still loading, or the grey placeholder of the
  // inbox or a profile is still up: the app keeps its moon a moment longer, so
  // the page shows once and whole instead of piece by piece (tony's
  // recording, 19 Dec). Never longer than READY_PICTURES_MS after the content
  // came in: a slow picture then fades in on its own (see markLateImages).
  var READY_PICTURES_MS = 2000;
  // Too small to notice popping in (an icon, a verified badge).
  var PICTURE_MIN = 16;
  // Hush's own things.
  var OWN = READY_BARS + ", [id^='__ih'], .__ih-endcard, .__ih-empty";
  function waitingForPictures(doc) {
    var view = doc.defaultView;
    if (!view) return false;
    var now = Date.now();
    if (!doc.__ihRealSince) doc.__ihRealSince = now;
    var left = READY_PICTURES_MS - (now - doc.__ihRealSince);
    if (left <= 0 || !(picturePending(doc) || skeletonShown(doc) || greyBoxShown(doc))) return false;
    // Look again when the time is up (a picture's load also looks again).
    if (!doc.__ihPicTimer) {
      doc.__ihPicTimer = view.setTimeout(function () {
        doc.__ihPicTimer = 0;
        safe(function () { reportReady(doc); });
      }, left + 20);
    }
    return true;
  }
  // On the first screen: at least partly inside the window, big enough to see.
  function onFirstScreen(view, r) {
    var vw = view.innerWidth || 0, vh = view.innerHeight || 0;
    return r.width >= PICTURE_MIN && r.height >= PICTURE_MIN &&
      r.bottom > 0 && r.right > 0 && r.top < vh && r.left < vw;
  }
  // A picture that has neither loaded nor failed yet. One with no source at
  // all counts too: Instagram lays out an empty <img> first and gives it its
  // source a moment later (tony's phone, build .27: the post photo and the
  // avatars still popped in, because a picture with no source is "complete").
  function imgLoading(img) {
    if (img.__ihFailed) return false;
    if (!(img.getAttribute("src") || img.getAttribute("srcset") || img.currentSrc)) return true;
    return !img.complete || img.naturalWidth === 0;
  }
  function picturePending(doc) {
    var view = doc.defaultView;
    var imgs = doc.getElementsByTagName("img");
    for (var i = 0; i < imgs.length && i < 300; i++) {
      var img = imgs[i];
      if (!imgLoading(img) || img.closest(OWN)) continue;
      if (onFirstScreen(view, img.getBoundingClientRect())) return true;
    }
    return false;
  }
  // An empty grey box on the first screen: Instagram's stand-in for a photo
  // or an avatar that isn't there yet, or one of its placeholder rows (tony's
  // phone, build .27: the feed showed a grey photo box and the inbox its grey
  // rows as the moon lifted). A box with nothing inside, at least 24px each
  // way, filled with a colour other than the page's. Hush's own things and
  // hidden placeholder rows don't count. Only ever delays the moon (by at
  // most READY_PICTURES_MS), never hides anything.
  var GREY_MIN = 24;
  // The box found last time is looked at first: while the moon waits, every
  // scan would otherwise style and measure hundreds of boxes to find it again.
  function greyBoxShown(doc) {
    var view = doc.defaultView;
    if (!view || !view.getComputedStyle) return false;
    var page = "";
    try { page = view.getComputedStyle(doc.body).backgroundColor; } catch (e) {}
    var last = doc.__ihGreyBox;
    if (last && last.isConnected && isGreyBox(view, page, last)) return true;
    doc.__ihGreyBox = null;
    var els = doc.querySelectorAll("div, span");
    var looked = 0;
    for (var i = 0; i < els.length && i < 3000 && looked < 300; i++) {
      var el = els[i];
      if (el.firstElementChild || (el.textContent || "").trim()) continue;
      looked++;
      if (isGreyBox(view, page, el)) { doc.__ihGreyBox = el; return true; }
    }
    return false;
  }
  function isGreyBox(view, page, el) {
    if (el.firstElementChild || (el.textContent || "").trim()) return false;
    var r = el.getBoundingClientRect();
    if (r.width < GREY_MIN || r.height < GREY_MIN) return false;
    if (!onFirstScreen(view, r)) return false;
    var cs = view.getComputedStyle(el);
    var bg = cs.backgroundColor || "";
    var img = cs.backgroundImage || "";
    var filled = (bg && bg !== page && !/^(transparent|rgba\([^)]*,\s*0\))$/.test(bg)) || /gradient/.test(img);
    if (!filled || /url\(/.test(img)) return false;
    if (cs.visibility === "hidden" || cs.opacity === "0") return false;
    if (el.closest(OWN) || el.closest(".__ih-skel, .__ih-hidden, .__ih-splash")) return false;
    return true;
  }
  // A grey placeholder row (hidden, see markSkeletons) on the first screen of
  // the inbox or a profile: the real rows are still on their way.
  function skeletonShown(doc) {
    if (!skeletonWaitPage(doc)) return false;
    var view = doc.defaultView;
    var rows = doc.querySelectorAll(".__ih-skel");
    for (var i = 0; i < rows.length && i < 300; i++) {
      if (onFirstScreen(view, rows[i].getBoundingClientRect())) return true;
    }
    return false;
  }

  // Pictures that are still loading once the page is shown: invisible
  // (__ih-imgwait) until they have loaded, then a short fade (__ih-imgin)
  // instead of popping in. A picture is never left invisible: a failed one
  // shows at once, and one still loading after IMG_WAIT_MAX shows anyway.
  // Only pictures on or near the screen (further ones load before you scroll
  // to them), never one already loaded, never Hush's own. Off with Reduce Motion.
  var IMG_WAIT_MAX = 4000;
  var IMG_FADE_MS = 200;
  function reduceMotion(view) {
    try { return !!(view.matchMedia && view.matchMedia("(prefers-reduced-motion: reduce)").matches); } catch (e) { return false; }
  }
  function markLateImages(doc) {
    if (!doc.__ihReady) return;
    var view = doc.defaultView;
    if (!view || reduceMotion(view)) return;
    var vh = view.innerHeight || 0;
    var imgs = doc.getElementsByTagName("img");
    var now = Date.now();
    var marked = 0;
    for (var i = 0; i < imgs.length && i < 300; i++) {
      var img = imgs[i];
      // Looked at once only: a picture that changes its source later is never hidden again.
      if (img.__ihSeen) continue;
      if (!imgLoading(img)) { img.__ihSeen = true; continue; }
      if (img.closest(OWN)) { img.__ihSeen = true; continue; }
      var r = img.getBoundingClientRect();
      if (!(r.width > 0 && r.height > 0)) continue; // not laid out yet: next time
      if (r.top > vh * 2 || r.bottom < -vh) continue; // far away: it loads before it is seen
      img.__ihSeen = true;
      img.__ihWaitAt = now;
      img.classList.add("__ih-imgwait");
      marked++;
    }
    if (marked && !doc.__ihImgSweep) {
      doc.__ihImgSweep = view.setTimeout(function () { sweepImgWait(doc); }, IMG_WAIT_MAX + 20);
    }
  }
  // Still loading after IMG_WAIT_MAX: shown anyway.
  function sweepImgWait(doc) {
    doc.__ihImgSweep = 0;
    var view = doc.defaultView;
    var waiting = doc.querySelectorAll("img.__ih-imgwait");
    var now = Date.now();
    var soonest = 0;
    for (var i = 0; i < waiting.length && i < 300; i++) {
      var left = IMG_WAIT_MAX - (now - (waiting[i].__ihWaitAt || 0));
      if (left <= 0) waiting[i].classList.remove("__ih-imgwait");
      else if (!soonest || left < soonest) soonest = left;
    }
    if ((soonest || waiting.length > 300) && view) {
      doc.__ihImgSweep = view.setTimeout(function () { sweepImgWait(doc); }, (soonest || 100) + 20);
    }
  }
  // One listener (capture: load and error don't bubble) for every picture.
  function onPictureEvent(doc, e) {
    var img = e.target;
    if (!img || img.tagName !== "IMG") return;
    if (e.type === "error") img.__ihFailed = true;
    if (img.classList.contains("__ih-imgwait")) {
      img.classList.remove("__ih-imgwait");
      if (e.type === "load" && !reduceMotion(doc.defaultView)) {
        img.classList.add("__ih-imgin");
        // The fade's transition goes once done, so it never slows Instagram's own.
        doc.defaultView.setTimeout(function () { img.classList.remove("__ih-imgin"); }, IMG_FADE_MS + 100);
      }
    }
    // Still behind the moon: maybe that was the last picture it waited for.
    if (!doc.__ihReady && doc.__ihRealSince) reportReady(doc);
  }

  function updateEndCard(doc, s, limitHit, articles) {
    var card = doc.getElementById("__ih-endcard");
    if (!limitHit || sheetMode(doc)) {
      if (card) card.parentNode.removeChild(card);
      return;
    }
    if (!card) {
      card = doc.createElement("div");
      card.id = "__ih-endcard";
      card.className = "__ih-endcard";
      card.innerHTML = "<b>You're all caught up</b>That's " + s.feedLimit + " posts. Time to do something else.";
    }
    // Place it right after the last visible article.
    var last = null;
    for (var i = 0; i < articles.length; i++) if (!articles[i].classList.contains("__ih-hidden")) last = articles[i];
    if (last && last.parentNode && card.previousSibling !== last) {
      last.parentNode.insertBefore(card, last.nextSibling);
    }
  }

  // Set by the app's prelude for its Activity sheet: window.__instahushSheet = "activity".
  function sheetKind(win) {
    var k = win.__instahushSheet;
    return typeof k === "string" && k ? k : "";
  }

  function onInstagram(win) {
    var host = String((win.location && win.location.hostname) || "").toLowerCase();
    return host === "instagram.com" || /\.instagram\.com$/.test(host);
  }

  function install(win) {
    // Only ever on Instagram (the app's web view can open other sites).
    if (!onInstagram(win)) return;
    // Injected twice (e.g. a reload race)? Re-apply settings instead of stacking hooks.
    if (typeof win.__instahushApply === "function") {
      if (typeof win.__instahushSetRules === "function") win.__instahushSetRules(win.__instahushRules);
      win.__instahushApply(win.__instahush);
      return;
    }
    var doc = win.document;
    // Some engines run document-start scripts before <html> exists. Wait for it.
    if (!doc.documentElement) {
      new win.MutationObserver(function (m, obs) {
        if (doc.documentElement) { obs.disconnect(); install(win); }
      }).observe(doc, { childList: true });
      return;
    }
    var s = merge(win.__instahush);
    s.nativeTabs = !!win.__instahushNative;
    s.sheet = sheetKind(win);
    curSettings = s;
    setRules(win.__instahushRules, doc);
    var styleEl = null;
    var scheduled = false;

    // Page classes the CSS keys on (a story you opened, a chat). Set before the
    // CSS goes in, so a chat is never touched, even for a frame.
    function markPage() {
      var p = win.location.pathname || "";
      doc.documentElement.classList.toggle("__ih-viewing-story", /^\/stories\//.test(p));
      // In a chat, whatever friends send stays (see fixSharedReelLinks).
      doc.documentElement.classList.toggle("__ih-chat", /^\/direct\//.test(p));
      // The app's Activity sheet (the heart) has its own bar and is never a feed.
      doc.documentElement.classList.toggle("__ih-sheet", !!s.sheet);
    }

    function ensureStyle() {
      if (!styleEl) styleEl = doc.getElementById("__ih-style");
      if (!styleEl) {
        styleEl = doc.createElement("style");
        styleEl.id = "__ih-style";
      }
      // Rewriting the same CSS still makes the page restyle: only write changes.
      var css = buildCSS(s);
      if (styleEl.__ihCSS !== css) {
        styleEl.textContent = css;
        styleEl.__ihCSS = css;
      }
      // At document start there is often no <head> yet: the style goes straight
      // into <html> (it applies there just the same), and moves into <head> once
      // that exists, so the page's own code never trips over it.
      if (!styleEl.parentNode) (doc.head || doc.documentElement).appendChild(styleEl);
      else if (doc.head && styleEl.parentNode === doc.documentElement) doc.head.appendChild(styleEl);
    }

    // First thing, synchronously: the hide CSS is in the page before Instagram
    // has drawn anything, so Reels, Explore and suggestions never flash.
    markPage();
    rememberedIn = readRememberedIn(win);
    if (s.nativeTabs && rememberedIn) {
      doc.__ihStickyIn = true;
      doc.documentElement.classList.add("__ih-in");
    }
    ensureStyle();
    setupPicker(win, doc);

    function goHomeIfBlocked() {
      if (shouldBlockPath(win.location.pathname, s)) {
        win.location.replace("/");
        return true;
      }
      return false;
    }

    // A single reel (e.g. sent in DMs) plays once, then takes you back to where you
    // came from. Swiping toward the next reel also takes you back.
    function onSingleReel() {
      return !!win.location && /^\/reel\//.test(win.location.pathname || "");
    }
    function leaveSingleReel() {
      if (win.history.length > 1) win.history.back();
      else win.location.replace("/direct/inbox/");
    }
    function playReelOnce() {
      if (!onSingleReel()) return;
      var vids = doc.querySelectorAll("video");
      for (var i = 0; i < vids.length; i++) {
        var v = vids[i];
        v.loop = false;
        v.removeAttribute("loop");
        if (!v.__ihEnded) {
          v.__ihEnded = true;
          v.addEventListener("ended", function () { if (onSingleReel()) leaveSingleReel(); });
          // Instagram's player may turn looping back on; keep it off while playing.
          var noLoop = function (e) { if (onSingleReel() && e.target.loop) e.target.loop = false; };
          v.addEventListener("play", noLoop);
          v.addEventListener("timeupdate", noLoop);
        }
      }
    }

    function run() {
      scheduled = false;
      if (!win.location || !doc.documentElement) return;
      playReelOnce();
      safe(watchStoryFade);
      markPage();
      ensureStyle();
      if (!doc.body) return;
      var wasIn = doc.documentElement.classList.contains("__ih-in");
      cssDirty = false;
      scan(doc, s);
      // Logging in (or out) switches the rules that hide Instagram's header, so
      // what was measured before (e.g. room under the tabs) is stale: measure again.
      if (doc.documentElement.classList.contains("__ih-in") !== wasIn) scan(doc, s);
      // A remote selector turned out far too broad: take it out of the CSS.
      if (cssDirty) { cssDirty = false; ensureStyle(); }
    }

    function schedule() {
      if (scheduled) return;
      scheduled = true;
      (win.requestAnimationFrame || function (f) { setTimeout(f, 16); })(run);
    }

    // A story opened from the feed (tony, 19 Dec): no hard cut. Until the
    // story's picture or video is ready (or STORY_WAIT_MAX passes) the page is
    // hidden, so Instagram's black frame and spinner never show; then it fades
    // in. Leaving the story fades the page back in. Runs right when the route
    // changes (not a frame later), so the loading frame is never painted.
    var inStory;
    var storyTimers = [];
    function storyClear() {
      while (storyTimers.length) win.clearTimeout(storyTimers.pop());
      doc.documentElement.classList.remove("__ih-story-wait", "__ih-story-pop", "__ih-story-back");
    }
    function storyReveal(cls, ms) {
      var root = doc.documentElement;
      root.classList.remove("__ih-story-wait");
      root.classList.add(cls);
      storyTimers.push(win.setTimeout(function () { root.classList.remove(cls); }, ms + 60));
    }
    function watchStoryFade() {
      if (!s.nativeTabs || s.sheet || !doc.documentElement) return;
      var now = /^\/stories\//.test(win.location.pathname || "");
      if (inStory === undefined) inStory = now; // first look: the page we loaded on
      if (now === inStory) return;
      inStory = now;
      storyClear();
      if (!now) { storyReveal("__ih-story-back", STORY_FADE_BACK); return; }
      doc.documentElement.classList.add("__ih-story-wait");
      var started = Date.now();
      (function check() {
        if (!inStory) return;
        if (storyMediaReady(doc) || Date.now() - started >= STORY_WAIT_MAX) storyReveal("__ih-story-pop", STORY_FADE_IN);
        else storyTimers.push(win.setTimeout(check, 30));
      })();
    }

    // Moving to another page in the same tab (tony picked "Soft fade", 19 Dec):
    // a profile opened from search, Activity or a list, and Back to Home. The
    // page is hidden right as the route changes, so the blank screen, a
    // half-drawn profile or the old feed never show; once the new page is
    // drawn (or PAGE_WAIT_MAX passes) it fades in. Stories have their own fade
    // and chats their own swipe, so neither is touched. Not in sheets.
    var lastPath = trimSlash(win.location.pathname || "/");
    var pageFade = null;
    function pageKind(p) { return /^\/stories\//.test(p + "/") ? "story" : /^\/direct(\/|$)/.test(p) ? "chat" : "page"; }
    function pageClear() {
      if (pageFade) while (pageFade.timers.length) win.clearTimeout(pageFade.timers.pop());
      pageFade = null;
      doc.documentElement.classList.remove("__ih-page-wait", "__ih-page-in", "__ih-page-grow");
    }
    function pageDrawn(st) {
      if (trimSlash(win.location.pathname || "/") !== st.to) return true; // went elsewhere
      if (isFeedPage(doc)) {
        if (doc.getElementById("__ih-empty")) return true;
        var arts = doc.querySelectorAll("article");
        for (var i = 0; i < arts.length; i++) {
          if (arts[i].classList.contains("__ih-hidden") || arts[i].closest(".__ih-hidden")) continue;
          var r = arts[i].getBoundingClientRect();
          if (r.height > 40) return true;
        }
        // No card and no post yet: drawn once the page itself has changed.
      }
      var now = mainParts(doc), was = st.parts;
      if (!now) return false;
      var moved = !was || now.main !== was.main || now.kids.length !== was.kids.length || now.text !== was.text;
      for (var k = 0; !moved && k < was.kids.length; k++) if (!was.kids[k].isConnected || now.kids[k] !== was.kids[k]) moved = true;
      if (!moved || now.text.trim().length < 20) return false;
      if (feedStillLoading(doc) || greyBoxShown(doc)) return false;
      return true;
    }
    function pageReveal(st) {
      if (pageFade !== st) return;
      var root = doc.documentElement;
      root.classList.remove("__ih-page-wait");
      if ((win.scrollY || 0) < 4) root.classList.add("__ih-page-grow");
      root.classList.add("__ih-page-in");
      st.timers.push(win.setTimeout(function () {
        if (pageFade !== st) return;
        root.classList.remove("__ih-page-in", "__ih-page-grow");
        pageFade = null;
      }, PAGE_FADE_IN + 60));
    }
    // `parts`: the page as it was just before the route changed.
    function watchPageFade(parts) {
      var to = trimSlash(win.location.pathname || "/");
      var from = lastPath;
      lastPath = to;
      if (!s.nativeTabs || s.sheet || !doc.documentElement || !doc.body) return;
      if (to === from || pageKind(from) !== "page" || pageKind(to) !== "page") return;
      if (shouldBlockPath(to, s)) return;
      pageClear();
      if (to === "/" || to === "") doc.__ihReturnAt = Date.now();
      var st = pageFade = { to: to, parts: parts, timers: [], started: Date.now() };
      doc.documentElement.classList.add("__ih-page-wait");
      (function check() {
        if (pageFade !== st) return;
        var drawn = false;
        try { drawn = pageDrawn(st); } catch (e) { drawn = true; }
        if (drawn || Date.now() - st.started >= PAGE_WAIT_MAX) pageReveal(st);
        else st.timers.push(win.setTimeout(check, 30));
      })();
    }

    // Intercept in-app navigation (Instagram is a single-page app).
    ["pushState", "replaceState"].forEach(function (name) {
      var orig = win.history[name];
      if (!orig) return;
      win.history[name] = function (state, title, url) {
        if (url != null) {
          var path;
          try { path = new win.URL(url, win.location.href).pathname; } catch (e) { path = String(url); }
          if (shouldBlockPath(path, s)) {
            if (onSingleReel()) { leaveSingleReel(); return; } // swiped toward the next reel
            if (name === "pushState") return; // stay on the current page
            return orig.call(win.history, state, title, "/");
          }
        }
        var before = null;
        try { before = mainParts(doc); } catch (e) {}
        var r = orig.apply(win.history, arguments);
        safe(watchStoryFade);
        safe(function () { watchPageFade(before); });
        schedule();
        return r;
      };
    });
    win.addEventListener("popstate", function () {
      if (goHomeIfBlocked()) return;
      var before = null;
      try { before = mainParts(doc); } catch (e) {}
      safe(watchStoryFade);
      safe(function () { watchPageFade(before); });
      schedule();
    });

    // Catch taps on blocked links before Instagram's router sees them.
    doc.addEventListener("click", function (e) {
      // The inbox's account button is a plain title now: a tap does nothing.
      if (e.target && e.target.closest && e.target.closest(".__ih-accttitle")) {
        e.preventDefault();
        e.stopPropagation();
        return;
      }
      var a = e.target && e.target.closest ? e.target.closest("a[href]") : null;
      if (!a) return;
      fixSharedReelLinks(a.parentNode || doc, s); // in case it was tapped before the scan ran
      var path;
      try { path = new win.URL(a.getAttribute("href"), win.location.href).pathname; } catch (err) { return; }
      if (shouldBlockPath(path, s)) {
        e.preventDefault();
        e.stopPropagation();
        return;
      }
      // Followers, Following and a post's Likes open in the app's own sheet,
      // like Activity (tony, 19 Dec). Never from inside a sheet.
      if (s.nativeTabs && !s.sheet && isListPath(path)) {
        var h = win.webkit && win.webkit.messageHandlers && win.webkit.messageHandlers.hush;
        if (!h) return;
        try { h.postMessage({ openList: new win.URL(path, win.location.href).href }); } catch (err) { return; }
        e.preventDefault();
        e.stopPropagation();
      }
    }, true);

    // A picture loaded or failed: fade it in, or say `ready` if the moon waits for it.
    function pictureEvent(e) { safe(function () { onPictureEvent(doc, e); }); }
    doc.addEventListener("load", pictureEvent, true);
    doc.addEventListener("error", pictureEvent, true);

    if (goHomeIfBlocked()) return;
    // MutationObserver callbacks run before the next paint, so scanning right here
    // means hidden things (e.g. reels in the feed after switching tabs) never flash.
    // Our own changes (end card, style tag) are made with the observer paused so
    // they don't trigger another scan.
    // characterData: Instagram can change "Following" back to "For you" in place.
    var OBSERVE = { childList: true, subtree: true, characterData: true };
    // Typing in a text box (e.g. a chat) changes only the box: no rescan.
    var EDITABLE = "[contenteditable]:not([contenteditable='false']), textarea, input";
    function inEditable(n) {
      var el = n && (n.nodeType === 1 ? n : n.parentElement);
      return !!(el && el.closest && el.closest(EDITABLE));
    }
    // Only our own style tag moved or changed: nothing to scan.
    function ours(rec) {
      if (!styleEl) return false;
      if (rec.target === styleEl || rec.target.parentNode === styleEl) return true;
      if (rec.type !== "childList") return false;
      var nodes = [].slice.call(rec.addedNodes).concat([].slice.call(rec.removedNodes));
      for (var i = 0; i < nodes.length; i++) if (nodes[i] !== styleEl) return false;
      return nodes.length > 0;
    }
    // At most one full scan a frame once the page is ready (scrolling the feed
    // can change the page many times a frame). rAF runs right before the
    // paint, so a change made in an ordinary task waits for our frame callback
    // and is still scanned before it is drawn. A change made while the frame
    // itself is being drawn (another rAF callback, a ResizeObserver) can't
    // wait: a rAF asked for then runs only after the paint. So:
    //  - not in the loop (idle, or the page still loading): scan right away,
    //    as always, and book a frame;
    //  - in the loop (our next frame callback was booked from inside our last
    //    one, so it runs before the coming paint): note the change; the frame
    //    scans once;
    //  - after our frame callback, until that frame is painted: right away.
    // While the tab is out of sight (__instahushPause) nothing scans right
    // away: the booked frame (or a slow timer, as hidden pages may get no
    // frames) scans, so the page is still in order before it is shown again.
    var raf = win.requestAnimationFrame && win.cancelAnimationFrame ? win : null;
    var booked = 0, loop = false, dirty = false, busy = false, afterFrame = false;
    var fallback = 0, paused = false;
    var PAUSED_SCAN_MS = 1000, LOOP_SCAN_MS = 100;
    function scanNow() {
      dirty = false;
      if (fallback) { win.clearTimeout(fallback); fallback = 0; }
      observer.disconnect();
      if (!win.location || !doc.documentElement) return;
      try { run(); } finally { observer.observe(doc.documentElement, OBSERVE); }
    }
    function book() {
      if (booked || !raf) return;
      booked = raf.requestAnimationFrame(onFrame);
    }
    function onFrame() {
      booked = 0;
      afterFrame = true;
      win.setTimeout(function () { afterFrame = false; }, 0); // runs after this paint
      if (dirty) scanNow();
      // Keep the loop going while the page keeps changing (and is ready).
      loop = busy && !!doc.__ihReady;
      busy = false;
      if (loop) book();
    }
    function later(ms) {
      dirty = true;
      if (!fallback) fallback = win.setTimeout(function () { fallback = 0; if (dirty) scanNow(); }, ms);
    }
    var observer = new win.MutationObserver(function (records) {
      var typing = records.length > 0;
      for (var r = 0; r < records.length && typing; r++) typing = inEditable(records[r].target) || ours(records[r]);
      if (typing) return;
      busy = true;
      if (afterFrame) { scanNow(); return; }
      if (booked && (loop || paused)) { later(paused ? PAUSED_SCAN_MS : LOOP_SCAN_MS); return; }
      if (paused && raf) { later(PAUSED_SCAN_MS); book(); return; }
      scanNow();
      book();
    });
    observer.observe(doc.documentElement, OBSERVE);
    // Installed late (the engine had no <html> at document start), part of the
    // page may already be in: scan it now, before the next paint, rather than
    // wait for DOMContentLoaded (a slow script can hold that up for seconds).
    if (doc.body) run();
    if (doc.readyState === "loading") doc.addEventListener("DOMContentLoaded", run);

    win.__instahushApply = function (next) {
      s = merge(next);
      s.nativeTabs = !!win.__instahushNative;
      s.sheet = sheetKind(win);
      win.__instahush = s;
      if (!goHomeIfBlocked()) run();
    };
    win.__instahushAction = function (kind) { return runAction(doc, kind); };
    // The app opens a page here (see WebController.open).
    win.__instahushGo = function (path) { return softGo(doc, path); };
    win.__instahushGoCheck = function (final) { return softGoCheck(doc, !!final); };
    // The app calls this when you switch away from this tab: nothing keeps
    // playing (or using battery) out of sight.
    // Out of sight, changes are scanned at most once a frame or a second (see
    // the observer above), never right away. The observer stays on: a page
    // changed while hidden must still be in order before its first frame back
    // on screen, which can come before the app's __instahushResume.
    win.__instahushPause = function () { paused = true; return pauseMedia(doc); };
    // ...and this when you come back to it. A kept-alive tab may have changed
    // while hidden (rAF doesn't run out of sight), so check the page once:
    // off a blocked page, then one scan. Media stays paused until you play it.
    win.__instahushResume = function () {
      paused = false;
      if (goHomeIfBlocked()) return "redirected";
      scanNow();
      return "scanned";
    };
    // Remote rules can also arrive after the page has loaded.
    win.__instahushSetRules = function (raw) {
      var r = setRules(raw, doc);
      if (!goHomeIfBlocked()) run();
      return { hideSelectors: r.hideSelectors.length, hideHeadings: r.hideHeadings.length, blockPaths: r.blockPaths.length, rejected: r.rejected };
    };

    // The remembered logged-in look lasts until a moment after the page has
    // loaded; then the page itself decides (one more scan).
    if (doc.__ihStickyIn) {
      var endSticky = function () {
        win.setTimeout(function () { doc.__ihStickyIn = false; run(); }, STICKY_IN_MS);
      };
      if (doc.readyState === "complete") endSticky();
      else win.addEventListener("load", endSticky, { once: true });
    }
  }
  var STICKY_IN_MS = 1000;

  function pauseMedia(doc) {
    var media = doc.querySelectorAll("video, audio");
    var n = 0;
    for (var i = 0; i < media.length; i++) {
      if (!media[i].paused) { try { media[i].pause(); n++; } catch (e) {} }
    }
    return n;
  }

  var api = { validateRules: validateRules, setRules: setRules, RULE_LIMITS: RULE_LIMITS, PROTECTED_PATHS: PROTECTED_PATHS, pageState: pageState, pauseMedia: pauseMedia, runAction: runAction, softGo: softGo, softGoCheck: softGoCheck, EMPTY_DELAY_MS: EMPTY_DELAY_MS, EMPTY_FLOOR_MS: EMPTY_FLOOR_MS, PAGE_FADE_IN: PAGE_FADE_IN, PAGE_WAIT_MAX: PAGE_WAIT_MAX, DEFAULTS: DEFAULTS, merge: merge, shouldBlockPath: shouldBlockPath, buildCSS: buildCSS, scan: scan, install: install };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  else if (root && root.document) install(root);
})(typeof window !== "undefined" ? window : this);
