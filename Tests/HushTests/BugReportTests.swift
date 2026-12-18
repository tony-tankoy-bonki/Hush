import XCTest
@testable import Hush

final class BugReportTests: XCTestCase {
    private let device = BugReport.DeviceInfo(appVersion: "1.2.3", build: "45",
                                              systemVersion: "17.4.1", model: "iPhone15,2")

    private func report(_ wrong: String, _ doing: String = "") -> BugReport {
        BugReport(whatWentWrong: wrong, whatWereYouDoing: doing, device: device)
    }

    /// The whole body, so nothing beyond the user's text and the four device facts
    /// can sneak in.
    func testBodyContainsExactlyTheTextAndDeviceFacts() {
        XCTAssertEqual(report("  The chat froze  \n", " Opening a chat ").body, """
        What went wrong:
        The chat froze

        What I was doing:
        Opening a chat

        App version: 1.2.3 (build 45)
        iOS version: 17.4.1
        iPhone model: iPhone15,2
        """)
    }

    func testOptionalSectionIsLeftOutWhenEmpty() {
        let body = report("Blank screen", "   \n ").body
        XCTAssertFalse(body.contains("What I was doing"))
        XCTAssertEqual(body, "What went wrong:\nBlank screen\n\nApp version: 1.2.3 (build 45)\niOS version: 17.4.1\niPhone model: iPhone15,2")
    }

    func testBodyHasNothingElse() {
        let body = report("x").body
        let lines = body.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, ["What went wrong:", "x",
                               "App version: 1.2.3 (build 45)", "iOS version: 17.4.1", "iPhone model: iPhone15,2"])
        for word in ["cookie", "session", "user", "http", "instagram", "@"] {
            XCTAssertFalse(body.lowercased().contains(word), word)
        }
    }

    func testCanSendNeedsADescription() {
        XCTAssertFalse(report("").canSend)
        XCTAssertFalse(report("  \n\t ", "doing something").canSend)
        XCTAssertTrue(report("Broken").canSend)
    }

    func testTitleUsesFirstLineAndIsShort() {
        XCTAssertEqual(report("  Tabs vanish\nafter login").title, "Bug: Tabs vanish")
        XCTAssertEqual(report("").title, "Bug: Report")
        let long = report(String(repeating: "a", count: 300)).title
        XCTAssertLessThanOrEqual(long.count, "Bug: ".count + 80)
        XCTAssertTrue(long.hasSuffix("…"))
    }

    func testIssueURLIsEncodedAndDecodesBack() throws {
        let r = report("Tap + & # = ? 100% wrong\nsecond line", "café ☕️")
        let url = r.githubIssueURL()
        let s = url.absoluteString
        XCTAssertTrue(s.hasPrefix("https://github.com/tony-tankoy-bonki/InstaHush/issues/new?title="))
        XCTAssertTrue(s.contains("%2B"), "plus must be encoded, or GitHub reads it as a space")
        XCTAssertTrue(s.contains("%26"))
        XCTAssertTrue(s.contains("%23"))
        XCTAssertTrue(s.contains("%0A"))
        XCTAssertFalse(s.contains(" "))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.map(\.name), ["title", "body"])
        XCTAssertEqual(items.first { $0.name == "title" }?.value, r.title)
        XCTAssertEqual(items.first { $0.name == "body" }?.value, r.body)
    }

    func testLongReportIsTruncatedButKeepsDeviceFacts() throws {
        let r = report(String(repeating: "Something went wrong. ", count: 2000),
                       String(repeating: "ü", count: 3000))
        let url = r.githubIssueURL()
        XCTAssertLessThanOrEqual(url.absoluteString.count, BugReport.maxIssueURLLength)
        XCTAssertGreaterThan(url.absoluteString.count, BugReport.maxIssueURLLength - 200, "uses most of the room")
        let body = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "body" }?.value)
        XCTAssertTrue(body.contains("…"))
        XCTAssertTrue(body.hasSuffix("App version: 1.2.3 (build 45)\niOS version: 17.4.1\niPhone model: iPhone15,2"))
    }

    func testShortReportIsNotTruncated() {
        let r = report("Short")
        XCTAssertFalse(r.githubIssueURL().absoluteString.contains(BugReport.encode("…")))
    }

    func testVersionLabel() {
        XCTAssertEqual(device.versionLabel, "Version 1.2.3 (build 45)")
    }

    func testCurrentDeviceInfoIsFilledIn() {
        let d = BugReport.DeviceInfo.current
        XCTAssertFalse(d.appVersion.isEmpty)
        XCTAssertFalse(d.build.isEmpty)
        XCTAssertTrue(d.systemVersion.first?.isNumber ?? false)
        XCTAssertFalse(d.model.isEmpty)
        XCTAssertNotEqual(d.model, "unknown")
    }

    func testNoSupportEmailUntilTheOwnerChoosesOne() {
        // Reports fall back to GitHub until an address is set on purpose.
        if let email = BugReport.supportEmail { XCTAssertTrue(email.contains("@")) }
    }
}
