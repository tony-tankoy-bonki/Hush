import XCTest
@testable import Hush

final class UsageTrackerTests: XCTestCase {
    private var cal: Calendar!
    private var defaults: UserDefaults!
    private var suite: String!
    private var clock: Date!

    override func setUp() {
        super.setUp()
        cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        cal.locale = Locale(identifier: "en_US")
        cal.firstWeekday = 2
        suite = "hush.usage.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        clock = date(2026, 12, 18, 10, 0)   // a Friday
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func makeTracker() -> UsageTracker {
        UsageTracker(defaults: defaults, now: { [unowned self] in self.clock }, calendar: cal, usesTimer: false)
    }

    private func advance(_ seconds: TimeInterval) { clock = clock.addingTimeInterval(seconds) }

    func testCountsForegroundTimeToday() {
        let t = makeTracker()
        t.start(); advance(18 * 60); t.stop()
        XCTAssertEqual(t.todaySeconds, 18 * 60, accuracy: 0.5)
        XCTAssertEqual(t.weekSeconds, 18 * 60, accuracy: 0.5)
    }

    /// Inactive (Control Center, a call) only pauses counting; the widget
    /// redraws once, when Hush goes to the background.
    func testPauseStopsCountingAndWidgetRedrawsOnlyOnStop() {
        let t = makeTracker()
        t.start(); advance(60); t.pause()
        XCTAssertFalse(t.isRunning)
        XCTAssertTrue(t.widgetNeedsReload)
        advance(600)                       // inactive time isn't counted
        t.start(); advance(60); t.pause()
        t.stop()                           // background after inactive
        XCTAssertFalse(t.widgetNeedsReload)
        XCTAssertEqual(t.todaySeconds, 120, accuracy: 0.5)
        t.stop()                           // nothing new: no redraw asked
        XCTAssertFalse(t.widgetNeedsReload)
    }

    func testTimeOutsideForegroundIsNotCounted() {
        let t = makeTracker()
        t.start(); advance(60); t.stop()
        advance(3600)
        t.start(); advance(60); t.stop()
        XCTAssertEqual(t.todaySeconds, 120, accuracy: 0.5)
    }

    func testStartTwiceDoesNotDoubleCount() {
        let t = makeTracker()
        t.start(); advance(60); t.start(); advance(60); t.stop()
        XCTAssertEqual(t.todaySeconds, 120, accuracy: 0.5)
    }

    func testTickSavesAndSurvivesRelaunch() {
        let t = makeTracker()
        t.start(); advance(120); t.tick()
        let relaunched = makeTracker()   // the app was killed without stop()
        XCTAssertEqual(relaunched.todaySeconds, 120, accuracy: 0.5)
    }

    func testMidnightSplitsAcrossTwoDays() {
        clock = date(2026, 12, 17, 23, 50)
        let t = makeTracker()
        t.start(); advance(20 * 60); t.stop()
        let days = t.lastSevenDays()
        XCTAssertEqual(days[5].seconds, 10 * 60, accuracy: 0.5, "yesterday")
        XCTAssertEqual(days[6].seconds, 10 * 60, accuracy: 0.5, "today")
    }

    func testDayRolloverStartsTodayAtZero() {
        let t = makeTracker()
        t.start(); advance(300); t.stop()
        clock = date(2026, 12, 19, 9, 0)
        XCTAssertEqual(t.todaySeconds, 0)
        XCTAssertEqual(t.lastSevenDays()[5].seconds, 300, accuracy: 0.5)
    }

    func testSevenDayWindowIncludesZeroDaysOldestFirstEndingToday() {
        let t = makeTracker()
        t.start(); advance(600); t.stop()
        let days = t.lastSevenDays()
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.map(\.isToday), [false, false, false, false, false, false, true])
        XCTAssertEqual(days.map(\.seconds).dropLast().reduce(0, +), 0)
        XCTAssertEqual(days.map(\.initial), ["S", "S", "M", "T", "W", "T", "F"])
        XCTAssertEqual(days.last?.name, "Friday")
        XCTAssertEqual(days.first?.name, "Saturday")
    }

    func testWeekExcludesDaysOlderThanSeven() {
        defaults.set(["2026-12-10": 3600.0, "2026-12-12": 600.0], forKey: UsageTracker.storageKey)
        let t = makeTracker()   // Dec 12 is the oldest of the 7 days ending Dec 18
        XCTAssertEqual(t.weekSeconds, 600, accuracy: 0.5)
    }

    func testFormatting() {
        XCTAssertEqual(UsageTracker.format(0), "Less than a minute")
        XCTAssertEqual(UsageTracker.format(59), "Less than a minute")
        XCTAssertEqual(UsageTracker.format(60), "1 min")
        XCTAssertEqual(UsageTracker.format(18 * 60 + 30), "18 min")
        XCTAssertEqual(UsageTracker.format(59 * 60 + 59), "59 min")
        XCTAssertEqual(UsageTracker.format(3600), "1h")
        XCTAssertEqual(UsageTracker.format(2 * 3600 + 10 * 60), "2h 10m")
        XCTAssertEqual(UsageTracker.format(-5), "Less than a minute")
        XCTAssertEqual(UsageTracker.format(.nan), "Less than a minute")
    }

    func testSummaryLine() {
        defaults.set(["2026-12-18": 18 * 60.0, "2026-12-16": 112 * 60.0], forKey: UsageTracker.storageKey)
        XCTAssertEqual(makeTracker().summaryLine, "Today 18 min · This week 2h 10m")
    }

    func testPrunesToThirtyDays() {
        defaults.set(["2026-11-18": 100.0,   // 30 days back: dropped
                      "2026-11-19": 200.0,   // 29 days back: kept
                      "2026-12-18": 300.0], forKey: UsageTracker.storageKey)
        let t = makeTracker()
        t.start(); advance(60); t.stop()
        let saved = defaults.dictionary(forKey: UsageTracker.storageKey) as? [String: Double]
        XCTAssertEqual(Set(saved?.keys.map { $0 } ?? []), ["2026-11-19", "2026-12-18"])
    }

    func testGapOverTwelveHoursIsIgnored() {
        let t = makeTracker()
        t.start(); advance(13 * 3600); t.tick()
        XCTAssertEqual(t.todaySeconds, 0)
        advance(60); t.stop()   // counting resumes from the ignored mark
        XCTAssertEqual(t.todaySeconds, 60, accuracy: 0.5)
    }

    func testSingleSessionIsCappedAtSixHours() {
        let t = makeTracker()
        t.start()
        for _ in 0..<8 { advance(3600); t.tick() }   // 8 hours of hourly ticks
        t.stop()
        XCTAssertEqual(t.todaySeconds, 6 * 3600, accuracy: 0.5)
    }

    func testCapResetsForTheNextSession() {
        let t = makeTracker()
        t.start(); for _ in 0..<7 { advance(3600); t.tick() }; t.stop()
        t.start(); advance(600); t.stop()
        XCTAssertEqual(t.todaySeconds, 6 * 3600 + 600, accuracy: 0.5)
    }

    func testBackwardClockCountsNothingAndRecovers() {
        let t = makeTracker()
        t.start(); advance(-3600); t.tick()
        XCTAssertEqual(t.todaySeconds, 0)
        advance(120); t.stop()
        XCTAssertEqual(t.todaySeconds, 120, accuracy: 0.5)
    }

    func testBadStoredValuesAreClamped() {
        defaults.set(["2026-12-18": 999_999.0, "2026-12-17": -50.0, "2026-12-16": 0.0],
                     forKey: UsageTracker.storageKey)
        let t = makeTracker()
        XCTAssertEqual(t.todaySeconds, 24 * 3600)
        XCTAssertEqual(t.lastSevenDays()[5].seconds, 0)
    }

    func testStopWithoutStartIsHarmless() {
        let t = makeTracker()
        t.stop(); t.tick()
        XCTAssertEqual(t.todaySeconds, 0)
        XCTAssertFalse(t.isRunning)
    }

    // MARK: Widget mirror

    func testMirrorGetsTheSameNumbersForTheWidget() {
        let mirrorSuite = "hush.usage.mirror.\(UUID().uuidString)"
        let mirror = UserDefaults(suiteName: mirrorSuite)!
        defer { mirror.removePersistentDomain(forName: mirrorSuite) }
        let t = UsageTracker(defaults: defaults, now: { [unowned self] in self.clock }, calendar: cal,
                             usesTimer: false, mirror: mirror)
        t.start(); advance(25 * 60); t.stop()
        // The widget builds its own tracker on the mirror and sees the same week.
        let widgetView = UsageTracker(defaults: mirror, now: { [unowned self] in self.clock }, calendar: cal, usesTimer: false)
        XCTAssertEqual(widgetView.todaySeconds, 25 * 60, accuracy: 0.5)
        XCTAssertEqual(widgetView.weekSeconds, t.weekSeconds, accuracy: 0.5)
    }

    func testMirrorIsFilledOnLaunchFromExistingHistory() {
        let t = makeTracker()
        t.start(); advance(10 * 60); t.stop()
        let mirrorSuite = "hush.usage.mirror.\(UUID().uuidString)"
        let mirror = UserDefaults(suiteName: mirrorSuite)!
        defer { mirror.removePersistentDomain(forName: mirrorSuite) }
        _ = UsageTracker(defaults: defaults, now: { [unowned self] in self.clock }, calendar: cal,
                         usesTimer: false, mirror: mirror)
        XCTAssertNotNil(mirror.dictionary(forKey: UsageTracker.storageKey))
    }

    func testAppGroupIsReadFromSideloadProfile() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>Entitlements</key><dict>
        <key>com.apple.security.application-groups</key>
        <array><string>group.com.tankoybonki.hush.ABCDE12345</string></array>
        </dict></dict></plist>
        """
        // Real profiles wrap the plist in signed binary data.
        var data = Data([0x30, 0x80, 0x06, 0x09, 0x00])
        data.append(Data(xml.utf8))
        data.append(Data([0x00, 0x00, 0xA0]))
        XCTAssertEqual(AppGroup.group(fromProvision: data), "group.com.tankoybonki.hush.ABCDE12345")
        XCTAssertNil(AppGroup.group(fromProvision: Data("not a profile".utf8)))
    }

    // MARK: Supporter helpers

    func testDaysUsedCountsDaysWithAtLeastAMinute() {
        let t = makeTracker()
        t.start(); advance(5 * 60); t.stop()
        advance(24 * 3600)
        t.start(); advance(30); t.stop()       // under a minute: doesn't count
        advance(24 * 3600)
        t.start(); advance(2 * 60); t.stop()
        XCTAssertEqual(t.daysUsed, 2)
    }

    func testFourWeekTotal() {
        let t = makeTracker()
        t.start(); advance(10 * 60); t.stop()
        advance(10 * 24 * 3600)
        t.start(); advance(20 * 60); t.stop()
        XCTAssertEqual(t.seconds(lastDays: 28), 30 * 60, accuracy: 0.5)
        XCTAssertEqual(t.seconds(lastDays: 7), 20 * 60, accuracy: 0.5)
    }
}
