import XCTest
@testable import InstaHush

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
