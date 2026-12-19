// Hush: drives Instagram's own mobile search page (/explore/search/) in a
// hidden web view. Types the query into Instagram's search box and reads the
// people results back out of the page so the app can show them natively.
// Plain browser script, safe to inject more than once.
(function () {
  "use strict";
  if (window.__hushSearchInstalled) return;
  window.__hushSearchInstalled = true;

  var RESERVED = {
    explore: 1, reels: 1, reel: 1, direct: 1, accounts: 1, p: 1, stories: 1,
    tv: 1, api: 1, web: 1, create: 1, notifications: 1, about: 1, legal: 1, developer: 1,
  };
  var USER_PATH = /^\/([A-Za-z0-9._]{1,30})\/?$/;
  var NO_RESULTS = /no results/i;

  function visible(el) {
    if (!el || el.disabled || el.hidden) return false;
    if (el.type === "hidden") return false;
    try {
      var cs = window.getComputedStyle(el);
      if (cs.display === "none" || cs.visibility === "hidden") return false;
    } catch (e) { /* ignore */ }
    return true;
  }

  function findInput() {
    var sels = ['input[aria-label="Search input"]', 'input[placeholder="Search"]', 'input[type="search"]'];
    for (var i = 0; i < sels.length; i++) {
      var el = document.querySelector(sels[i]);
      if (el && visible(el)) return el;
    }
    var scopes = [document.querySelector("main"), document.body].filter(Boolean);
    for (var s = 0; s < scopes.length; s++) {
      var inputs = scopes[s].querySelectorAll("input");
      for (var j = 0; j < inputs.length; j++) {
        var t = (inputs[j].getAttribute("type") || "text").toLowerCase();
        if ((t === "text" || t === "search") && visible(inputs[j])) return inputs[j];
      }
    }
    return null;
  }

  function hrefPath(a) {
    var raw = a.getAttribute("href") || "";
    if (/^https?:\/\//i.test(raw)) {
      var m = raw.match(/^https?:\/\/(?:[a-z0-9-]+\.)*instagram\.com(\/[^?#]*)?/i);
      if (!m) return null;
      return m[1] || "/";
    }
    if (raw.charAt(0) !== "/") return null;
    return raw.split(/[?#]/)[0];
  }

  function leafTexts(a) {
    var out = [];
    var els = a.querySelectorAll("span, div");
    for (var i = 0; i < els.length; i++) {
      var el = els[i];
      if (el.querySelector("span, div")) continue;
      var t = (el.textContent || "").replace(/\s+/g, " ").trim();
      if (t) out.push(t);
    }
    return out;
  }

  function cleanName(t) {
    return t.split(" \u2022 ")[0].split("\u00b7")[0].trim();
  }

  function isVerified(a) {
    var els = a.querySelectorAll("[aria-label], [title]");
    for (var i = 0; i < els.length; i++) {
      var l = (els[i].getAttribute("aria-label") || "").trim().toLowerCase();
      var t = (els[i].getAttribute("title") || "").trim().toLowerCase();
      if (l === "verified" || t === "verified") return true;
    }
    var titles = a.querySelectorAll("title");
    for (var k = 0; k < titles.length; k++) {
      if ((titles[k].textContent || "").trim().toLowerCase() === "verified") return true;
    }
    return false;
  }

  function collect() {
    var root = document.querySelector("main") || document;
    var links = root.querySelectorAll("a[href]");
    var seen = {};
    var users = [];
    for (var i = 0; i < links.length; i++) {
      var a = links[i];
      var path = hrefPath(a);
      if (!path) continue;
      if (/^\/explore\/(tags|locations)\//i.test(path)) continue;
      var m = path.match(USER_PATH);
      if (!m) continue;
      var username = m[1];
      var key = username.toLowerCase();
      if (RESERVED[key] || seen[key]) continue;
      var img = a.querySelector("img");
      if (!img) continue;
      seen[key] = true;
      var fullName = "";
      var texts = leafTexts(a);
      for (var j = 0; j < texts.length; j++) {
        if (texts[j].toLowerCase() === key) continue;
        // Badge and status words, never a name (tony's phone, 18 Dec: every
        // result read "Verified").
        if (/^(verified|following|follows you|requested)$/i.test(texts[j].trim())) continue;
        var n = cleanName(texts[j]);
        if (n && n.toLowerCase() !== key) { fullName = n; break; }
      }
      var src = img.currentSrc || img.src || "";
      users.push({
        username: username,
        fullName: fullName,
        picture: /^https:/i.test(src) ? src : "",
        verified: isVerified(a),
      });
    }
    return users;
  }

  function sig(users) {
    return users.map(function (u) { return u.username.toLowerCase(); }).join(",");
  }

  function noResultsShown() {
    var root = document.querySelector("main") || document.body;
    return !!root && NO_RESULTS.test(root.textContent || "");
  }

  function typeInto(input, value) {
    var setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set;
    setter.call(input, value);
    input.dispatchEvent(new Event("input", { bubbles: true }));
  }

  window.__hushSearchReady = function () { return !!findInput(); };
  window.__hushSearchCollect = collect;

  // Each search gets a number; an older search still waiting stops as soon
  // as a newer one starts (status "cancelled").
  var generation = 0;

  window.__hushSearch = function (query, opts) {
    opts = opts || {};
    var mine = ++generation;
    var timeoutMs = opts.timeoutMs == null ? 8000 : opts.timeoutMs;
    var pollMs = opts.pollMs == null ? 150 : opts.pollMs;
    return new Promise(function (resolve) {
      var input = findInput();
      if (!input) { resolve({ status: "noinput", users: [] }); return; }
      var before = sig(collect());
      var noResultsBefore = noResultsShown();
      // Never focus Instagram's box: the hidden page would take the keyboard
      // from Hush's own search field (tony's phone, 18 Dec 23:56). React reads
      // the input event without focus.
      typeInto(input, "");
      typeInto(input, String(query == null ? "" : query));

      var start = Date.now();
      var lastSig = null;
      var stable = 0;
      var best = [];
      function poll() {
        if (mine !== generation) { resolve({ status: "cancelled", users: [] }); return; }
        var elapsed = Date.now() - start;
        var users = collect();
        var s = sig(users);
        if (users.length && s !== before) best = users;
        if (users.length && (s !== before || elapsed > 2500)) {
          stable = s === lastSig ? stable + 1 : 0;
          if (stable >= 1) { resolve({ status: "ok", users: users }); return; }
        } else {
          stable = 0;
        }
        lastSig = s;
        if (noResultsShown() && (!noResultsBefore || elapsed > 1000)) {
          resolve({ status: "none", users: [] });
          return;
        }
        if (elapsed >= timeoutMs) { resolve({ status: "timeout", users: best }); return; }
        setTimeout(poll, pollMs);
      }
      setTimeout(poll, pollMs);
    });
  };
})();
