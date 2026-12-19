import XCTest
@testable import Hush

final class URLBlockerTests: XCTestCase {
    let on = HushSettings()
    func u(_ s: String) -> URL { URL(string: s)! }

    func testBlocksReels() {
        for s in ["https://www.instagram.com/reels/", "https://www.instagram.com/reels/abc/",
                  "https://www.instagram.com/someone/reels/"] {
            XCTAssertTrue(URLBlocker.shouldBlock(url: u(s), settings: on), s)
        }
    }

    func testSingleReelAllowedByDefault() {
        XCTAssertFalse(URLBlocker.shouldBlock(url: u("https://www.instagram.com/reel/C123/"), settings: on))
        var strict = HushSettings(); strict.allowSingleReels = false
        XCTAssertTrue(URLBlocker.shouldBlock(url: u("https://www.instagram.com/reel/C123/"), settings: strict))
    }

    func testBlocksExploreButNotSearch() {
        XCTAssertTrue(URLBlocker.shouldBlock(url: u("https://www.instagram.com/explore/"), settings: on))
        XCTAssertFalse(URLBlocker.shouldBlock(url: u("https://www.instagram.com/explore/search/"), settings: on))
    }

    func testAllowsNormalPages() {
        for s in ["https://www.instagram.com/", "https://www.instagram.com/someone/",
                  "https://www.instagram.com/p/C123/", "https://www.instagram.com/direct/inbox/"] {
            XCTAssertFalse(URLBlocker.shouldBlock(url: u(s), settings: on), s)
        }
    }

    func testTogglesOff() {
        var off = HushSettings(); off.hideReels = false; off.hideExplore = false
        XCTAssertFalse(URLBlocker.shouldBlock(url: u("https://www.instagram.com/reels/"), settings: off))
        XCTAssertFalse(URLBlocker.shouldBlock(url: u("https://www.instagram.com/explore/"), settings: off))
    }

    func testOtherHostsIgnored() {
        XCTAssertFalse(URLBlocker.shouldBlock(url: u("https://example.com/reels/"), settings: on))
    }
}

// MARK: - Table-driven cases (added by the test thread)

final class URLBlockerTableTests: XCTestCase {
    private let on = HushSettings()

    private func check(_ cases: [String], _ settings: HushSettings, blocked: Bool,
                       file: StaticString = #filePath, line: UInt = #line) {
        for s in cases {
            guard let url = URL(string: s) else { XCTFail("bad URL \(s)", file: file, line: line); continue }
            XCTAssertEqual(URLBlocker.shouldBlock(url: url, settings: settings), blocked,
                           "\(s) expected \(blocked ? "blocked" : "allowed")", file: file, line: line)
        }
    }

    static let reelsFeed = [
        "https://www.instagram.com/reels",
        "https://www.instagram.com/reels/",
        "https://www.instagram.com/reels/C1abcDEF/",
        "https://m.instagram.com/reels/audio/123/",
        "https://instagram.com/reels/",
        "https://WWW.INSTAGRAM.COM/REELS/",
        "https://www.instagram.com/reels/?igsh=abc123",
        "https://www.instagram.com/reels#frag",
        "https://www.instagram.com/someuser/reels/",
        "https://www.instagram.com/someuser/reels",
        "https://www.instagram.com/some.user_1/reels/?hl=en",
    ]

    static let singleReels = [
        "https://www.instagram.com/reel/C1abcDEF",
        "https://www.instagram.com/reel/C1abcDEF/?igsh=abc123",
        "https://instagram.com/reel/XYZ/",
    ]

    static let explore = [
        "https://www.instagram.com/explore",
        "https://www.instagram.com/explore/",
        "https://www.instagram.com/explore/tags/cats/",
        "https://www.instagram.com/explore/locations/123/place/",
        "https://instagram.com/Explore/",
        "https://m.instagram.com/explore/?hl=en",
    ]

    static let alwaysAllowed = [
        "https://www.instagram.com/",
        "https://www.instagram.com",
        "https://instagram.com/",
        "https://www.instagram.com/?variant=following",
        "https://www.instagram.com/direct/inbox/",
        "https://www.instagram.com/direct/t/1234567890/",
        "https://www.instagram.com/accounts/login/",
        "https://www.instagram.com/accounts/login/?next=%2Freels%2F",
        "https://www.instagram.com/accounts/edit/",
        "https://www.instagram.com/p/C1abcDEF/",
        "https://www.instagram.com/p/C1abcDEF/?img_index=2",
        "https://www.instagram.com/someuser/",
        "https://www.instagram.com/someuser",
        "https://www.instagram.com/someuser/tagged/",
        "https://www.instagram.com/someuser/reels/abc/",  // deeper than the profile tab
        "https://www.instagram.com/explorer_dan/",        // username that starts with "explore"
        "https://www.instagram.com/reelsfan/",            // username that starts with "reels"
        "https://www.instagram.com/stories/someuser/123/",
        "https://www.instagram.com/explore/search/",
        "https://www.instagram.com/explore/search/keyword/?q=cats",
    ]

    static let foreignHosts = [
        "https://www.facebook.com/reels/",
        "https://example.com/explore/",
        "https://instagram.com.evil.example/reels/",
        "https://notinstagram.com/reels/",
        "about:blank",
    ]

    func testReelsFeedBlocked() { check(Self.reelsFeed, on, blocked: true) }
    func testSingleReelsAllowedByDefault() { check(Self.singleReels, on, blocked: false) }
    func testSingleReelsBlockedWhenStrict() {
        var s = on; s.allowSingleReels = false
        check(Self.singleReels, s, blocked: true)
    }
    func testExploreBlocked() { check(Self.explore, on, blocked: true) }
    func testAlwaysAllowed() { check(Self.alwaysAllowed, on, blocked: false) }
    func testForeignHostsNeverBlocked() { check(Self.foreignHosts, on, blocked: false) }

    func testReelsToggleOffAllowsEverythingReels() {
        var s = on; s.hideReels = false; s.allowSingleReels = false
        check(Self.reelsFeed + Self.singleReels, s, blocked: false)
        check(Self.explore, s, blocked: true) // Explore toggle is independent
    }

    func testExploreToggleOff() {
        var s = on; s.hideExplore = false
        check(Self.explore, s, blocked: false)
        check(Self.reelsFeed, s, blocked: true) // Reels toggle is independent
    }

    func testEverythingOffBlocksNothing() {
        var s = on; s.hideReels = false; s.hideExplore = false
        check(Self.reelsFeed + Self.singleReels + Self.explore + Self.alwaysAllowed, s, blocked: false)
    }

    func testPathOverloadMatchesURLOverload() {
        for s in Self.reelsFeed + Self.singleReels + Self.explore + Self.alwaysAllowed {
            let url = URL(string: s)!
            XCTAssertEqual(URLBlocker.shouldBlock(path: url.path, settings: on),
                           URLBlocker.shouldBlock(url: url, settings: on), s)
        }
        XCTAssertFalse(URLBlocker.shouldBlock(path: "", settings: on))
    }

    func testIsExternal() {
        for s in ["https://example.com/", "http://news.example.org/a", "https://instagram.com.evil.example/"] {
            XCTAssertTrue(URLBlocker.isExternal(URL(string: s)!), s)
        }
        for s in ["https://www.instagram.com/", "https://scontent.cdninstagram.com/x.jpg",
                  "https://www.facebook.com/login", "https://static.xx.fbcdn.net/a.js",
                  "about:blank", "mailto:a@example.com"] {
            XCTAssertFalse(URLBlocker.isExternal(URL(string: s)!), s)
        }
    }

    func testOtherAppSchemes() {
        for s in ["mailto:a@example.com", "tel:+15555550100", "sms:+15555550100", "facetime:a@example.com",
                  "facetime-audio:a@example.com", "maps:?q=Paris", "TEL:123"] {
            XCTAssertTrue(URLBlocker.opensInOtherApp(URL(string: s)!), s)
            XCTAssertFalse(URLBlocker.isExternal(URL(string: s)!), s)
        }
        for s in ["https://www.instagram.com/", "https://example.com/", "about:blank", "javascript:void(0)"] {
            XCTAssertFalse(URLBlocker.opensInOtherApp(URL(string: s)!), s)
        }
    }
}

/// Reels, posts and stories that friends (who don't use Hush) send in DMs
/// must still open with every hiding option on.
final class SharedInDMTests: XCTestCase {
    var allOn: HushSettings {
        var s = HushSettings()
        s.hideReels = true; s.hideExplore = true; s.hideSuggested = true
        s.limitFeed = true; s.hideStories = true
        return s
    }

    func testSharedItemsOpen() {
        for p in ["/reel/C0abc123XYZ/", "/p/C0abc123XYZ/", "/stories/someone/3141592653/",
                  "/stories/someone/", "/direct/inbox/", "/direct/t/1234567890/"] {
            XCTAssertFalse(URLBlocker.shouldBlock(url: URL(string: "https://www.instagram.com" + p)!, settings: allOn), p)
        }
    }

    func testReelsFeedStillBlocked() {
        XCTAssertTrue(URLBlocker.shouldBlock(url: URL(string: "https://www.instagram.com/reels/C0abc123XYZ/")!, settings: allOn))
        XCTAssertTrue(URLBlocker.shouldBlock(url: URL(string: "https://www.instagram.com/reels/")!, settings: allOn))
    }

    func testBlockSharedReelsOption() {
        var s = allOn; s.allowSingleReels = false
        XCTAssertTrue(URLBlocker.shouldBlock(url: URL(string: "https://www.instagram.com/reel/C0abc123XYZ/")!, settings: s))
        XCTAssertFalse(URLBlocker.shouldBlock(url: URL(string: "https://www.instagram.com/p/C0abc123XYZ/")!, settings: s))
    }
}
