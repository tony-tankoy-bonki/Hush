# Hush: Calm Social

(Formerly code-named InstaHush, which is still the repo's name.) Instagram for iPhone without the doomscrolling. Hush opens instagram.com inside a plain web view and hides the parts built to keep you scrolling. DMs, posting, stories, comments and profiles keep working.

Free, no account, no tracking, no servers. You log in on instagram.com itself. See the [privacy policy](PRIVACY.md) and the [App Store listing draft](docs/APP_STORE.md).

Not affiliated with Instagram or Meta.

## What it hides (each one is a toggle)

| Setting | Default |
|---|---|
| Reels (Reels tab, profile Reels tab, the endless Reels feed, reels in your home feed) | Always hidden |
| Play reels friends send me (plays once, then back to the chat) | On |
| Hide the Explore page (search still works) | On |
| Hide suggested posts and accounts | On |
| Hide the Stories bar | Off |
| Only show people I follow (newest first) | On |

Tap the settings button on the right of the Hush bar at the top to change them.

## Install on your iPhone (no Mac needed)

1. Open the latest run of **Build unsigned IPA** under the repo's **Actions** tab and download the `Hush-ipa` artifact (a zip containing `Hush.ipa`). Tagged versions (`v0.1.0` etc.) also attach the IPA to a Release.
2. Sideload it with [AltStore](https://altstore.io) or [Sideloadly](https://sideloadly.io) using your Apple ID. A free Apple ID needs the app re-signed every 7 days (AltStore does this automatically).
3. On the iPhone, trust your developer certificate in Settings → General → VPN & Device Management, and turn on Developer Mode if asked.

The bundle ID is `com.tankoybonki.hush` (builds before the rename used `com.instahush.app`). Because the ID changed, the new build installs as a separate app instead of updating the old one: your settings and Instagram login don't carry over, so sign in again and then delete the old Hush app.

## Limits of web Instagram

No push notifications, and some posting features are missing on the website. That is Instagram's website, not Hush.

## How it works

- `Hush/Resources/hush.js`: every hide rule in one file, injected at document start so nothing flashes. Reads `window.__instahush` settings; the app calls `window.__instahushApply(settings)` when you flip a toggle.
- `Hush/URLBlocker.swift`: `URLBlocker.shouldBlock(url:settings:)` stops blocked pages from opening, as a second layer behind the script.
- Persistent website data store and a stable mobile Safari user agent, to keep you logged in.

## Develop

Project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen && xcodegen generate && open Hush.xcodeproj`.

Tests: `npm install --no-save jsdom@24 && node --test Tests/js/*.test.js` for the hide rules, and the `HushTests` Xcode target for URL blocking. CI runs both.

## License

© 2026 tony-tankoy-bonki. All rights reserved. The source is public so you can read it, but it is not open source: you may not copy, modify, redistribute or publish it, or build apps from it, without written permission. See [LICENSE](LICENSE).
