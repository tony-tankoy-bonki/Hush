import XCTest
@testable import Hush

final class CrashReportsTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private var crashes: CrashReports!

    private let device = BugReport.DeviceInfo(appVersion: "1.2.3", build: "45",
                                              systemVersion: "17.4.1", model: "iPhone15,2")
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        suite = "hush.crashes.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        crashes = CrashReports(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    /// The shape MXCallStackTree.jsonRepresentation() documents: the first root
    /// frame is where the thread was, subFrames lead to its callers.
    private let fixture = """
    {
      "callStackPerThread": true,
      "callStacks": [
        {
          "threadAttributed": false,
          "callStackRootFrames": [
            {"binaryName": "libsystem_kernel.dylib", "binaryUUID": "00000000-0000-0000-0000-000000000001",
             "address": 7000000000, "offsetIntoBinaryTextSegment": 4096, "sampleCount": 1}
          ]
        },
        {
          "threadAttributed": true,
          "callStackRootFrames": [
            {
              "binaryName": "Hush",
              "binaryUUID": "70B89F27-1634-3580-A695-57CDB41D7743",
              "address": 4295000000,
              "offsetIntoBinaryTextSegment": 123456,
              "sampleCount": 1,
              "subFrames": [
                {
                  "binaryName": "SwiftUI",
                  "binaryUUID": "11111111-2222-3333-4444-555555555555",
                  "address": 6500000000,
                  "offsetIntoBinaryTextSegment": 2748,
                  "sampleCount": 1,
                  "subFrames": [
                    {
                      "binaryName": "UIKitCore",
                      "binaryUUID": "66666666-7777-8888-9999-000000000000",
                      "address": 6600000000,
                      "offsetIntoBinaryTextSegment": 255,
                      "sampleCount": 1
                    }
                  ]
                }
              ]
            }
          ]
        }
      ]
    }
    """

    private func summary(daysAgo: Double, reason: String? = "Namespace SIGNAL, Code 11",
                         frames: [String] = ["Hush +0x1e240", "SwiftUI +0xabc"]) -> CrashSummary {
        CrashSummary(date: now.addingTimeInterval(-daysAgo * 86400), appVersion: "45",
                     exceptionType: 1, exceptionCode: 0, signal: 11,
                     terminationReason: reason, frames: frames)
    }

    // MARK: Parsing

    func testFramesComeFromTheAttributedThreadInOrder() {
        let frames = CrashReports.frames(fromCallStackJSON: Data(fixture.utf8))
        XCTAssertEqual(frames, ["Hush +0x1e240", "SwiftUI +0xabc", "UIKitCore +0xff"])
    }

    func testFramesAreLimited() {
        XCTAssertEqual(CrashReports.frames(fromCallStackJSON: Data(fixture.utf8), limit: 2),
                       ["Hush +0x1e240", "SwiftUI +0xabc"])
        XCTAssertEqual(CrashReports.frames(fromCallStackJSON: Data(fixture.utf8), limit: 0), [])
    }

    func testDeepStackKeepsOnlyTheTopEight() {
        var frame: [String: Any] = ["binaryName": "Hush", "offsetIntoBinaryTextSegment": 0]
        for i in 1...50 { frame = ["binaryName": "Hush", "offsetIntoBinaryTextSegment": i, "subFrames": [frame]] }
        let json: [String: Any] = ["callStackPerThread": true,
                                   "callStacks": [["threadAttributed": true, "callStackRootFrames": [frame]]]]
        let data = try! JSONSerialization.data(withJSONObject: json)
        let frames = CrashReports.frames(fromCallStackJSON: data)
        XCTAssertEqual(frames.count, 8)
        XCTAssertEqual(frames.first, "Hush +0x32")
    }

    func testGarbageGivesNoFrames() {
        for junk in ["", "not json", "[]", "{}", "{\"callStacks\": 3}", "{\"callStacks\": []}",
                     "{\"callStacks\": [{\"callStackRootFrames\": \"x\"}]}", "{\"callStacks\": [{}]}"] {
            XCTAssertEqual(CrashReports.frames(fromCallStackJSON: Data(junk.utf8)), [], junk)
        }
        XCTAssertEqual(CrashReports.frames(fromCallStackJSON: Data([0xff, 0x00, 0x13])), [])
    }

    func testSummaryConvertsAndTrims() {
        let s = CrashReports.summary(date: now, appVersion: "45", exceptionType: NSNumber(value: 1),
                                     exceptionCode: nil, signal: NSNumber(value: 11),
                                     terminationReason: "  " + String(repeating: "r", count: 1000) + " ",
                                     callStackJSON: Data(fixture.utf8))
        XCTAssertEqual(s.exceptionType, 1)
        XCTAssertNil(s.exceptionCode)
        XCTAssertEqual(s.signal, 11)
        XCTAssertLessThanOrEqual(s.terminationReason?.count ?? 0, CrashSummary.maxReasonLength)
        XCTAssertEqual(s.frames.first, "Hush +0x1e240")
    }

    // MARK: Storage

    func testKeepsOnlyTheNewestThree() {
        crashes.add([summary(daysAgo: 5), summary(daysAgo: 1)])
        crashes.add([summary(daysAgo: 9), summary(daysAgo: 3), summary(daysAgo: 2)])
        XCTAssertEqual(crashes.all().map(\.date), [1.0, 2.0, 3.0].map { now.addingTimeInterval(-$0 * 86400) })
        // Survives a new instance (stored in UserDefaults).
        XCTAssertEqual(CrashReports(defaults: defaults).all().count, 3)
    }

    func testLatestIgnoresOldCrashes() {
        XCTAssertNil(crashes.latest(now: now))
        crashes.add([summary(daysAgo: 20)])
        XCTAssertNil(crashes.latest(now: now))
        crashes.add([summary(daysAgo: 3), summary(daysAgo: 1)])
        XCTAssertEqual(crashes.latest(now: now), summary(daysAgo: 1))
        XCTAssertNil(crashes.latest(within: 3600, now: now))
    }

    func testClearForgetsEverything() {
        crashes.add([summary(daysAgo: 1)])
        crashes.clear()
        XCTAssertNil(crashes.latest(now: now))
        XCTAssertTrue(crashes.all().isEmpty)
    }

    func testIngestSkipsCrashesAlreadySeen() {
        crashes.ingest([summary(daysAgo: 1)])
        crashes.clear()
        // MetricKit's past payloads come again on the next launch.
        crashes.ingest([summary(daysAgo: 1)])
        XCTAssertNil(crashes.latest(now: now))
        crashes.ingest([summary(daysAgo: 0.5)])
        XCTAssertEqual(crashes.latest(now: now), summary(daysAgo: 0.5))
    }

    // MARK: Bug report

    func testReportIncludesCrashSectionOnlyWhenIncluded() {
        let without = BugReport(whatWentWrong: "Froze", device: device)
        XCTAssertFalse(without.body.contains("Crash details"))

        var with = without
        with.crash = summary(daysAgo: 1)
        XCTAssertEqual(with.body, """
        What went wrong:
        Froze

        Crash details:
        Date: 2027-01-14 08:00 UTC
        App build: 45
        Exception: exception type 1, code 0, signal 11
        Reason: Namespace SIGNAL, Code 11
        Top frames:
        Hush +0x1e240
        SwiftUI +0xabc

        App version: 1.2.3 (build 45)
        iOS version: 17.4.1
        iPhone model: iPhone15,2
        """)
        XCTAssertFalse(with.body.lowercased().contains("instagram"))
    }

    func testCrashTextLimitsFrames() {
        let text = summary(daysAgo: 1).text(maxFrames: 1)
        XCTAssertTrue(text.contains("Hush +0x1e240"))
        XCTAssertFalse(text.contains("SwiftUI"))
        XCTAssertFalse(summary(daysAgo: 1).text(maxFrames: 0).contains("Top frames"))
    }

    func testIssueURLStaysUnderTheLimitWithAHugeCrash() throws {
        var r = BugReport(whatWentWrong: "It crashed", device: device)
        r.crash = summary(daysAgo: 1, reason: String(repeating: "reason ", count: 5000),
                          frames: (0..<200).map { "Bin\($0)" + String(repeating: "ü", count: 500) })
        let url = r.githubIssueURL()
        XCTAssertLessThanOrEqual(url.absoluteString.count, BugReport.maxIssueURLLength)
        let body = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "body" }?.value)
        // The user's words survive; the crash is trimmed instead.
        XCTAssertTrue(body.hasPrefix("What went wrong:\nIt crashed"))
        XCTAssertFalse(body.contains("It crashed…"))
        XCTAssertTrue(body.contains("Bin0"))
        XCTAssertFalse(body.contains("Bin7"), "frames are dropped first")
        XCTAssertTrue(body.contains("Crash details:"))
        XCTAssertTrue(body.hasSuffix("iPhone model: iPhone15,2"))
    }

    func testIssueURLWithHugeTextAndCrashStaysUnderTheLimit() {
        var r = BugReport(whatWentWrong: String(repeating: "Something went wrong. ", count: 2000),
                          whatWereYouDoing: String(repeating: "ü", count: 3000), device: device)
        r.crash = summary(daysAgo: 1, reason: String(repeating: "r", count: 5000),
                          frames: Array(repeating: String(repeating: "f", count: 1000), count: 8))
        XCTAssertLessThanOrEqual(r.githubIssueURL().absoluteString.count, BugReport.maxIssueURLLength)
    }
}
