# Releasing Hush to TestFlight and the App Store

No Mac needed: GitHub Actions signs and uploads Hush using an App Store Connect API key.

## One-time setup (tony)

1. **Register the app ID** at https://developer.apple.com/account/resources/identifiers/list
   - Click +, choose **App IDs**, then **App**.
   - Description: Hush. Bundle ID: **Explicit**, `com.tankoybonki.hush`.
   - Under Capabilities, tick **App Groups**. Save.
   - (The widget's ID `com.tankoybonki.hush.widget` and the group `group.com.tankoybonki.hush` are created automatically by the first build.)
2. **Create the app** at https://appstoreconnect.apple.com/apps, then + > New App
   - Platform iOS, Name **Hush: Calm Social**, language English (UK), Bundle ID `com.tankoybonki.hush`, SKU `hush-ios`, Full access.
3. **Create an API key** at App Store Connect > Users and Access > Integrations > App Store Connect API
   - Request access if asked, then + under Team Keys. Name: GitHub. Access: **Admin** (needed to create signing certificates).
   - Download the .p8 file (only possible once). Note the **Key ID** and the **Issuer ID** above the list.
4. **Find your Team ID** at https://developer.apple.com/account > Membership details.
5. **Add four secrets** at https://github.com/tony-tankoy-bonki/Hush/settings/secrets/actions > New repository secret:
   - `APPLE_TEAM_ID`: the Team ID
   - `ASC_KEY_ID`: the Key ID
   - `ASC_ISSUER_ID`: the Issuer ID
   - `ASC_KEY_P8`: open the .p8 file in Notepad and paste everything, including the BEGIN and END lines
6. **Payments** (for Hush Supporter): App Store Connect > Business: sign the Paid Apps agreement, add bank and tax details. Then follow [APP_REVIEW.md section 7](APP_REVIEW.md#7-hush-supporter-in-app-store-connect-once-your-developer-account-is-approved).

## Each release

1. Merge to main. **Upload to TestFlight** runs by itself (or run it by hand from Actions). Takes about 15 minutes.
2. About 10 to 30 minutes later the build appears in App Store Connect > your app > TestFlight. Apple emails when it has finished processing.
3. **TestFlight on your iPhone**: in TestFlight > Internal Testing, add yourself as a tester, then install the TestFlight app from the App Store and open the invite. No AltStore, no 7-day expiry.
4. **To submit**: on the app's 1.0 page, pick the build, fill in the listing from [APP_STORE.md](APP_STORE.md) and review info from [APP_REVIEW.md](APP_REVIEW.md), then Add for Review.

The version shown on the App Store is `MARKETING_VERSION` in `project.yml` (1.0.0). Build numbers are set automatically (date.run), so every upload is higher than the last.

## If the workflow fails

- "Missing secrets": one of the four secrets isn't set or is misspelled.
- Signing or "No profiles" errors: the API key must have the **Admin** role.
- "No suitable application records": step 2 (Create the app) hasn't been done, or the bundle ID doesn't match.

## Xcode version

App Store Connect needs builds from Xcode 26 (iOS 26 SDK) now, and Xcode 27 (iOS 27 SDK) from April 2027. The workflow uses the newest Xcode on the macos-15 runner and stops early if it's older than 26. When Xcode 27 is on GitHub's runners, raise that check to 27.
