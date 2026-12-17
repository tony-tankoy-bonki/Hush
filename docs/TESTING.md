# InstaHush manual test plan (on device)

Run this after you sideload a build onto a real iPhone. Note the iOS version, the device model, the build hash and the date.
Defaults under test: hideReels, allowSingleReels, hideExplore, hideSuggested and followingFeed on. limitFeed (20) and hideStories off.

Automated tests: `node --test Tests/js/*.test.js` (needs `npm install --no-save jsdom@24`), `node --test Tests/layout/*.test.js` (real-browser alignment check, needs `playwright` + `npx playwright install webkit`) and the XCTests in `Tests/InstaHushTests` (run by CI on macOS).
Each line shows the step, then **the expected result**. Mark each one Pass, Fail or N/A.

## 0. Alignment (check on every screen you visit)
- [ ] Bottom tab bar with Reels and Explore hidden. **The icons left are level, centred and evenly spaced. No empty slot where a hidden tab was.**
- [ ] Profile tabs with Reels hidden. **Posts and Tagged split the row evenly.**
- [ ] Repeat both with each toggle off, in portrait and landscape, and on the logged-out start page. **Same result every time.**
- [ ] The moon (settings) button never covers a tab icon or a post's buttons.

## 1. Login and session
- [ ] Fresh install, then log in with username and password (and 2FA if it is on). **You reach the home feed. No loop back to login.**
- [ ] Kill the app from the app switcher and relaunch. **You are still logged in.**
- [ ] Reboot the phone and relaunch. **You are still logged in.**
- [ ] Leave the app unused for 24h or more, then open it. **You are still logged in. No checkpoint or login wall** (if IG shows a challenge, it is a one-off and you can complete it).
- [ ] Log out from IG settings, kill the app and relaunch. **The login screen shows. No stale feed.**

## 2. Toggles (do each one alone; the change should apply without a relaunch)
- [ ] hideReels ON: **the Reels tab or nav item is gone, the Reels tab on profiles is gone, and /reels opens home.** OFF: **all of these are back.**
- [ ] hideExplore ON: **the Explore nav item is gone, the search page shows no Explore grid, and /explore opens home.** OFF: **all of these are back.**
- [ ] hideSuggested ON: **no "Suggested for you", "Suggested posts" or "Suggested reels" blocks in the feed or on profiles.** OFF: **they show again.**
- [ ] hideStories ON: **the stories tray is hidden.** OFF (default): **the tray shows.**
- [ ] limitFeed ON with a limit of 20: scroll the feed. **Exactly 20 posts, then the "You're all caught up" card (#__ih-endcard). Nothing below it, and scrolling further loads nothing visible.** Change the limit to 5. **The card appears after 5.** limitFeed OFF: **the feed scrolls with no limit.**
- [ ] Kill and relaunch after changing toggles. **The settings were kept.**

## 3. Reels entry points (hideReels ON)
- [ ] Profile → Reels tab. **The tab is missing. Opening a /<user>/reels/ URL redirects home.**
- [ ] A DM thread with a shared reel → tap it, with allowSingleReels ON (default). **That one reel plays on its own; swiping does not lead into the endless Reels feed.** With allowSingleReels OFF: **the shared reel is hidden or does nothing.** The DM thread itself still works.
- [ ] Open a reel link (instagram.com/reel/<id>) inside the app. **allowSingleReels ON: plays alone. OFF: lands on home.**
- [ ] A reel embedded in the feed (a video post linking to /reel/). **The link does not open the Reels viewer.**
- [ ] Explore → search (/explore/search/). **Search still works; the Explore grid does not show.**
- [ ] Turn hideReels OFF and repeat one path. **The reel plays.**

## 3b. Things friends send you (from someone who does NOT use InstaHush), all hiding on
- [ ] Ask a friend to DM you a reel. **It shows in the chat and plays once when tapped, then you are back in the chat. Swiping up also takes you back to the chat, never into the Reels feed.**
- [ ] A post and a carousel post. **They show and open.**
- [ ] Someone's story, and a reply to your story. **Both show in the chat and the story opens and plays, even with Hide Stories on.**
- [ ] Reply to the story and react to the reel from inside the app. **Your reply arrives for your friend in the normal Instagram app.**
- [ ] A voice message, a photo and a link. **They work as normal.**

## 4. Explore entry points (hideExplore ON)
- [ ] Tap Search. **The search box works and finds accounts. No Explore grid under it.**
- [ ] Hashtag link (/explore/tags/x/) and location link. **Redirects home** (this is the expected trade-off).
- [ ] Turn hideExplore OFF. **The Explore grid and hashtag pages work.**

## 5. No flash of hidden content
- [ ] Cold launch 5 times while watching the nav bar and feed (use slow-motion screen recording if needed). **Reels, Explore and Suggested never show, even for a single frame.**
- [ ] Pull to refresh, change tabs and go back. **Still no flash.**
- [ ] Try on a slow network (Settings → Developer → Network Link Conditioner "3G"). **No flash.**

## 6. Core features still work
- [ ] DMs: open the inbox, send text, send a photo, react, and open a shared post (/p/). **All of these work.**
- [ ] Posting: create a post from the photo library with a caption. **It publishes.** If posting a Story is supported, it works.
- [ ] Like, comment, save, follow and unfollow. **All of these work.**
- [ ] Open your own and other people's profiles, the posts grid and the tagged tab. **All of these work.**
- [ ] External links in bios open outside the app or in a sheet. **They are not blocked.**

## 7. Rotation, appearance and system
- [ ] Rotate on the feed, DMs and settings (if the app allows rotation). **The layout reflows and hidden items stay hidden.**
- [ ] Switch Dark and Light mode while the app is open. **IG follows the system theme and the settings UI is readable in both.**
- [ ] Dynamic Type at its largest. **The settings screen is still usable.**
- [ ] Background for 10 or more minutes, then return. **Same page, still logged in, no flash.**

## 8. Offline
- [ ] Turn on Airplane mode, then cold launch. **A friendly offline state or the IG offline page. No crash and no blank white page that never ends.**
- [ ] Go offline in the middle of a session and tap around. **No crash. Toggles still change and are saved.**
- [ ] Come back online and pull to refresh (or use a retry button). **The page recovers and you are still logged in.**

## 9. Regression and sanity
- [ ] Memory and CPU: scroll the feed for 2 minutes. **No obvious jank or heat** (the MutationObserver stays cheap).
- [ ] Check the console with Safari Web Inspector on the Mac (if the app is inspectable). **No InstaHush JS errors. Exactly one style#instahush-style.**

---

# XCUITest outline (needs a Mac with Xcode; does not run on Linux)

Target `InstaHushUITests`. Launch with `app.launchArguments += ["-uitest"]` plus env `IH_SETTINGS_JSON` to set settings. The app should read that and maybe use a test account from `IH_TEST_USER` / `IH_TEST_PASS` in the scheme env (never commit these).

```swift
final class InstaHushUITests: XCTestCase {
    let app = XCUIApplication()
    var web: XCUIElement { app.webViews.firstMatch }

    override func setUp() { continueAfterFailure = false }

    func launch(_ settingsJSON: String = "{}") {
        app.launchEnvironment["IH_SETTINGS_JSON"] = settingsJSON
        app.launch()
        XCTAssertTrue(web.waitForExistence(timeout: 20))
    }

    func testLoginPersistsAcrossRelaunch()      // log in, terminate(), launch(), assert the feed is there (no "Log in" button)
    func testReelsNavHidden()                   // assert web.links["Reels"] does not exist
    func testExploreNavHidden()                 // assert web.links["Explore"] does not exist
    func testDeepLinkReelRedirectsHome()        // app.open(URL("https://www.instagram.com/reel/abc/")) (iOS 16.4+), or a debug URL field; assert the home feed
    func testSuggestedHidden()                  // scroll the feed; assert web.staticTexts["Suggested for you"] is not hittable
    func testFeedEndCardAfterLimit()            // launch(#"{"feedLimit":3}"#); swipe up until web.staticTexts containing "all caught up" exists
    func testToggleReelsOffShowsReels()         // open settings sheet, flip the switch, assert web.links["Reels"] exists
    func testSettingsPersist()                  // flip a switch, terminate, launch, assert the switch value
    func testDirectInboxLoads()                 // tap Messages, assert the thread list exists
    func testRotationKeepsHidden()              // XCUIDevice.shared.orientation = .landscapeLeft; assert Reels is still absent
    func testOfflineShowsFallback()             // needs a network stub or a manual step; assert the offline view label
}
```
Notes: IG's DOM is obfuscated, so query by accessible text or labels only. These tests run against live instagram.com and will be flaky. Run them nightly, not as a merge gate. Logic you can test without a device lives in the `InstaHushCore` SwiftPM tests.
