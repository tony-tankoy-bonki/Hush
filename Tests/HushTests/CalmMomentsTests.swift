import XCTest
@testable import Hush

final class CalmMomentsTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        suite = "hush.calm.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    // MARK: Review prompt

    func testNoRatingPromptInTheFirstDays() {
        XCTAssertFalse(ReviewPrompt.shouldAsk(daysUsed: 4, version: "1.0.0", now: now, defaults: defaults))
        XCTAssertTrue(ReviewPrompt.shouldAsk(daysUsed: 5, version: "1.0.0", now: now, defaults: defaults))
    }

    func testOncePerVersionAndNotTooOften() {
        ReviewPrompt.markAsked(version: "1.0.0", now: now, defaults: defaults)
        XCTAssertFalse(ReviewPrompt.shouldAsk(daysUsed: 30, version: "1.0.0", now: now.addingTimeInterval(200 * 86400), defaults: defaults))
        XCTAssertFalse(ReviewPrompt.shouldAsk(daysUsed: 30, version: "1.1.0", now: now.addingTimeInterval(30 * 86400), defaults: defaults))
        XCTAssertTrue(ReviewPrompt.shouldAsk(daysUsed: 30, version: "1.1.0", now: now.addingTimeInterval(121 * 86400), defaults: defaults))
    }

    // MARK: What's new

    func testShownOncePerVersionWithNotes() {
        defaults.set("0.1.0", forKey: WhatsNew.seenKey)
        XCTAssertNotNil(WhatsNew.itemsToShow(version: "1.0.0", defaults: defaults))
        WhatsNew.markCurrentSeen(version: "1.0.0", defaults: defaults)
        XCTAssertNil(WhatsNew.itemsToShow(version: "1.0.0", defaults: defaults))
    }

    func testNothingForVersionsWithoutNotes() {
        XCTAssertNil(WhatsNew.itemsToShow(version: "9.9.9", defaults: defaults))
    }

    func testNotesStayShort() {
        for (version, items) in WhatsNew.notes {
            XCTAssertLessThanOrEqual(items.count, 3, version)
        }
    }

    func testCurrentVersionHasNotes() {
        // Reminder to write "New in Hush" when the version changes (or leave it out on purpose).
        XCTAssertNotNil(WhatsNew.notes[WhatsNew.currentVersion], "No What's New notes for \(WhatsNew.currentVersion)")
    }
}
