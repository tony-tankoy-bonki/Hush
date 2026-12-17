import XCTest
@testable import InstaHush

final class HushSettingsTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "InstaHushTests.HushSettings"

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

    func testSaveLoadRoundTrip() {
        var s = HushSettings()
        s.hideReels = false
        s.hideStories = true
        s.feedLimit = 7
        s.followingFeed = false
        s.save(to: defaults)
        XCTAssertEqual(HushSettings.load(from: defaults), s)
    }

    func testCorruptDataFallsBackToDefaults() {
        defaults.set(Data("not json".utf8), forKey: HushSettings.storageKey)
        XCTAssertEqual(HushSettings.load(from: defaults), HushSettings())
    }

    /// Settings saved by an older version (missing newer keys) keep what the user
    /// chose; only the missing keys take their defaults.
    func testMissingKeyKeepsSavedValues() {
        defaults.set(Data(#"{"hideReels":false,"feedLimit":7}"#.utf8), forKey: HushSettings.storageKey)
        var expected = HushSettings(); expected.hideReels = false; expected.feedLimit = 7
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
