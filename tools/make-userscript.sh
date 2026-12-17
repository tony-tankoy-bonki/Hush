#!/bin/sh
# Builds hush.user.js: the Hush hide rules as a Tampermonkey script, so you can
# try them on instagram.com in Chrome (use phone view: F12, then Ctrl+Shift+M).
set -e
cd "$(dirname "$0")/.."
OUT=${1:-hush.user.js}
{
  cat <<'HDR'
// ==UserScript==
// @name         Hush (test in Chrome)
// @namespace    https://github.com/tony-tankoy-bonki/InstaHush
// @version      1.0
// @description  Hush hide rules on instagram.com, for testing on a PC.
// @match        https://www.instagram.com/*
// @run-at       document-start
// @grant        none
// ==/UserScript==
// Change any setting below to true/false, save, and reload Instagram.
window.__instahush = {
  allowSingleReels: true,
  hideExplore: true,
  hideSuggested: true,
  hideAds: true,
  hideStories: false,
  followingFeed: true,
  limitFeed: false,
  feedLimit: 20
};
HDR
  cat InstaHush/Resources/hush.js
} > "$OUT"
echo "wrote $OUT"
