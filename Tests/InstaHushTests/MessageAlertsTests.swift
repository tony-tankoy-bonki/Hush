import XCTest
@testable import InstaHush

final class MessageAlertsTests: XCTestCase {
    // Shaped like Instagram web's direct_v2/inbox response (trimmed).
    let json = """
    {"viewer": {"pk": 100, "username": "me"},
     "inbox": {"threads": [
       {"thread_id": "t1", "thread_title": "", "users": [{"pk": 200, "username": "friend"}], "read_state": 1,
        "last_permanent_item": {"item_id": "i1", "user_id": 200, "item_type": "clip"}},
       {"thread_id": "t2", "thread_title": "Group", "users": [], "read_state": 0,
        "last_seen_at": {"100": {"item_id": "old"}},
        "last_permanent_item": {"item_id": "i2", "user_id": 300, "item_type": "text", "text": "hey"}},
       {"thread_id": "t3", "users": [{"pk": 400, "username": "bob"}], "read_state": 1,
        "last_permanent_item": {"item_id": "i3", "user_id": 100, "item_type": "text", "text": "mine"}},
       {"thread_id": "t4", "users": [{"pk": 500, "username": "amy"}], "read_state": 0,
        "last_seen_at": {"100": {"item_id": "i4"}},
        "last_permanent_item": {"item_id": "i4", "user_id": 500, "item_type": "text", "text": "seen"}}
     ]}}
    """.data(using: .utf8)!

    func testParsesUnread() throws {
        let inbox = try XCTUnwrap(InboxParser.parse(json))
        XCTAssertEqual(inbox.viewerID, "100")
        XCTAssertEqual(inbox.threads.map(\.isUnread), [true, true, false, false])
        XCTAssertEqual(inbox.unreadCount, 2)
        XCTAssertEqual(inbox.threads[0].title, "friend")
        XCTAssertEqual(inbox.threads[1].title, "Group")
    }

    func testReelFromNonUserMakesAlert() throws {
        let inbox = try XCTUnwrap(InboxParser.parse(json))
        let alerts = AlertPlanner.newAlerts(inbox: inbox, alerted: [:])
        XCTAssertEqual(alerts.first, .init(threadID: "t1", itemID: "i1", title: "friend", body: "Sent you a reel"))
        XCTAssertEqual(alerts.last?.body, "hey")
    }

    func testNoDuplicateAlerts() throws {
        let inbox = try XCTUnwrap(InboxParser.parse(json))
        XCTAssertTrue(AlertPlanner.newAlerts(inbox: inbox, alerted: ["t1": "i1", "t2": "i2"]).isEmpty)
    }

    func testGarbageIsIgnored() {
        XCTAssertNil(InboxParser.parse(Data("<html>login</html>".utf8)))
    }

    func testChatLinkIsNotBlocked() {
        var all = HushSettings(); all.hideStories = true; all.allowSingleReels = false
        XCTAssertFalse(URLBlocker.shouldBlock(url: URL(string: "https://www.instagram.com/direct/t/t1/")!, settings: all))
    }
}
