import XCTest
@testable import Hush

final class RulesValidatorTests: XCTestCase {
    private func rules(_ json: String) -> HushRules? { RulesValidator.validate(Data(json.utf8)) }

    private func response(status: Int = 200, type: String? = "application/json",
                          url: String = "https://tony-tankoy-bonki.github.io/Hush/rules.json") -> HTTPURLResponse {
        var headers: [String: String] = [:]
        if let type { headers["Content-Type"] = type }
        return HTTPURLResponse(url: URL(string: url)!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    // MARK: Top level and version

    func testAcceptsAWellFormedFile() {
        let r = rules(#"{"version":1,"hideSelectors":["div.x > a[href*='/reels/']"],"hideHeadings":["Suggested for you"],"blockPaths":["/reels/"]}"#)
        XCTAssertEqual(r, HushRules(hideSelectors: ["div.x > a[href*='/reels/']"],
                                    hideHeadings: ["Suggested for you"], blockPaths: ["/reels/"]))
    }

    func testMissingListsAreEmpty() {
        XCTAssertEqual(rules(#"{"version":1}"#), .empty)
    }

    func testUnknownKeysAreIgnored() {
        XCTAssertEqual(rules(#"{"version":1,"script":"alert(1)","hideHeadings":["Threads"]}"#)?.hideHeadings, ["Threads"])
    }

    func testRejectsOtherVersions() {
        XCTAssertNil(rules(#"{"version":2,"hideHeadings":["A"]}"#))
        XCTAssertNil(rules(#"{"version":0}"#))
        XCTAssertNil(rules(#"{"version":1.5}"#))
        XCTAssertNil(rules(#"{"version":"1"}"#))
        XCTAssertNil(rules(#"{"version":true}"#), "true must not pass as 1")
        XCTAssertNil(rules(#"{"version":null}"#))
        XCTAssertNil(rules(#"{"hideHeadings":["A"]}"#), "version is required")
    }

    func testRejectsNonObjectsAndBrokenJSON() {
        XCTAssertNil(rules(#"[1]"#))
        XCTAssertNil(rules(#""text""#))
        XCTAssertNil(rules(#"{"version":1,"#))
        XCTAssertNil(rules(""))
        XCTAssertNil(rules("window.__instahushRules = 1;"))
    }

    func testRejectsBodiesOver64KB() {
        let filler = String(repeating: " ", count: RulesValidator.maxBytes)
        XCTAssertNil(rules(#"{"version":1}"# + filler))
        XCTAssertNotNil(rules(#"{"version":1}"#))
    }

    func testListThatIsNotAnArrayGivesNoItems() {
        let r = rules(#"{"version":1,"hideSelectors":"a","hideHeadings":{"a":1},"blockPaths":7}"#)
        XCTAssertEqual(r, .empty)
    }

    // MARK: Items

    func testNonStringItemsAreDroppedOneByOne() {
        let r = rules(#"{"version":1,"hideHeadings":["Keep", 3, null, true, ["x"], {"a":"b"}, "Also"]}"#)
        XCTAssertEqual(r?.hideHeadings, ["Keep", "Also"])
    }

    func testSelectorsWithForbiddenCharactersAreDropped() {
        let r = rules(#"{"version":1,"hideSelectors":["a{color:red}","div}","a<b","a;b","@import url(x)","b@x","span.ok"]}"#)
        XCTAssertEqual(r?.hideSelectors, ["span.ok"])
    }

    func testSelectorsThatHideEverythingAreDropped() {
        let r = rules(#"{"version":1,"hideSelectors":["*","html","BODY",":root","html  body"," body ","main article"]}"#)
        XCTAssertEqual(r?.hideSelectors, ["main article"])
    }

    func testSelectorLengthLimit() {
        let ok = String(repeating: "a", count: 200)
        let long = String(repeating: "a", count: 201)
        let r = rules(#"{"version":1,"hideSelectors":["\#(ok)","\#(long)"]}"#)
        XCTAssertEqual(r?.hideSelectors, [ok])
    }

    func testAtMost50Selectors() {
        let list = (0..<70).map { "\"div.s\($0)\"" }.joined(separator: ",")
        let r = rules(#"{"version":1,"hideSelectors":[\#(list)]}"#)
        XCTAssertEqual(r?.hideSelectors.count, 50)
        XCTAssertEqual(r?.hideSelectors.first, "div.s0")
        XCTAssertEqual(r?.hideSelectors.last, "div.s49")
    }

    func testInvalidItemsDoNotCountTowardTheLimit() {
        let bad = (0..<60).map { _ in "\"a{\"" }.joined(separator: ",")
        let r = rules(#"{"version":1,"hideSelectors":[\#(bad),"div.good"]}"#)
        XCTAssertEqual(r?.hideSelectors, ["div.good"])
    }

    func testControlCharactersAreDropped() {
        let r = rules(#"{"version":1,"hideSelectors":["a\nb","a\u0000b","a\u2028b","c"],"hideHeadings":["Line\tbreak","x\u2029y","Fine"]}"#)
        XCTAssertEqual(r?.hideSelectors, ["c"])
        XCTAssertEqual(r?.hideHeadings, ["Fine"])
    }

    func testItemsAreTrimmedAndDeduplicated() {
        let r = rules(#"{"version":1,"hideHeadings":["  Suggested  ","Suggested","","   "]}"#)
        XCTAssertEqual(r?.hideHeadings, ["Suggested"])
    }

    func testHeadingLimits() {
        let ok = String(repeating: "h", count: 60)
        let long = String(repeating: "h", count: 61)
        let list = (0..<40).map { "\"Heading \($0)\"" }.joined(separator: ",")
        XCTAssertEqual(rules(#"{"version":1,"hideHeadings":["\#(ok)","\#(long)"]}"#)?.hideHeadings, [ok])
        XCTAssertEqual(rules(#"{"version":1,"hideHeadings":[\#(list)]}"#)?.hideHeadings.count, 30)
        XCTAssertEqual(rules(#"{"version":1,"hideHeadings":["<b>x</b>","Ok"]}"#)?.hideHeadings, ["Ok"])
    }

    func testHeadingsKeepNonASCIIText() {
        XCTAssertEqual(rules(#"{"version":1,"hideHeadings":["Suggestions pour vous","おすすめ"]}"#)?.hideHeadings,
                       ["Suggestions pour vous", "おすすめ"])
    }

    func testBlockPathsMustBePlainPaths() {
        let r = rules(#"{"version":1,"blockPaths":["/reels/","/explore/people","/a_b-c/9","/","reels","//evil.example","/x?y=1","/x#y","/x y","/../etc","https://x.example/","/é","/ok"]}"#)
        XCTAssertEqual(r?.blockPaths, ["/reels/", "/explore/people", "/a_b-c/9", "/ok"],
                       "only / letters digits _ - after a leading /")
    }

    func testAtMost20BlockPaths() {
        let list = (0..<25).map { "\"/p\($0)\"" }.joined(separator: ",")
        XCTAssertEqual(rules(#"{"version":1,"blockPaths":[\#(list)]}"#)?.blockPaths.count, 20)
    }

    // MARK: Network responses

    func testAcceptsHTTPS200JSON() {
        let data = Data(#"{"version":1,"hideHeadings":["A"]}"#.utf8)
        XCTAssertNotNil(RulesValidator.validate(data: data, response: response()))
        XCTAssertNotNil(RulesValidator.validate(data: data, response: response(type: "application/json; charset=utf-8")))
        XCTAssertNotNil(RulesValidator.validate(data: data, response: response(type: "text/json")))
        XCTAssertNotNil(RulesValidator.validate(data: data, response: response(type: "application/vnd.hush+json")))
    }

    func testRejectsBadResponses() {
        let data = Data(#"{"version":1,"hideHeadings":["A"]}"#.utf8)
        XCTAssertNil(RulesValidator.validate(data: data, response: response(status: 404)))
        XCTAssertNil(RulesValidator.validate(data: data, response: response(status: 304)))
        XCTAssertNil(RulesValidator.validate(data: data, response: response(type: "text/html")))
        XCTAssertNil(RulesValidator.validate(data: data, response: response(type: "application/javascript")))
        XCTAssertNil(RulesValidator.validate(data: data, response: response(type: nil)))
        XCTAssertNil(RulesValidator.validate(data: data, response: response(url: "http://tony-tankoy-bonki.github.io/Hush/rules.json")))
        XCTAssertNil(RulesValidator.validate(data: data, response: nil))
        XCTAssertNil(RulesValidator.validate(data: data, response: URLResponse(url: URL(string: "https://x.example/")!,
                                                                              mimeType: "application/json",
                                                                              expectedContentLength: data.count,
                                                                              textEncodingName: nil)))
    }

    // MARK: JSON for the page

    func testEmptyRulesJSON() {
        XCTAssertEqual(HushRules.empty.json, HushRules.emptyJSON)
    }

    func testJSONRoundTripsAndIsPlainData() throws {
        let r = HushRules(hideSelectors: ["a[href*=\"/reels/\"]", "div.x"], hideHeadings: ["Don't \"miss\""],
                          blockPaths: ["/reels/"])
        let text = r.json
        XCTAssertFalse(text.contains("\n"))
        let back = try XCTUnwrap(RulesValidator.validate(Data(text.utf8)))
        XCTAssertEqual(back, r)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["version", "hideSelectors", "hideHeadings", "blockPaths"])
    }

    func testJSONCannotBreakOutOfTheScript() throws {
        // Quotes and backslashes are escaped, so the value stays one JSON literal.
        let r = HushRules(hideSelectors: [#"a[title="x\"] ),alert(1)//"]"#], hideHeadings: [], blockPaths: [])
        let text = r.json
        XCTAssertTrue(text.hasPrefix("{") && text.hasSuffix("}"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertEqual(object["hideSelectors"] as? [String], r.hideSelectors)
    }
}

final class RulesStoreTests: XCTestCase {
    private var dir: URL!
    private var defaults: UserDefaults!
    private let suite = "RulesStoreTests"

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        defaults.removePersistentDomain(forName: suite)
    }

    private func write(_ text: String, _ name: String) -> URL {
        let url = dir.appendingPathComponent(name)
        try? Data(text.utf8).write(to: url)
        return url
    }

    private var cacheURL: URL { dir.appendingPathComponent("cache/rules.json") }

    func testNoFilesMeansEmptyRules() {
        let store = RulesStore(defaults: defaults, cacheURL: cacheURL, bundledURL: nil)
        XCTAssertEqual(store.rules, .empty)
        XCTAssertEqual(store.json, HushRules.emptyJSON)
    }

    func testFallsBackToBundledRules() {
        let bundled = write(#"{"version":1,"hideHeadings":["Bundled"]}"#, "bundled.json")
        let store = RulesStore(defaults: defaults, cacheURL: cacheURL, bundledURL: bundled)
        XCTAssertEqual(store.rules.hideHeadings, ["Bundled"])
    }

    func testInvalidBundledFileGivesEmptyRules() {
        let bundled = write(#"{"version":9,"hideHeadings":["Bundled"]}"#, "bundled.json")
        XCTAssertEqual(RulesStore(defaults: defaults, cacheURL: cacheURL, bundledURL: bundled).rules, .empty)
    }

    func testAdoptedRulesAreCachedAndWinOverBundled() {
        let bundled = write(#"{"version":1,"hideHeadings":["Bundled"]}"#, "bundled.json")
        let store = RulesStore(defaults: defaults, cacheURL: cacheURL, bundledURL: bundled)
        let updated = expectation(forNotification: .hushRulesUpdated, object: nil)
        store.adopt(HushRules(hideSelectors: [], hideHeadings: ["Remote"], blockPaths: []))
        wait(for: [updated], timeout: 1)
        XCTAssertEqual(store.rules.hideHeadings, ["Remote"])
        XCTAssertTrue(store.json.contains("Remote"))
        // Next launch: the cached copy is used.
        let next = RulesStore(defaults: defaults, cacheURL: cacheURL, bundledURL: bundled)
        XCTAssertEqual(next.rules.hideHeadings, ["Remote"])
    }

    func testCorruptCacheFallsBackToBundled() throws {
        let bundled = write(#"{"version":1,"hideHeadings":["Bundled"]}"#, "bundled.json")
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: cacheURL)
        XCTAssertEqual(RulesStore(defaults: defaults, cacheURL: cacheURL, bundledURL: bundled).rules.hideHeadings, ["Bundled"])
    }

    func testStaleness() {
        let store = RulesStore(defaults: defaults, cacheURL: cacheURL, bundledURL: nil)
        let now = Date()
        XCTAssertTrue(store.isStale(now: now), "never checked")
        defaults.set(now, forKey: RulesStore.lastCheckKey)
        XCTAssertFalse(store.isStale(now: now.addingTimeInterval(60)))
        XCTAssertFalse(store.isStale(now: now.addingTimeInterval(RulesStore.refreshInterval - 1)))
        XCTAssertTrue(store.isStale(now: now.addingTimeInterval(RulesStore.refreshInterval)))
        XCTAssertTrue(store.isStale(now: now.addingTimeInterval(-60)), "clock set back")
        XCTAssertEqual(RulesStore.refreshInterval, 12 * 60 * 60)
    }

    /// A failed check (offline at first launch) is tried again after an hour,
    /// not after 12 hours.
    func testFailedCheckRetriesAfterAnHour() {
        let store = RulesStore(defaults: defaults, cacheURL: cacheURL, bundledURL: nil)
        let now = Date()
        store.checkFailed(at: now)
        XCTAssertFalse(store.isStale(now: now))
        XCTAssertFalse(store.isStale(now: now.addingTimeInterval(RulesStore.retryInterval - 60)))
        XCTAssertTrue(store.isStale(now: now.addingTimeInterval(RulesStore.retryInterval)))
        XCTAssertEqual(RulesStore.retryInterval, 60 * 60)
    }

    func testRemoteURLIsHushsOwnHTTPSPage() {
        XCTAssertEqual(RulesStore.remoteURL.scheme, "https")
        XCTAssertEqual(RulesStore.remoteURL.host, "tony-tankoy-bonki.github.io")
    }
}
