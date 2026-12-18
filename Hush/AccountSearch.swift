import Foundation
import WebKit

/// One account in Hush's search: only people, never hashtags or places
/// (those open endless grids, which Hush hides).
struct SearchAccount: Codable, Equatable, Identifiable {
    var username: String
    var fullName: String
    var pictureURL: URL?
    var isVerified: Bool = false
    var id: String { username }

    /// The profile page, opened in Home.
    var profileURL: URL { URL(string: "https://www.instagram.com/\(username)/")! }
}

/// Reads the JSON from Instagram web's top search
/// (/api/v1/web/search/topsearch/), keeping only the "users" list.
/// GUESSED shape, from what the website itself receives:
/// {"users":[{"position":0,"user":{"username":"sam","full_name":"Sam",
///   "profile_pic_url":"https://...","is_verified":false}}],
///  "hashtags":[...],"places":[...],"status":"ok"}
enum AccountSearchParser {
    static func parse(_ data: Data) -> [SearchAccount]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let users = root["users"] as? [[String: Any]] else { return nil }
        var seen = Set<String>()
        let ranked = users.enumerated().sorted { a, b in
            let pa = a.element["position"] as? Int ?? a.offset
            let pb = b.element["position"] as? Int ?? b.offset
            return pa < pb
        }
        return ranked.compactMap { entry -> SearchAccount? in
            let u = (entry.element["user"] as? [String: Any]) ?? entry.element
            guard let name = u["username"] as? String, isValidUsername(name),
                  seen.insert(name.lowercased()).inserted else { return nil }
            let pic = (u["profile_pic_url"] as? String).flatMap(URL.init(string:))
            return SearchAccount(username: name,
                                 fullName: (u["full_name"] as? String) ?? "",
                                 pictureURL: pic?.scheme == "https" ? pic : nil,
                                 isVerified: (u["is_verified"] as? Bool) ?? false)
        }
    }

    /// Instagram usernames: letters, numbers, dots and underscores, up to 30.
    /// Anything else is never turned into a URL.
    static func isValidUsername(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 30 &&
            name.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._").contains($0) }
    }
}

/// Accounts you opened from search, newest first, kept only on this iPhone.
struct RecentSearches {
    static let key = "recentSearches"
    static let limit = 12
    var defaults: UserDefaults = .standard

    func load() -> [SearchAccount] {
        guard let data = defaults.data(forKey: Self.key),
              let list = try? JSONDecoder().decode([SearchAccount].self, from: data) else { return [] }
        return list.filter { AccountSearchParser.isValidUsername($0.username) }
    }

    @discardableResult
    func add(_ account: SearchAccount) -> [SearchAccount] {
        var list = load().filter { $0.username.lowercased() != account.username.lowercased() }
        list.insert(account, at: 0)
        return save(Array(list.prefix(Self.limit)))
    }

    @discardableResult
    func remove(_ account: SearchAccount) -> [SearchAccount] {
        save(load().filter { $0.username.lowercased() != account.username.lowercased() })
    }

    func clear() { defaults.removeObject(forKey: Self.key) }

    @discardableResult
    private func save(_ list: [SearchAccount]) -> [SearchAccount] {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: Self.key) }
        return list
    }
}

/// Asks Instagram web's search for people, signed in with the app's own
/// web cookies (the same way MessageAlerts reads the inbox).
enum AccountSearchClient {
    static func url(for query: String) -> URL? {
        var c = URLComponents(string: "https://www.instagram.com/api/v1/web/search/topsearch/")!
        c.queryItems = [URLQueryItem(name: "context", value: "user"),
                        URLQueryItem(name: "query", value: query)]
        return c.url
    }

    /// Trimmed query, or nil when there is nothing worth asking for.
    static func cleaned(_ raw: String) -> String? {
        var q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.hasPrefix("@") { q.removeFirst() }
        return q.isEmpty ? nil : String(q.prefix(50))
    }

    enum Failure: Error { case signedOut, unavailable }

    static func search(_ query: String) async throws -> [SearchAccount] {
        guard let url = url(for: query) else { return [] }
        let all = await cookies().filter { MessageAlerts.appliesToInstagram($0, path: url.path) }
        guard all.contains(where: { $0.name == "sessionid" }) else { throw Failure.signedOut }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(InstagramWebView.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(MessageAlerts.webAppID, forHTTPHeaderField: "X-IG-App-ID")
        req.setValue("https://www.instagram.com/explore/search/", forHTTPHeaderField: "Referer")
        if let csrf = all.first(where: { $0.name == "csrftoken" })?.value {
            req.setValue(csrf, forHTTPHeaderField: "X-CSRFToken")
        }
        for (name, value) in HTTPCookie.requestHeaderFields(with: all) {
            req.setValue(value, forHTTPHeaderField: name)
        }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: req, delegate: NoRedirectPolicy())
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let accounts = AccountSearchParser.parse(data) else { throw Failure.unavailable }
        return accounts
    }

    @MainActor private static func cookies() async -> [HTTPCookie] {
        await withCheckedContinuation { cont in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cont.resume(returning: $0) }
        }
    }
}

/// The search screen's state: what you typed, the people found, your recents.
@MainActor
final class AccountSearchModel: ObservableObject {
    enum Phase: Equatable { case idle, searching, results, nothingFound, unavailable }

    @Published var query = "" { didSet { if query != oldValue { schedule() } } }
    @Published private(set) var results: [SearchAccount] = []
    @Published private(set) var recents: [SearchAccount]
    @Published private(set) var phase: Phase = .idle

    private let store: RecentSearches
    private let search: (String) async throws -> [SearchAccount]
    private var task: Task<Void, Never>?
    /// Wait this long after the last key before asking, so typing stays light.
    var debounce: Duration = .milliseconds(300)

    init(store: RecentSearches = RecentSearches(),
         search: @escaping (String) async throws -> [SearchAccount] = AccountSearchClient.search) {
        self.store = store
        self.search = search
        self.recents = store.load()
    }

    private func schedule() {
        task?.cancel()
        guard let q = AccountSearchClient.cleaned(query) else {
            results = []
            phase = .idle
            return
        }
        phase = .searching
        task = Task { [weak self, debounce] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled, let self else { return }
            do {
                let found = try await self.search(q)
                guard !Task.isCancelled else { return }
                self.results = found
                self.phase = found.isEmpty ? .nothingFound : .results
            } catch {
                guard !Task.isCancelled else { return }
                self.results = []
                self.phase = .unavailable
            }
        }
    }

    func retry() { schedule() }

    /// Remembers the account and returns its profile page.
    func open(_ account: SearchAccount) -> URL {
        recents = store.add(account)
        return account.profileURL
    }

    func removeRecent(_ account: SearchAccount) { recents = store.remove(account) }

    func clearRecents() {
        store.clear()
        recents = []
    }
}
