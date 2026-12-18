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

    func testNotSearchJSONIsUnavailable() {
        XCTAssertNil(AccountSearchParser.parse(Data("<html>login</html>".utf8)))
        XCTAssertNil(AccountSearchParser.parse(Data(#"{"status":"fail"}"#.utf8)))
        XCTAssertEqual(AccountSearchParser.parse(Data(#"{"users":[]}"#.utf8)), [])
    }

    func testUsernames() {
        XCTAssertTrue(AccountSearchParser.isValidUsername("a.b_c9"))
        for bad in ["", "a/b", "a b", "explore?x", String(repeating: "a", count: 31)] {
            XCTAssertFalse(AccountSearchParser.isValidUsername(bad), bad)
        }
    }

    func testCleanedQuery() {
        XCTAssertNil(AccountSearchClient.cleaned("   "))
        XCTAssertEqual(AccountSearchClient.cleaned(" @sam "), "sam")
        let url = AccountSearchClient.url(for: "sam & co")!
        XCTAssertEqual(url.host, "www.instagram.com")
        XCTAssertTrue(url.absoluteString.contains("query=sam%20%26%20co"), url.absoluteString)
    }

    private func freshDefaults() -> UserDefaults {
        let name = "AccountSearchTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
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
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(asked, ["sam"], "only the last query after typing stops")
        XCTAssertEqual(model.phase, .results)
        let url = model.open(model.results[0])
        XCTAssertEqual(url.path, "/sam/")
        XCTAssertEqual(model.recents.map(\.username), ["sam"])

        model.query = "zzz"
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(model.phase, .nothingFound)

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
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(model.phase, .unavailable)
    }
}
