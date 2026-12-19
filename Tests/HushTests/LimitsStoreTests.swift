import XCTest
@testable import Hush

final class LimitsValidatorTests: XCTestCase {
    private func entry(id: String = "calls", group: String = "Messages", title: String = "No calls",
                       text: String = "Not available.", instead: String = "instagram",
                       contextual: String = "false", confirmed: String = "true",
                       updated: String = "2026-12-18") -> String {
        """
        {"id":"\(id)","group":"\(group)","title":"\(title)","text":"\(text)","instead":"\(instead)",\
        "contextual":\(contextual),"confirmed":\(confirmed),"updated":"\(updated)"}
        """
    }

    private func file(_ entries: String..., version: String = "1") -> Data {
        Data(#"{"version":\#(version),"limits":[\#(entries.joined(separator: ","))]}"#.utf8)
    }

    func testAcceptsAWellFormedEntry() {
        let out = LimitsValidator.validate(file(entry()))
        XCTAssertEqual(out, [HushLimit(id: "calls", group: "Messages", title: "No calls", text: "Not available.",
                                       instead: .instagram, contextual: false, confirmed: true, updated: "2026-12-18")])
    }

    func testRejectsOtherVersionsAndBrokenFiles() {
        XCTAssertNil(LimitsValidator.validate(file(entry(), version: "2")))
        XCTAssertNil(LimitsValidator.validate(file(entry(), version: "true")))
        XCTAssertNil(LimitsValidator.validate(file(entry(), version: "\"1\"")))
        XCTAssertNil(LimitsValidator.validate(Data(#"{"limits":[]}"#.utf8)))
        XCTAssertNil(LimitsValidator.validate(Data(#"{"version":1}"#.utf8)))
        XCTAssertNil(LimitsValidator.validate(Data("[]".utf8)))
        XCTAssertNil(LimitsValidator.validate(Data()))
        XCTAssertNil(LimitsValidator.validate(Data("nope".utf8)))
    }

    func testRejectsFilesOverTheSizeLimit() {
        let big = Data(#"{"version":1,"limits":[],"pad":"\#(String(repeating: "a", count: LimitsValidator.maxBytes))"}"#.utf8)
        XCTAssertNil(LimitsValidator.validate(big))
    }

    func testBadEntriesAreDroppedOnTheirOwn() {
        let bad = [
            entry(id: "Has Caps"), entry(id: ""), entry(id: String(repeating: "a", count: 41)),
            entry(group: "Reels"), entry(title: ""), entry(title: String(repeating: "t", count: 81)),
            entry(text: String(repeating: "t", count: 301)), entry(text: "<b>hi</b>"),
            entry(text: "line\\nbreak"), entry(title: " padded "),
            entry(instead: "app"), entry(contextual: "1"), entry(confirmed: "\"true\""),
            entry(updated: "18 Dec 2026"),
        ]
        for b in bad {
            let out = LimitsValidator.validate(file(entry(id: "ok"), b))
            XCTAssertEqual(out?.map(\.id), ["ok"], b)
        }
    }

    func testDuplicateIdsKeepTheFirst() {
        let out = LimitsValidator.validate(file(entry(title: "First"), entry(title: "Second")))
        XCTAssertEqual(out?.map(\.title), ["First"])
    }

    func testMissingFieldsDropTheEntry() {
        let out = LimitsValidator.validate(Data(#"{"version":1,"limits":[{"id":"x"},"text",3,null]}"#.utf8))
        XCTAssertEqual(out, [])
    }

    func testUnknownKeysAreIgnored() {
        let json = entry().replacingOccurrences(of: "}", with: #","script":"alert(1)"}"#)
        XCTAssertEqual(LimitsValidator.validate(file(json))?.count, 1)
    }

    func testNetworkResponsesNeedHTTPSStatus200AndJSON() {
        let data = file(entry())
        func response(status: Int = 200, type: String? = "application/json",
                      url: String = "https://tony-tankoy-bonki.github.io/Hush/limits.json") -> HTTPURLResponse {
            var headers: [String: String] = [:]
            if let type { headers["Content-Type"] = type }
            return HTTPURLResponse(url: URL(string: url)!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        }
        XCTAssertNotNil(LimitsValidator.validate(data: data, response: response()))
        XCTAssertNil(LimitsValidator.validate(data: data, response: response(status: 404)))
        XCTAssertNil(LimitsValidator.validate(data: data, response: response(type: "text/html")))
        XCTAssertNil(LimitsValidator.validate(data: data, response: response(url: "http://example.com/limits.json")))
        XCTAssertNil(LimitsValidator.validate(data: data, response: nil))
    }
}

final class LimitsStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var dir: URL!
    private let suite = "HushTests.Limits"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func write(_ json: String, _ name: String) -> URL {
        let url = dir.appendingPathComponent(name)
        try? json.data(using: .utf8)?.write(to: url)
        return url
    }

    private func item(_ id: String, group: String = "Posting", confirmed: Bool) -> String {
        #"{"id":"\#(id)","group":"\#(group)","title":"T","text":"X","instead":"safari","contextual":false,"confirmed":\#(confirmed),"updated":"2026-12-18"}"#
    }

    private func store(_ json: String?) -> LimitsStore {
        LimitsStore(defaults: defaults, cacheURL: dir.appendingPathComponent("cache.json"),
                    bundledURL: json.map { write($0, "bundled.json") })
    }

    func testOnlyConfirmedEntriesAreShown() {
        let s = store(#"{"version":1,"limits":[\#(item("a", confirmed: true)),\#(item("b", confirmed: false))]}"#)
        XCTAssertEqual(s.all.map(\.id), ["a", "b"])
        XCTAssertEqual(s.confirmed.map(\.id), ["a"])
        XCTAssertNotNil(s.limit(id: "a"))
        XCTAssertNil(s.limit(id: "b"), "an unconfirmed entry never reaches a card")
        XCTAssertNil(s.limit(id: "zzz"))
    }

    func testGroupsFollowTheFixedOrderAndSkipEmptyOnes() {
        let s = store(#"{"version":1,"limits":[\#(item("m", group: "Messages", confirmed: true)),\#(item("p", group: "Posting", confirmed: true)),\#(item("c", group: "Comments", confirmed: false))]}"#)
        XCTAssertEqual(s.groupedConfirmed.map(\.group), ["Posting", "Messages"])
    }

    func testMissingOrInvalidBundleGivesAnEmptyList() {
        XCTAssertTrue(store(nil).all.isEmpty)
        XCTAssertTrue(store(#"{"version":9,"limits":[]}"#).all.isEmpty)
    }

    func testAdoptedListIsCachedAndWinsOverBundled() {
        let s = store(#"{"version":1,"limits":[\#(item("a", confirmed: true))]}"#)
        let raw = Data(#"{"version":1,"limits":[\#(item("n", confirmed: true))]}"#.utf8)
        s.adopt(LimitsValidator.validate(raw)!, raw: raw)
        XCTAssertEqual(s.all.map(\.id), ["n"])
        let again = store(#"{"version":1,"limits":[\#(item("a", confirmed: true))]}"#)
        XCTAssertEqual(again.all.map(\.id), ["n"])
    }

    func testStaleAfterTwelveHoursOrAClockSetBack() {
        let s = store(nil)
        let now = Date()
        XCTAssertTrue(s.isStale(now: now), "never checked")
        defaults.set(now, forKey: LimitsStore.lastCheckKey)
        XCTAssertFalse(s.isStale(now: now.addingTimeInterval(60)))
        XCTAssertTrue(s.isStale(now: now.addingTimeInterval(LimitsStore.refreshInterval)))
        XCTAssertTrue(s.isStale(now: now.addingTimeInterval(-60)))
    }

    func testFailedCheckRetriesAfterAnHour() {
        let s = store(nil)
        let now = Date()
        s.checkFailed(at: now)
        XCTAssertFalse(s.isStale(now: now.addingTimeInterval(LimitsStore.retryInterval - 60)))
        XCTAssertTrue(s.isStale(now: now.addingTimeInterval(LimitsStore.retryInterval)))
    }

    // MARK: The real bundled file

    func testBundledFileDecodesAndEveryGroupIsKnown() throws {
        let url = try XCTUnwrap(Bundle(for: LimitsStore.self).url(forResource: "limits", withExtension: "json"))
        let all = try XCTUnwrap(LimitsValidator.validate(try Data(contentsOf: url)))
        XCTAssertFalse(all.isEmpty)
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        XCTAssertEqual((raw?["limits"] as? [Any])?.count, all.count, "no entry in the bundled file is rejected")
        for e in all { XCTAssertTrue(LimitsValidator.groups.contains(e.group), e.id) }
        XCTAssertFalse(all.filter(\.confirmed).isEmpty)
    }

    // tony (18 Dec): you CAN delete your own comments in Hush, so the old
    // "Deleting comments isn't available" entry is gone for good.
    func testNoCommentDeleteEntry() throws {
        let url = try XCTUnwrap(Bundle(for: LimitsStore.self).url(forResource: "limits", withExtension: "json"))
        let s = LimitsStore(defaults: defaults, cacheURL: nil, bundledURL: url)
        XCTAssertNil(s.limit(id: "delete-own-comment"))
    }
}

final class GoodToKnowTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "HushTests.GoodToKnow"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testShownOncePerEntry() throws {
        let url = try XCTUnwrap(Bundle(for: LimitsStore.self).url(forResource: "limits", withExtension: "json"))
        let s = LimitsStore(defaults: defaults, cacheURL: nil, bundledURL: url)
        XCTAssertNotNil(GoodToKnow.entryToShow(id: "edit-comment", store: s, defaults: defaults))
        GoodToKnow.markSeen("edit-comment", defaults: defaults)
        XCTAssertNil(GoodToKnow.entryToShow(id: "edit-comment", store: s, defaults: defaults))
        XCTAssertTrue(defaults.bool(forKey: "goodToKnow.seen.edit-comment"))
    }

    func testUnconfirmedOrUnknownEntriesNeverShow() throws {
        let url = try XCTUnwrap(Bundle(for: LimitsStore.self).url(forResource: "limits", withExtension: "json"))
        let s = LimitsStore(defaults: defaults, cacheURL: nil, bundledURL: url)
        XCTAssertNil(GoodToKnow.entryToShow(id: "video-posts", store: s, defaults: defaults))
        XCTAssertNil(GoodToKnow.entryToShow(id: "nope", store: s, defaults: defaults))
    }
}
