import XCTest
@testable import Hush

final class NoticeTests: XCTestCase {
    private let suite = "NoticeTests"
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        UserDefaults.standard.removeObject(forKey: "profilePath")
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func settle() {
        let e = expectation(description: "main queue")
        DispatchQueue.main.async { e.fulfill() }
        wait(for: [e], timeout: 1)
    }

    func testNotShownToSomeoneWhoNeverSignedIn() {
        let rule = SignOutNoticeRule(defaults: defaults)
        XCTAssertFalse(rule.shouldShow(after: PageState(loggedOut: true)))
    }

    func testShownOncePerSignOut() {
        let rule = SignOutNoticeRule(defaults: defaults)
        XCTAssertFalse(rule.shouldShow(after: PageState(loggedIn: true)))
        XCTAssertTrue(rule.shouldShow(after: PageState(loggedOut: true)))
        XCTAssertFalse(rule.shouldShow(after: PageState(loggedOut: true)), "once")
        XCTAssertFalse(rule.shouldShow(after: PageState()), "neither state")
        // Sign in again, then out again: shown again.
        XCTAssertFalse(rule.shouldShow(after: PageState(loggedIn: true)))
        XCTAssertTrue(rule.shouldShow(after: PageState(loggedOut: true)))
    }

    func testOncePerSignOutAcrossLaunches() {
        XCTAssertFalse(SignOutNoticeRule(defaults: defaults).shouldShow(after: PageState(loggedIn: true)))
        XCTAssertTrue(SignOutNoticeRule(defaults: defaults).shouldShow(after: PageState(loggedOut: true)))
        XCTAssertFalse(SignOutNoticeRule(defaults: defaults).shouldShow(after: PageState(loggedOut: true)))
    }

    func testTabsShowAndClearTheSignedOutNotice() {
        let t = TabsModel()
        t.noticeRule = SignOutNoticeRule(defaults: defaults)
        t.update(PageState(loggedIn: true, profilePath: "/someone/"))
        settle()
        XCTAssertNil(t.notice)
        t.update(PageState(loggedOut: true))
        settle()
        XCTAssertEqual(t.notice, .signedOut)
        t.dismissNotice()
        XCTAssertNil(t.notice)
        t.update(PageState(loggedOut: true))
        settle()
        XCTAssertNil(t.notice, "closed stays closed")
    }

    func testSigningInClearsTheNotice() {
        let t = TabsModel()
        t.noticeRule = SignOutNoticeRule(defaults: defaults)
        t.update(PageState(loggedIn: true))
        settle()
        t.update(PageState(loggedOut: true))
        settle()
        XCTAssertEqual(t.notice, .signedOut)
        t.update(PageState(loggedIn: true))
        settle()
        XCTAssertNil(t.notice)
    }

    func testNoticeTextIsCalmAndSaysHush() {
        XCTAssertEqual(NoticeKind.signedOut.title, "You're signed out")
        XCTAssertEqual(NoticeKind.signedOut.message, "Sign in to Instagram below to pick up where you left off.")
        XCTAssertTrue(NoticeKind.layoutChanged.message.contains("Hush"))
        for kind in [NoticeKind.signedOut, .layoutChanged] {
            XCTAssertFalse(kind.title.contains("InstaHush") || kind.message.contains("InstaHush"))
        }
    }
}
