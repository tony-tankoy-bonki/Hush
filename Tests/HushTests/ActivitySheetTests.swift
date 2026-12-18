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

    // MARK: Preloading

    func testRefreshesOnlyWhenOld() {
        let now = Date()
        XCTAssertTrue(ActivityPreloader.needsRefresh(lastLoad: nil, now: now), "never loaded")
        XCTAssertFalse(ActivityPreloader.needsRefresh(lastLoad: now, now: now))
        XCTAssertFalse(ActivityPreloader.needsRefresh(lastLoad: now.addingTimeInterval(-119), now: now))
        XCTAssertTrue(ActivityPreloader.needsRefresh(lastLoad: now.addingTimeInterval(-120), now: now))
        XCTAssertTrue(ActivityPreloader.needsRefresh(lastLoad: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(ActivityPreloader.needsRefresh(lastLoad: now.addingTimeInterval(60), now: now),
                      "the clock went back")
    }

    func testPreloaderStartsIdleAndPointsAtNotifications() {
        let p = ActivityPreloader()
        XCTAssertFalse(p.isStarted)
        XCTAssertFalse(p.isVisible)
        XCTAssertEqual(p.controller.rootURL, ActivitySheet.url)
    }

    func testRoutesAreIgnoredWhileTheSheetIsClosed() {
        let p = ActivityPreloader()
        var opened: [URL] = []
        p.onLeave = { opened.append($0) }
        p.controller.onRoute?(url("https://www.instagram.com/p/ABC123/"))
        XCTAssertTrue(opened.isEmpty, "the hidden page never opens anything in Home")
    }

    func testOnlyTheSheetsPreludeNamesTheSheet() {
        let tab = InstagramWebView.prelude(settingsJSON: "{}", rulesJSON: "{}", sheet: nil)
        XCTAssertTrue(tab.contains("window.__instahushNative = true;"))
        XCTAssertFalse(tab.contains("__instahushSheet"))
        let sheet = InstagramWebView.prelude(settingsJSON: "{}", rulesJSON: "{}", sheet: ActivitySheet.sheetName)
        XCTAssertTrue(sheet.contains("window.__instahushSheet = \"activity\";"))
        XCTAssertTrue(sheet.hasPrefix(tab), "same settings and rules as a tab")
        let odd = InstagramWebView.prelude(settingsJSON: "{}", rulesJSON: "{}", sheet: "a\"; alert(1); //")
        XCTAssertTrue(odd.contains("window.__instahushSheet = \"aalert\";"), "letters only")
    }

    func testCoordinatorKeepsItsSheet() {
        XCTAssertNil(InstagramWebView.Coordinator(settings: HushSettings(), onState: nil).sheet)
        XCTAssertEqual(InstagramWebView.Coordinator(settings: HushSettings(), onState: nil, sheet: "activity").sheet,
                       "activity")
    }

    func testPlusMenuActionsAreAllowed() {
        for kind in ["create", "createPost", "createStory", "activity"] {
            XCTAssertTrue(WebController.actions.contains(kind), kind)
        }
        XCTAssertFalse(WebController.actions.contains("alert(1)"))
    }
}
