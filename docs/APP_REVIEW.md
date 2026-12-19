# App Review package: Hush: Calm Social

Everything needed to get Hush through Apple's review, in one place. Written 18 Dec 2026.

The listing text itself is in [APP_STORE.md](APP_STORE.md). This file covers what Apple's reviewer sees and the questions they may ask.

## 1. Before you submit (owner checklist)

- [ ] **Demo Instagram account.** Make a new Instagram account just for review (not your own). Have it follow 5 to 10 public accounts that post often (for example news or nature accounts) and send it one message with a shared reel from your own account, so the reviewer can see a reel open on its own. Turn off two-factor login on this account, or the reviewer will be stuck at a code screen.
- [ ] **Put the demo login in App Store Connect only**: App Review Information > Sign-in required > user name and password. Never put it in this repo, which is public.
- [ ] **Contact details** in App Review Information: your name, phone and email, so Apple can call instead of rejecting.
- [ ] **Paste the notes** from section 2 into App Review Information > Notes.
- [ ] **Attach a screen recording** (optional but strongly helps 4.2): 30 to 60 seconds on an iPhone showing the welcome, the feed opening on Following, the caught-up screen, Messages tab, a shared reel, the Activity sheet, Settings with This week in Hush, and How Hush works. Upload it to App Review Information > Attachment.
- [ ] **Age rating** questionnaire answered as in section 4.
- [ ] **Accessibility labels** (App Store Connect > App Accessibility): claim **Dark Interface** and **Reduced Motion**. Claim **Larger Text** only after checking the feed, Messages and Settings at the largest size on your iPhone. Don't claim VoiceOver or Voice Control: Hush's own screens support them, but Instagram's pages are only as accessible as Instagram makes them.
- [ ] **App Privacy**: "Data Not Collected" (section 5 says why that's true).
- [ ] **Support URL**: https://tony-tankoy-bonki.github.io/Hush/support/
- [ ] **Privacy policy URL**: https://tony-tankoy-bonki.github.io/Hush/privacy/
- [ ] **Name, subtitle, icon, screenshots and keywords** contain no "Instagram" word or Instagram logo (rules 4.1(c) and 5.2.1). The description may say Instagram in plain text, with the not-affiliated line.
- [ ] **Screenshots** show no real people's photos or names. Use the demo account, or blur.
- [ ] **Hush Supporter in-app purchase** created and attached to this version (section 7). A first in-app purchase must be submitted together with an app version.
- [ ] **Version** is not 0.x (Apple accepts it, but 1.0 reads as finished). `MARKETING_VERSION` is in `project.yml`.

## 2. Notes for the reviewer (paste into App Store Connect)

Keep this under 4,000 characters. Update the feature list when features change.

```
Hush is a focus tool for people who want to keep in touch with friends on Instagram without the parts designed to keep them scrolling.

HOW TO REVIEW
1. Open Hush. A short welcome appears once; tap Continue.
2. Sign in on Instagram's own login page with the demo account in the Sign-in section. Hush never sees or stores the password: it is typed into Instagram's website.
3. The feed opens on Following (people you follow, newest first). Reels, Explore and suggested posts are hidden. When nothing is left but hidden posts, Hush shows "You're all caught up" instead of more suggestions (the demo account follows few accounts, so this appears quickly).
4. Messages tab: open the chat with a shared reel. It plays once, on its own, with no swiping into more reels.
5. Tap the heart at the top right for the native Activity sheet. Tap + for the native Post/Story menu.
6. Tap the sliders button (top right) for Settings: "This week in Hush", How Hush works, message alerts, app icons and Report a bug.
7. Settings > Hush Supporter: an optional one-time in-app purchase (no subscription) that adds two app icons and a four-week total. Restore Purchases is on the same page. Hush works fully without it.
8. On the Home Screen, touch and hold, tap Edit > Add Widget, and choose Hush for the "This week in Hush" widget.

WHAT HUSH ADDS ON TOP OF THE WEBSITE (native SwiftUI)
- Native tab bar (Home, Messages, Profile), each tab kept alive, with pull to refresh and swipe back
- Native top bar, Activity sheet and Post/Story menu
- "You're all caught up" screen when only hidden posts are left
- Native photo and video picker for posting
- "Posted" confirmation screen after sharing
- Calm people search: native search screen that finds accounts only (no Explore grid, hashtags, places or posts); recent searches kept only on the device
- Message alerts: background refresh checks the inbox and shows a notification and app badge (opt-in)
- "This week in Hush" usage chart, stored only on the device, also as a Home Screen and Lock Screen widget
- "How Hush works" page explaining what is and isn't available, with optional handoff to Safari or Instagram's app
- Welcome screen, offline screen with automatic retry, signed-out screen, moon loading animation that respects Reduce Motion
- Haptics, alternate app icons, Report a bug
- Shortcuts and Siri: open Hush on Messages or Profile, or ask for your time this week
- Hush Supporter: optional one-time purchase with StoreKit 2, Restore Purchases and Family Sharing
- Navigation rules that stop the Reels feed and Explore from opening

THIRD-PARTY CONTENT (5.2.2)
Hush works like a focused browser for instagram.com. The user signs in on Instagram's own public website with their own account, and every page and request is the same one Instagram's mobile website makes in Safari. Hush makes no requests of its own beyond two the website itself makes, with the user's own sign-in: checking the user's inbox for message alerts (opt-in) and the website's people search. It does not download, save, cache, convert, store or re-host anyone's photos, videos or audio: it has no download or save feature and does not ask for permission to save to Photos, and the long-press save menu is turned off. All video is played by Instagram's own website player, from Instagram's servers. It does not remove or change ads, and has no servers. Links to other websites open in Safari. Hush is not affiliated with Instagram or Meta, and says so in the listing and in the app. Instagram's name appears only in plain text.

PRIVACY
No account, no analytics, no tracking, no third-party SDKs. Usage time is counted on the device and never leaves it. Bug reports are only sent when the user chooses to, and contain the device model, app version and, if the user leaves it on, a short MetricKit crash summary.

PERMISSIONS
Photos, camera and microphone are only requested when the user chooses to post or send something. Notifications are requested once, with an explanation, after sign-in. Background fetch is used only for message alerts.
```

## 3. Answers ready for likely questions

**4.2 Minimum functionality ("this is just a website").** Point to the native feature list above and the screen recording. Hush changes how Instagram is used (no endless feeds, an end to the feed, usage awareness, calm alerts), which a bookmark cannot do. If rejected with a generic 4.2 message, reply in Resolution Center listing each native screen with a screenshot, then appeal at https://developer.apple.com/contact/app-store/?topic=appeal if needed.

**5.2.2 Third-party services ("show you are permitted to use Instagram").** Reply: Hush displays instagram.com in a WKWebView exactly as Safari would, with the user's own sign-in on Instagram's own page. It uses no developer API from Instagram or Meta; the only requests it makes itself are the two the website already makes (inbox check for alerts, people search; see the caveat below). It doesn't scrape or store content, and doesn't remove ads or bypass any Instagram limit. Users agree to Instagram's terms when they sign in on Instagram's page. Similar apps approved on the App Store work the same way. Hush will add any attribution Apple asks for.

Honest caveat: message alerts read the user's own inbox, and people search asks the website's search, through the same web requests Instagram's website makes when you open Messages or type in its search box. Neither is a public, documented API. If Apple asks specifically about this, say so plainly, and offer to remove alerts or switch search back to Instagram's own search page (instagram.com/explore/search/, shown in the web view with the grid hidden) rather than lose the app.

**5.2.3 Audio/Video downloading ("show you have rights to the streaming service").** The beta build 1.0.0 (20261219.20) was rejected for this on 19 Dec 2026. Hush has no rights from Meta, so the reply has to show that 5.2.3 doesn't apply: the rule is about apps that save, convert or download media, and Hush does none of that. Since that rejection: the "save to Photos" permission (NSPhotoLibraryAddUsageDescription) was removed, the long-press save menu on photos and videos is off, and the TestFlight notes no longer describe Hush as "Instagram without Reels". Reply in App Store Connect (TestFlight > the build > reply to Apple's message):

```
Hello, and thank you for the review.

Hush does not download, save, convert, cache or re-host any audio, video or photos, and it does not provide its own access to any streaming service or catalogue.

Hush is a focus tool. It opens the public website instagram.com in a standard WebKit browser view, exactly as Safari would. Each person signs in with their own Instagram account on Instagram's own login page, and every photo and video is played by Instagram's own website player, streamed from Instagram's servers, under the terms the person accepted with Instagram. Hush has no servers and stores no content.

What Hush adds is a set of limits: it hides Reels, Explore and suggested posts, and shows a "You're all caught up" screen, so people spend less time scrolling. It cannot do anything the website does not already allow in Safari.

In the new build we have also removed the Photos "add" permission and turned off the long-press save menu on photos and videos, so there is no way to save anyone's media from Hush.

Because Hush adds no access to content beyond the website itself, we believe guideline 5.2.3 does not apply. We would be glad to explain further on a call, and a short screen recording is attached in App Review Information.

Thank you.
```

If Apple repeats the rejection: request a phone call from the same message, then appeal to the App Review Board (https://developer.apple.com/contact/app-store/?topic=appeal). The fallback that avoids this rule entirely is a Safari extension that hides the same parts of instagram.com in Safari (approved precedent: SocialFocus, Nope).

**2.5.1 "only public APIs".** This rule is about Apple's frameworks; Hush uses only public Apple APIs (SwiftUI, WebKit, URLSession, StoreKit, WidgetKit, App Intents). The Instagram web requests above are ordinary HTTPS requests, not Apple private APIs.

**Search and 4.2.** Search is a native SwiftUI screen (search field, results list, recent searches, calm empty and error states), which adds to the native feature list. It sends only what the user types, to Instagram, and Hush keeps nothing but the user's own Recent list on the device, so the "Data Not Collected" privacy label still holds.

**4.1(c) / 5.2.1 Brand.** Name, subtitle, icon and screenshots have no Instagram marks. The description says "Instagram" in plain text only, with: "Hush is an independent app and is not affiliated with, endorsed or sponsored by Instagram or Meta Platforms, Inc. Instagram is a trademark of Meta Platforms, Inc."

**1.2 User-generated content (report and block).** All content and messaging are Instagram's own, inside Instagram's website, so Instagram's report, block, mute and restrict tools are all available in Hush, unchanged. Hush hides nothing related to safety.

**2.3 Accurate listing.** The listing's "Good to know" paragraph names what the website can't do (making Reels, Live, calls, some story stickers). Message alerts are described as checked in the background, so they can arrive a few minutes late.

**2.5.4 Background modes.** `fetch` is used only to check for new messages for alerts and the badge. No audio, location or VoIP modes.

## 4. Age rating questionnaire

Apple's 2026 questionnaire. Answer for what can appear in the app, which includes other people's Instagram posts and messages.

| Question | Answer | Why |
|---|---|---|
| Parental controls | No | |
| Age assurance | No | |
| Unrestricted web access | **No** | Only Instagram's site loads in Hush; every other link opens in Safari |
| User-generated content | **Yes** | Instagram posts, comments and messages |
| Messaging and chat | **Yes** | Instagram messages |
| Advertising | **Yes** | Instagram's website shows its own ads; Hush adds none |
| Profanity or crude humour | Infrequent/mild | Same as any social feed |
| Mature or suggestive themes | Infrequent/mild | |
| Cartoon, fantasy or realistic violence | Infrequent/mild | |
| Sexual content or nudity | None | Instagram's rules ban it |
| Alcohol, tobacco, drugs | Infrequent/mild | |
| Gambling, contests, horror, medical | None | |

Expected rating: **13+** (Apple's minimum for apps with social and messaging features from 2026). Instagram's own minimum age is also 13. If App Store Connect works out a different rating from these answers, use its result and update this file.

## 5. App Privacy ("Data Not Collected")

This is true because:
- Hush has no servers, account or analytics. `PrivacyInfo.xcprivacy` declares no tracking, no tracking domains and no collected data.
- Instagram login and cookies stay in the app's web view on the device and go only to Instagram, which is Instagram's own collection, not Hush's.
- Usage time ("This week in Hush") stays on the device.
- Bug reports are sent by the user from Mail or a GitHub page they review first, so Apple counts them as user-initiated, not collected.
- Crash details come from Apple's MetricKit (no third-party SDK, no network). They stay on the phone and are only included when the person sends a bug report themselves, with a switch to leave them out.

If any analytics, a crash reporter that sends data by itself, or a purchase server is ever added, this label and the privacy policy must change in the same release.

## 6. If it's rejected

1. Read the exact guideline number in Resolution Center.
2. Reply calmly with the matching answer from section 3, plus screenshots. Many 4.2 rejections are reversed on reply.
3. Fix only what's asked. Don't add new features in the same resubmission.
4. Appeal to the App Review Board only after a reply has failed.

## 7. Hush Supporter in App Store Connect (once your developer account is approved)

1. **Business**: sign the Paid Apps agreement and add bank and tax details. Nothing can be sold until this is done.
2. **Your app > Monetization > In-App Purchases > +**
   - Type: **Non-Consumable**
   - Reference name: Hush Supporter
   - Product ID: **com.tankoybonki.hush.supporter** (must match exactly; it's in `Hush/Supporter.swift` and `Config/Hush.storekit`)
3. **Price**: Tier for £4.99 / $4.99 (Apple sets other countries).
4. **Family Sharing: On.** This can't be turned off later.
5. **Localization (English UK and US)**
   - Display name: Hush Supporter
   - Description: One payment that supports Hush and adds a few extras.
6. **Review information**: a screenshot of the Supporter page (Settings > Hush Supporter) and the note: "Optional. Unlocks two alternate app icons and a four-week usage total. Hush is fully usable without it."
7. On the app version page, under **In-App Purchases and Subscriptions**, add Hush Supporter so it is reviewed with the build.

Rules this follows: 3.1.1 (digital extras sold through Apple's in-app purchase, with Restore Purchases), and no links to pay or tip outside the app.

The App Privacy label stays "Data Not Collected": Apple processes the payment, and Hush has no server that receives purchase data.
