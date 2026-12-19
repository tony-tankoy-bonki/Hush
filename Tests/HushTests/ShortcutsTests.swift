import XCTest
@testable import Hush

final class ShortcutsTests: XCTestCase {
    override func setUp() {
        _ = ShortcutRouter.takePending()
    }

    override func tearDown() {
        _ = ShortcutRouter.takePending()
    }

    func testTabChoicesMatchTabs() {
        let choices: [HushTabChoice] = [.home, .messages, .profile]
        XCTAssertEqual(choices.map(\.rawValue), HushTab.allCases.map(\.rawValue))
        for tab in HushTab.allCases {
            XCTAssertEqual(HushTabChoice(rawValue: tab.rawValue)?.rawValue, tab.rawValue)
        }
    }

    func testRouterStoresAndClearsPending() {
        XCTAssertNil(ShortcutRouter.takePending())
        ShortcutRouter.remember("messages")
        XCTAssertEqual(ShortcutRouter.takePending(), "messages")
        XCTAssertNil(ShortcutRouter.takePending())
    }

    func testRouterOpenPostsTab() {
        let posted = expectation(forNotification: .hushOpenTab, object: nil) { note in
            (note.object as? String) == "profile"
        }
        ShortcutRouter.open("profile")
        wait(for: [posted], timeout: 1)
    }

    func testSentenceNoTime() {
        XCTAssertEqual(WeekInHushIntent.sentence(week: 0, today: 0),
                       "You haven’t spent any time in Hush this week.")
        XCTAssertEqual(WeekInHushIntent.sentence(week: 30, today: 30),
                       "You haven’t spent any time in Hush this week.")
    }

    func testSentenceMinutes() {
        XCTAssertEqual(WeekInHushIntent.sentence(week: 18 * 60, today: 30),
                       "You’ve spent 18 min in Hush this week, less than a minute today.")
    }

    func testSentenceHours() {
        XCTAssertEqual(WeekInHushIntent.sentence(week: 2 * 3600 + 10 * 60, today: 18 * 60),
                       "You’ve spent 2h 10m in Hush this week, 18 min today.")
    }
}
