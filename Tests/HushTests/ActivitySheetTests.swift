import XCTest
@testable import Hush

final class ActivitySheetTests: XCTestCase {
    private func url(_ s: String) -> URL { URL(string: s)! }

    func testActivityAndLoginStayInTheSheet() {
        XCTAssertFalse(ActivitySheet.leavesActivity(ActivitySheet.url))
        XCTAssertFalse(ActivitySheet.leavesActivity(url("https://www.instagram.com/notifications")))
        XCTAssertFalse(ActivitySheet.leavesActivity(url("https://www.instagram.com/accounts/login/")))
        XCTAssertFalse(ActivitySheet.leavesActivity(url("https://www.instagram.com/challenge/123/")))
        XCTAssertFalse(ActivitySheet.leavesActivity(url("https://www.instagram.com/")))
    }

    func testOpeningAPostOrProfileLeavesTheSheet() {
        XCTAssertTrue(ActivitySheet.leavesActivity(url("https://www.instagram.com/p/ABC123/")))
        XCTAssertTrue(ActivitySheet.leavesActivity(url("https://www.instagram.com/someone/")))
        XCTAssertTrue(ActivitySheet.leavesActivity(url("https://www.instagram.com/stories/someone/1/")))
    }

    func testOtherSitesNeverLeaveTheSheet() {
        XCTAssertFalse(ActivitySheet.leavesActivity(url("https://example.com/p/ABC123/")))
        XCTAssertFalse(ActivitySheet.leavesActivity(url("https://instagram.com.evil.example/p/1/")))
        XCTAssertFalse(ActivitySheet.leavesActivity(url("https://notinstagram.com/p/1/")))
    }

    func testOpenInHomeSelectsHome() {
        let t = TabsModel()
        t.selected = .messages
        t.openInHome(url("https://www.instagram.com/p/ABC123/"))
        let e = expectation(description: "main queue")
        DispatchQueue.main.async { e.fulfill() }
        wait(for: [e], timeout: 1)
        XCTAssertEqual(t.selected, .home)
        XCTAssertTrue(t.startURL(.home, settings: HushSettings()).path.hasPrefix("/p/ABC123"))
    }
}
