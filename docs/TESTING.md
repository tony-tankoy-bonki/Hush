# Hush: 5-minute check on your iPhone

Do this after installing a new build, before using it day to day. Tick each box
that behaves as described. If one doesn't, use **Settings > Report a bug** and
say which line failed.

Write down: build number, iPhone model, iOS version, date.

What's fixed in this app (no switches): Reels, Explore and suggested accounts
are hidden; the Stories bar shows; a reel a friend sends you plays once; Home
opens on Following.

## First launch
- [ ] Delete any older Hush, install, open. **A short welcome shows first, then sign-in.**
- [ ] While a page loads. **A calm moon animation shows (no spinner, no white screen).**
- [ ] Sign in to Instagram. **You land on Home, on Following.**

## Home
- [ ] Top bar. **Moon and bold "Hush" on the left; +, heart and settings on the right, all on one level.**
- [ ] First post. **It starts right under the Hush bar, no empty gap. The Stories bar shows above the posts.**
- [ ] Scroll the feed. **No reels, no "Suggested for you", no Explore. A small scroll near the top stays put (no jump back).**
- [ ] Tap **+**. **Instagram's Post / Story menu opens right under the Hush +.**
- [ ] Tap the **heart**. **Activity opens with no Instagram header flashing first. Follow Back works. No suggested accounts.** Go back. **You're on the feed where you left it.**

## Tabs
- [ ] Bottom bar. **Only Home, Messages and Profile, evenly spaced, the current one in indigo.**
- [ ] Switch tabs quickly a few times. **No white flash, no fade. Each tab keeps its page.**
- [ ] Messages: open a chat with a reel, a post and a story a friend sent. **All show. The reel plays once and returns you to the chat.**
- [ ] Profile. **Your grid and Tagged show; no Reels tab.** Swipe from the left edge on any inner page. **It goes back.**

## Settings and the rest
- [ ] Settings. **No hide/show switches. "Report a bug" is there and opens a way to send a report.**
- [ ] Turn on message alerts, then have a friend message you with Hush closed. **An alert arrives.**
- [ ] Change the app icon in Settings. **The Home Screen icon changes.**
- [ ] Switch iPhone between Dark and Light mode. **Hush follows; nothing is white in Dark mode, all text readable in both.**
- [ ] Sign out of Instagram (from its settings page). **A calm "You're signed out" notice shows with a way to sign back in.**

<details>
<summary>Deep checks (when something seems off, or before a release)</summary>

- Kill and reopen, reboot, and leave it for a day: **still signed in, no login loop.**
- Open a /reels/, /explore/ or a profile's /reels/ link (e.g. pasted in a chat): **you land on Home, not the Reels feed or Explore.** A hashtag page counts as Explore.
- Search: **the box finds accounts; no Explore grid under it.**
- A story a friend sends, or a reply to your story, in Messages: **shows and plays.** Reply and react from Hush: **arrives in your friend's Instagram.**
- Instagram's own "Turn on notifications", "Use the app" and "Add to Home Screen" prompts: **never show.**
- "Save your login info?" after signing in: **its buttons can be tapped.**
- Empty Following feed or the "Suggested for you | More accounts" page: **no Reels, suggestions or account rows; just Instagram's page, and the moon lifts within a few seconds.**
- + then "Add video" or "Story": **can be tapped, nothing on top of it.**
- The feed bottom: **no extra empty space under the last post.**
- Cold launch 5 times on a slow network (Settings > Developer > Network Link Conditioner, 3G): **no flash of Reels, suggestions or Instagram's own bars.**
- Airplane mode, then open: **no crash, no endless white page.** Back online and pull to refresh: **it recovers.**
- iPhone SE and a Pro Max size, portrait: **icons level and centred, nothing cut off.**
- Largest text size: **Settings, the welcome and the signed-out notice still fit.**
- Leave it in the background 10 minutes: **same page when you return, no flash.**
- Scroll for 2 minutes: **no jank, the phone doesn't heat up.**
- Posting from the photo library, likes, comments, follows: **all work as in Instagram.**
- Links in bios open outside the app or in a sheet.

</details>

## Automated tests

These run on every push (`.github/workflows/build-ipa.yml`); the IPA is only
published when they pass.

- `node --test Tests/js/*.test.js` (needs `npm install --no-save jsdom@24`): hush.js logic in jsdom, plus `swift-guards.test.js`, which reads the Swift source.
- `node --test Tests/layout/*.test.js` (needs `playwright`): real-browser layout checks on hand-built pages (`Tests/fixtures/`, `Tests/layout/`).
- XCTests in `Tests/HushTests`, run by CI on macOS.

Every bug you report gets a test before its fix ships: see `Tests/REGRESSIONS.md`.
