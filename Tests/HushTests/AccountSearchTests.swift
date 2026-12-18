import XCTest
@testable import Hush

final class AccountSearchTests: XCTestCase {
    private let sample = """
    {"users":[
      {"position":1,"user":{"username":"samira.draws","full_name":"Samira","profile_pic_url":"https://scontent.cdninstagram.com/a.jpg","is_verified":true}},
      {"position":0,"user":{"username":"sam","full_name":"Sam Ple","profile_pic_url":"http://insecure.example/a.jpg"}},
      {"position":2,"user":{"username":"SAM","full_name":"duplicate"}},
      {"position":3,"user":{"username":"../evil?x=1","full_name":"bad"}}
    ],
    "hashtags":[{"position":4,"hashtag":{"name":"sam"}}],
    "places":[{"position":5,"place":{"title":"Samtown"}}],
    "status":"ok"}
    """.data(using: .utf8)!

    func testKeepsOnlyPeopleInOrder() throws {
        let found = try XCTUnwrap(AccountSearchParser.parse(sample))
        XCTAssertEqual(found.map(\.username), ["sam", "samira.draws"])
        XCTAssertEqual(found[0].fullName, "Sam Ple")
        XCTAssertNil(found[0].pictureURL, "only https pictures")
        XCTAssertEqual(found[1].pictureURL?.host, "scontent.cdninstagram.com")
        XCTAssertTrue(found[1].isVerified)
        XCTAssertEqual(found[0].profileURL.absoluteString, "https://www.instagram.com/sam/")
    }

    func testOnlyInstagramPictureServers() {
        XCTAssertTrue(AccountSearchParser.isInstagramPicture(URL(string: "https://scontent-lhr8-1.cdninstagram.com/v/a.jpg")!))
        XCTAssertTrue(AccountSearchParser.isInstagramPicture(URL(string: "https://instagram.flhr1-1.fna.fbcdn.net/a.jpg")!))
        XCTAssertFalse(AccountSearchParser.isInstagramPicture(URL(string: "http://scontent.cdninstagram.com/a.jpg")!))
        XCTAssertFalse(AccountSearchParser.isInstagramPicture(URL(string: "https://evilcdninstagram.com/a.jpg")!))
        XCTAssertFalse(AccountSearchParser.isInstagramPicture(URL(string: "https://example.com/a.jpg")!))
    }

    func testLoginRequiredIsNotResults() {
        XCTAssertNil(AccountSearchParser.parse(Data(#"{"users":[],"message":"login_required","status":"fail"}"#.utf8)))
    }

    func testNotSearchJSONIsUnavailable() {
        XCTAssertNil(AccountSearchParser.parse(Data("<html>login</html>".utf8)))
        XCTAssertNil(AccountSearchParser.parse(Data(#"{"status":"fail"}"#.utf8)))
        XCTAssertEqual(AccountSearchParser.parse(Data(#"{"users":[]}"#.utf8)), [])
    }

    func testUsernames() {
        XCTAssertTrue(AccountSearchParser.isValidUsername("a.b_c9"))
        XCTAssertTrue(AccountSearchParser.isValidUsername("Sam.Ple"))
        for bad in ["", "a/b", "a b", "explore?x", String(repeating: "a", count: 31),
                    ".", "..", "_", ".sam", "sam.", "s..am", "reels", "Explore", "direct", "accounts", "p", "stories"] {
            XCTAssertFalse(AccountSearchParser.isValidUsername(bad), bad)
        }
    }

    func testCleanedQuery() {
        XCTAssertNil(AccountSearchClient.cleaned("   "))
        XCTAssertEqual(AccountSearchClient.cleaned(" @sam "), "sam")
        let url = AccountSearchClient.url(for: "sam & co")!
        XCTAssertEqual(url.host, "www.instagram.com")
        XCTAssertTrue(url.absoluteString.contains("query=sam%20%26%20co"), url.absoluteString)
        for e in AccountSearchClient.endpoints {
            let u = AccountSearchClient.url(for: "x", endpoint: e)!
            XCTAssertEqual(u.host, "www.instagram.com")
            XCTAssertTrue(u.path.hasSuffix("/search/topsearch"), u.path)
        }
    }

    private var suites: [String] = []

    override func tearDown() {
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
        suites = []
        super.tearDown()
    }

    private func freshDefaults() -> UserDefaults {
        let name = "AccountSearchTests-\(UUID().uuidString)"
        suites.append(name)
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    /// Waits (up to 3s) for the model to reach a phase, instead of a fixed sleep.
    @MainActor
    private func waitFor(_ phase: AccountSearchModel.Phase, in model: AccountSearchModel,
                         file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<300 {
            if model.phase == phase { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("phase stayed \(model.phase), wanted \(phase)", file: file, line: line)
    }

    func testRecentsNewestFirstNoDuplicatesCapped() {
        let store = RecentSearches(defaults: freshDefaults())
        for i in 0..<20 { store.add(SearchAccount(username: "u\(i)", fullName: "")) }
        store.add(SearchAccount(username: "U5", fullName: "again"))
        let list = store.load()
        XCTAssertEqual(list.count, RecentSearches.limit)
        XCTAssertEqual(list.first?.username, "U5")
        XCTAssertEqual(list.filter { $0.username.lowercased() == "u5" }.count, 1)
        store.remove(list[0])
        XCTAssertFalse(store.load().contains { $0.username == "U5" })
        store.clear()
        XCTAssertEqual(store.load(), [])
    }

    @MainActor
    func testModelSearchesAfterTypingAndRemembersOpened() async throws {
        let store = RecentSearches(defaults: freshDefaults())
        var asked: [String] = []
        let model = AccountSearchModel(store: store) { q in
            asked.append(q)
            return q == "zzz" ? [] : [SearchAccount(username: "sam", fullName: "Sam")]
        }
        model.debounce = .milliseconds(10)
        model.query = "s"
        model.query = "sa"
        model.query = "sam"
        XCTAssertEqual(model.phase, .searching)
        await waitFor(.results, in: model)
        XCTAssertEqual(asked, ["sam"], "only the last query after typing stops")

        // Same query with a space or an @: not asked again.
        model.query = "sam "
        model.query = "@sam"
        XCTAssertEqual(model.phase, .results)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(asked, ["sam"])
        let url = model.open(model.results[0])
        XCTAssertEqual(url.absoluteString, "https://www.instagram.com/sam/")
        XCTAssertEqual(model.recents.map(\.username), ["sam"])

        model.query = "zzz"
        XCTAssertEqual(model.results, [], "old results never stay under a different search")
        await waitFor(.nothingFound, in: model)

        model.query = ""
        XCTAssertEqual(model.phase, .idle)
        XCTAssertEqual(model.results, [])
    }

    @MainActor
    func testModelShowsUnavailableOnError() async throws {
        let model = AccountSearchModel(store: RecentSearches(defaults: freshDefaults())) { _ in
            throw AccountSearchClient.Failure.unavailable
        }
        model.debounce = .milliseconds(10)
        model.query = "sam"
        await waitFor(.unavailable, in: model)
    }

    @MainActor
    func testSignedOutHasItsOwnMessage() async {
        let model = AccountSearchModel(store: RecentSearches(defaults: freshDefaults())) { _ in
            throw AccountSearchClient.Failure.signedOut
        }
        model.debounce = .milliseconds(10)
        model.query = "sam"
        await waitFor(.signedOut, in: model)
    }

    @MainActor
    func testRetryAsksAgain() async {
        var calls = 0
        let model = AccountSearchModel(store: RecentSearches(defaults: freshDefaults())) { _ in
            calls += 1
            if calls == 1 { throw AccountSearchClient.Failure.unavailable }
            return [SearchAccount(username: "sam", fullName: "")]
        }
        model.debounce = .milliseconds(10)
        model.query = "sam"
        await waitFor(.unavailable, in: model)
        model.retry()
        await waitFor(.results, in: model)
        XCTAssertEqual(calls, 2)
    }

    @MainActor
    func testClearingWhileSearchingNeverShowsLateResults() async throws {
        let model = AccountSearchModel(store: RecentSearches(defaults: freshDefaults())) { _ in
            try await Task.sleep(for: .milliseconds(150))
            return [SearchAccount(username: "sam", fullName: "")]
        }
        model.debounce = .milliseconds(10)
        model.query = "sam"
        try await Task.sleep(for: .milliseconds(50)) // the slow search is under way
        model.query = ""
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(model.phase, .idle)
        XCTAssertEqual(model.results, [])
    }

    @MainActor
    func testSearchKeySkipsTheWaitAndOnlyAtQueryIgnored() async {
        var asked: [String] = []
        let model = AccountSearchModel(store: RecentSearches(defaults: freshDefaults())) { q in
            asked.append(q)
            return []
        }
        model.debounce = .seconds(30)
        model.query = "@"
        XCTAssertEqual(model.phase, .idle, "a lone @ is nothing to search")
        model.query = "kit"
        model.searchNow()
        await waitFor(.nothingFound, in: model)
        XCTAssertEqual(asked, ["kit"])
    }

    // MARK: Instagram's own search page (WebSearchPage)

    private func people(_ o: WebSearchPage.Outcome) -> [SearchAccount]? {
        if case .people(let p) = o { return p }
        return nil
    }

    func testPageOutcomeKeepsSafePeople() throws {
        let raw: [String: Any] = ["status": "ok", "users": [
            ["username": "leomessi", "fullName": "Leo Messi", "picture": "https://scontent.cdninstagram.com/m.jpg", "verified": true],
            ["username": "LEOMESSI", "fullName": "dup", "picture": "", "verified": false],
            ["username": "reels", "fullName": "", "picture": "", "verified": false],
            ["username": "fan.page", "fullName": "", "picture": "https://example.com/x.jpg", "verified": false],
        ]]
        let list = try XCTUnwrap(people(WebSearchPage.outcome(from: raw)))
        XCTAssertEqual(list.map(\.username), ["leomessi", "fan.page"])
        XCTAssertTrue(list[0].isVerified)
        XCTAssertEqual(list[0].pictureURL?.host, "scontent.cdninstagram.com")
        XCTAssertNil(list[1].pictureURL, "pictures only from Instagram's servers")
    }

    func testPageOutcomeStates() {
        XCTAssertEqual(people(WebSearchPage.outcome(from: ["status": "none", "users": []])), [])
        if case .unavailable = WebSearchPage.outcome(from: ["status": "timeout", "users": []]) {} else { XCTFail("empty timeout") }
        if case .unavailable = WebSearchPage.outcome(from: ["status": "noinput"]) {} else { XCTFail("noinput") }
        if case .unavailable = WebSearchPage.outcome(from: ["status": "cancelled"]) {} else { XCTFail("cancelled") }
        if case .unavailable = WebSearchPage.outcome(from: nil) {} else { XCTFail("nil") }
        XCTAssertEqual(people(WebSearchPage.outcome(from: ["status": "timeout", "users": [["username": "kit"]]]))?.count, 1)
    }

    func testSignInPages() {
        XCTAssertTrue(WebSearchPage.isSignInPage(URL(string: "https://www.instagram.com/accounts/login/?next=%2Fexplore%2Fsearch%2F")!))
        XCTAssertFalse(WebSearchPage.isSignInPage(WebSearchPage.pageURL))
    }
}
