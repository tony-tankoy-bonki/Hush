import XCTest
@testable import InstaHush

/// DM alerts against hand-built inbox responses (see Fixtures/inbox/README.md).
/// Covers things sent by friends who don't use InstaHush.
final class InboxFixtureTests: XCTestCase {
    static let viewer = "17841400000000001"
    static let friendThread = "340282366841710300949128100000000001"

    func fixture(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/inbox/\(name).json")
        return try Data(contentsOf: url)
    }

    func inbox(_ name: String) throws -> Inbox {
        try XCTUnwrap(InboxParser.parse(try fixture(name)), "\(name) did not parse")
    }

    var allHidingOn: HushSettings {
        var s = HushSettings()
        s.hideReels = true; s.hideExplore = true; s.hideSuggested = true
        s.limitFeed = true; s.hideStories = true; s.allowSingleReels = false
        return s
    }

    // MARK: Things friends send

    func testEachShareFromANonUserAlertsOnceWithTheRightText() throws {
        let expected = [
            "share_reel": "Sent you a reel",
            "share_xma_reel": "Sent you a reel",
            "share_post": "Sent you a post",
            "share_story": "Sent you a story",
            "share_story_reply": "Sent you a story",
            "share_voice": "Sent a voice message",
        ]
        for (name, body) in expected {
            let ib = try inbox(name)
            XCTAssertEqual(ib.viewerID, Self.viewer, name)
            XCTAssertEqual(ib.unreadCount, 1, name)
            // Not the first check: something was remembered before this message arrived.
            let plan = AlertPlanner.step(inbox: ib, alerted: [Self.friendThread: "2000000000000000001"])
            XCTAssertEqual(plan.post.count, 1, name)
            XCTAssertEqual(plan.post.first?.body, body, name)
            XCTAssertEqual(plan.post.first?.title, "friend_no_app", name)
        }
    }

    func testTappingAnAlertOpensTheChatEvenWithAllHidingOn() throws {
        let alert = try XCTUnwrap(AlertPlanner.newAlerts(inbox: try inbox("share_reel"), alerted: [:]).first)
        let url = try XCTUnwrap(URL(string: "https://www.instagram.com/direct/t/\(alert.threadID)/"))
        XCTAssertFalse(URLBlocker.shouldBlock(url: url, settings: allHidingOn))
        XCTAssertFalse(URLBlocker.shouldBlock(url: url, settings: HushSettings()))
    }

    // MARK: When to alert

    func testFirstCheckRemembersEverythingAndAlertsNothing() throws {
        let ib = try inbox("mixed")
        let plan = AlertPlanner.step(inbox: ib, alerted: [:])
        XCTAssertTrue(plan.post.isEmpty)
        XCTAssertEqual(plan.alerted.count, ib.threads.count)
    }

    func testNewMessageAfterFirstCheckAlertsExactlyOnce() throws {
        let seeded = AlertPlanner.step(inbox: try inbox("mixed"), alerted: [:]).alerted
        let next = AlertPlanner.step(inbox: try inbox("mixed_new_group_message"), alerted: seeded)
        XCTAssertEqual(next.post.map(\.body), ["I'm in"])
        XCTAssertEqual(next.post.first?.title, "Weekend crew")
        // Same inbox again: nothing new.
        let again = AlertPlanner.step(inbox: try inbox("mixed_new_group_message"), alerted: next.alerted)
        XCTAssertTrue(again.post.isEmpty)
    }

    func testMixedInboxReadState() throws {
        let ib = try inbox("mixed")
        let byID = Dictionary(uniqueKeysWithValues: ib.threads.map { ($0.threadID.suffix(2), $0) })
        XCTAssertEqual(byID["10"]?.isUnread, true, "reel from a friend")
        XCTAssertEqual(byID["11"]?.isUnread, true, "group message")
        XCTAssertEqual(byID["12"]?.isUnread, false, "my own last message")
        XCTAssertEqual(byID["14"]?.isUnread, false, "already seen")
        XCTAssertEqual(byID["13"]?.isMuted, true)
        XCTAssertEqual(ib.unreadCount, 3, "badge counts unread chats, muted included")
    }

    func testOwnMessageAndMutedChatNeverAlert() throws {
        let alerts = AlertPlanner.newAlerts(inbox: try inbox("mixed"), alerted: ["x": "y"])
        let ids = Set(alerts.map { String($0.threadID.suffix(2)) })
        XCTAssertFalse(ids.contains("12"), "own message")
        XCTAssertFalse(ids.contains("13"), "muted chat")
        XCTAssertEqual(ids, ["10", "11"])
    }

    func testGroupWithoutNameUsesAMemberName() throws {
        let ib = try inbox("mixed")
        XCTAssertEqual(ib.threads.first { $0.threadID.hasSuffix("11") }?.title, "Weekend crew")
        XCTAssertEqual(ib.threads.first { $0.threadID.hasSuffix("10") }?.title, "friend_no_app")
    }

    /// Current behaviour: a message request (pending) alerts like any chat.
    func testMessageRequestCurrentlyAlerts() throws {
        let alerts = AlertPlanner.newAlerts(inbox: try inbox("message_request"), alerted: ["x": "y"])
        XCTAssertEqual(alerts.map(\.title), ["stranger"])
    }

    // MARK: Odd input

    func testIDsAsStringsOrNumbersBothWork() throws {
        let ib = try inbox("pk_as_string")
        XCTAssertEqual(ib.viewerID, Self.viewer)
        XCTAssertEqual(ib.threads.first?.lastSenderID, "17841400000000002")
        XCTAssertEqual(ib.unreadCount, 1)
    }

    func testMissingOptionalFieldsDoNotCrash() throws {
        let ib = try inbox("missing_fields")
        XCTAssertEqual(ib.viewerID, Self.viewer, "falls back to pk_id")
        let t = try XCTUnwrap(ib.threads.first)
        XCTAssertEqual(t.lastItemID, "i-min", "falls back to items[0]")
        XCTAssertEqual(t.title, "New message", "no users, no title")
        XCTAssertFalse(t.isUnread, "no read markers: treated as read rather than guessed")
    }

    func testEmptyInbox() throws {
        let ib = try inbox("empty")
        XCTAssertTrue(ib.threads.isEmpty)
        XCTAssertEqual(ib.unreadCount, 0)
        XCTAssertTrue(AlertPlanner.step(inbox: ib, alerted: [:]).post.isEmpty)
    }

    func testMalformedOrLoggedOutResponsesAreIgnored() throws {
        XCTAssertNil(InboxParser.parse(try fixture("malformed")))
        XCTAssertNil(InboxParser.parse(try fixture("logged_out")))
        XCTAssertNil(InboxParser.parse(Data()))
    }

    func testLongTextIsTrimmedForTheAlert() {
        let t = DMThread(threadID: "t", title: "a", lastItemID: "i", lastSenderID: "s",
                         lastItemType: "text", lastText: String(repeating: "x", count: 500), isUnread: true)
        XCTAssertEqual(AlertPlanner.body(for: t).count, 140)
    }
}
