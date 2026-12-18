import XCTest
@testable import Hush

final class HushSettingsTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "HushTests.HushSettings"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testInboxCookieScope() throws {
        func allowed(_ domain: String, _ path: String) throws -> Bool {
            let item = try XCTUnwrap(HTTPCookie(properties: [
                .name: "fixture", .value: "test", .domain: domain, .path: path
            ]))
            return MessageAlerts.appliesToInbox(item)
        }
        XCTAssertTrue(try allowed(".instagram.com", "/"))
        XCTAssertTrue(try allowed("www.instagram.com", "/api/v1"))
        XCTAssertFalse(try allowed("notinstagram.com", "/"))
        XCTAssertFalse(try allowed("other.instagram.com", "/"))
        XCTAssertFalse(try allowed(".instagram.com", "/api/v"))
        XCTAssertFalse(try allowed(".instagram.com", "/accounts"))
    }

    func testDefaults() {
        let s = HushSettings()
        XCTAssertTrue(s.hideReels)
        XCTAssertTrue(s.allowSingleReels)
        XCTAssertTrue(s.hideExplore)
        XCTAssertTrue(s.hideSuggested)
        XCTAssertFalse(s.limitFeed)
        XCTAssertEqual(s.feedLimit, 20)
        XCTAssertFalse(s.hideStories)
        XCTAssertTrue(s.followingFeed)
    }

    func testLoadWithNothingStoredGivesDefaults() {
        XCTAssertEqual(HushSettings.load(from: defaults), HushSettings())
    }

    /// The defaults already are the fixed calm experience.
    func testDefaultsMatchFixedPolicy() {
        XCTAssertEqual(HushSettings().applyingFixedPolicy(), HushSettings())
    }

    private func assertFixed(_ s: HushSettings, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(s.hideReels, file: file, line: line)
        XCTAssertTrue(s.hideExplore, file: file, line: line)
        XCTAssertTrue(s.hideSuggested, file: file, line: line)
        XCTAssertFalse(s.hideStories, file: file, line: line)
        XCTAssertTrue(s.allowSingleReels, file: file, line: line)
        XCTAssertTrue(s.followingFeed, file: file, line: line)
        XCTAssertFalse(s.limitFeed, file: file, line: line)
        XCTAssertFalse(s.hideAds, file: file, line: line)
    }

    func testFixedPolicyOverridesEveryHideShowValue() {
        var s = HushSettings()
        s.hideReels = false; s.hideExplore = false; s.hideSuggested = false
        s.hideStories = true; s.allowSingleReels = false; s.followingFeed = false
        s.limitFeed = true; s.hideAds = true
        assertFixed(s.applyingFixedPolicy())
    }

    func testFixedPolicyKeepsMessageAlertsChoice() {
        var s = HushSettings(); s.messageAlerts = false
        XCTAssertFalse(s.applyingFixedPolicy().messageAlerts)
        s.messageAlerts = true
        XCTAssertTrue(s.applyingFixedPolicy().messageAlerts)
    }

    /// An older install that switched every protection off gets the fixed policy
    /// on load, but keeps its message alerts choice.
    func testOldSavedTogglesAreOverriddenOnLoad() {
        let old = #"{"hideReels":false,"allowSingleReels":false,"hideExplore":false,"hideSuggested":false,"#
            + #""limitFeed":true,"feedLimit":7,"hideStories":true,"followingFeed":false,"messageAlerts":false,"hideAds":true}"#
        defaults.set(Data(old.utf8), forKey: HushSettings.storageKey)
        let s = HushSettings.load(from: defaults)
        assertFixed(s)
        XCTAssertFalse(s.messageAlerts)
        XCTAssertEqual(s.homeURL.absoluteString, "https://www.instagram.com/?variant=following")
    }

    func testSettingsStoreEnforcesAndRewritesOldPrefs() {
        let old = #"{"hideReels":false,"hideExplore":false,"hideSuggested":false,"hideStories":true,"#
            + #""allowSingleReels":false,"followingFeed":false,"messageAlerts":true}"#
        defaults.set(Data(old.utf8), forKey: HushSettings.storageKey)
        let store = SettingsStore(defaults: defaults)
        assertFixed(store.settings)
        XCTAssertTrue(store.settings.messageAlerts)
        // The stored data itself is rewritten, so the background task reads it too.
        assertFixed(HushSettings.loadSaved(from: defaults))
    }

    func testSettingsStoreCannotSwitchProtectionsOff() {
        let store = SettingsStore(defaults: defaults)
        store.settings.hideExplore = false
        store.settings.hideStories = true
        store.settings.followingFeed = false
        assertFixed(store.settings)
        assertFixed(HushSettings.loadSaved(from: defaults))
    }

    func testSettingsStoreSavesMessageAlertsChoice() {
        let store = SettingsStore(defaults: defaults)
        store.settings.messageAlerts = false
        XCTAssertFalse(HushSettings.load(from: defaults).messageAlerts)
        XCTAssertFalse(SettingsStore(defaults: defaults).settings.messageAlerts)
    }

    func testSaveLoadRoundTripOfRawValues() {
        var s = HushSettings()
        s.hideReels = false
        s.hideStories = true
        s.feedLimit = 7
        s.followingFeed = false
        s.save(to: defaults)
        XCTAssertEqual(HushSettings.loadSaved(from: defaults), s)
        var expected = HushSettings(); expected.feedLimit = 7
        XCTAssertEqual(HushSettings.load(from: defaults), expected)
    }

    func testCorruptDataFallsBackToDefaults() {
        defaults.set(Data("not json".utf8), forKey: HushSettings.storageKey)
        XCTAssertEqual(HushSettings.load(from: defaults), HushSettings())
    }

    /// Settings saved by an older version (missing newer keys) decode with defaults
    /// for the missing keys.
    func testMissingKeyKeepsSavedValues() {
        defaults.set(Data(#"{"messageAlerts":false,"feedLimit":7}"#.utf8), forKey: HushSettings.storageKey)
        var expected = HushSettings(); expected.messageAlerts = false; expected.feedLimit = 7
        XCTAssertEqual(HushSettings.load(from: defaults), expected)
    }

    func testJSONIsValidAndDecodesBack() throws {
        var s = HushSettings(); s.feedLimit = 33; s.hideExplore = false
        let data = Data(s.json.utf8)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(obj?["feedLimit"] as? Int, 33)
        XCTAssertEqual(obj?["hideExplore"] as? Bool, false)
        XCTAssertEqual(try JSONDecoder().decode(HushSettings.self, from: data), s)
    }

    func testJSONHasEveryKeyHushJSReads() throws {
        let obj = try JSONSerialization.jsonObject(with: Data(HushSettings().json.utf8)) as! [String: Any]
        for key in ["hideReels", "allowSingleReels", "hideExplore", "hideSuggested",
                    "limitFeed", "feedLimit", "hideStories", "followingFeed", "hideAds"] {
            XCTAssertNotNil(obj[key], key)
        }
    }

    func testHomeURLFollowsFollowingFeed() {
        var s = HushSettings()
        XCTAssertEqual(s.homeURL.absoluteString, "https://www.instagram.com/?variant=following")
        s.followingFeed = false
        XCTAssertEqual(s.homeURL.absoluteString, "https://www.instagram.com/")
    }
}
