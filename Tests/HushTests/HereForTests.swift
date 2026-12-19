import XCTest
@testable import Hush

final class HereForTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var calendar = Calendar(identifier: .gregorian)
    /// 2027-01-15 08:00 UTC (08:00 in London).
    private let morning = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        suite = "hush.herefor.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func should(_ date: Date) -> Bool {
        HereFor.shouldShow(now: date, calendar: calendar, defaults: defaults)
    }

    func testNotOnTheFirstDay() {
        XCTAssertFalse(should(morning))
        XCTAssertFalse(should(morning.addingTimeInterval(3 * 3600)))
    }

    func testOnceADay() {
        _ = should(morning) // first day: records the day only
        let tomorrow = morning.addingTimeInterval(24 * 3600)
        XCTAssertTrue(should(tomorrow))
        HereFor.markShown(now: tomorrow, calendar: calendar, defaults: defaults)
        XCTAssertFalse(should(tomorrow.addingTimeInterval(60)))
        XCTAssertFalse(should(tomorrow.addingTimeInterval(10 * 3600)))
        XCTAssertTrue(should(tomorrow.addingTimeInterval(24 * 3600)))
    }

    func testNewDayStartsAtLocalMidnight() {
        HereFor.markShown(now: morning, calendar: calendar, defaults: defaults)
        let start = calendar.startOfDay(for: morning)
        XCTAssertFalse(should(start.addingTimeInterval(24 * 3600 - 1)))
        XCTAssertTrue(should(start.addingTimeInterval(24 * 3600)))
    }

    func testDayString() {
        XCTAssertEqual(HereFor.dayString(morning, calendar: calendar), "2027-01-15")
    }
}
