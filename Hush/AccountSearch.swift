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
        if (root["message"] as? String) == "login_required" { return nil }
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
                                 pictureURL: pic.flatMap { isInstagramPicture($0) ? $0 : nil },
                                 isVerified: (u["is_verified"] as? Bool) ?? false)
        }
    }

    private static let usernameCharacters = CharacterSet(charactersIn:
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._")
    /// Instagram's own pages, never people (e.g. /reels/ is the endless feed).
    private static let reservedNames: Set<String> = [
        "reels", "reel", "explore", "direct", "accounts", "p", "stories", "tv",
        "api", "web", "create", "notifications", "about", "legal", "developer"]

    /// Instagram usernames: letters, numbers, dots and underscores, up to 30,
    /// no dot at either end or two in a row, and not one of Instagram's own
    /// pages. Anything else is never turned into a URL.
    static func isValidUsername(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 30 &&
            name.unicodeScalars.allSatisfy { usernameCharacters.contains($0) } &&
            !name.hasPrefix(".") && !name.hasSuffix(".") && !name.contains("..") &&
            name != "_" && !reservedNames.contains(name.lowercased())
    }

    /// Profile pictures come from Instagram's picture servers over https only.
    static func isInstagramPicture(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return host == "cdninstagram.com" || host.hasSuffix(".cdninstagram.com") ||
            host == "fbcdn.net" || host.hasSuffix(".fbcdn.net")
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
    /// The website's current search address, then its older one (same JSON),
    /// in case Instagram moves it back.
    static let endpoints = ["https://www.instagram.com/api/v1/web/search/topsearch/",
                            "https://www.instagram.com/web/search/topsearch/"]

    static func url(for query: String, endpoint: String = endpoints[0]) -> URL? {
        var c = URLComponents(string: endpoint)!
        c.queryItems = [URLQueryItem(name: "context", value: "blended"),
                        URLQueryItem(name: "query", value: query),
                        URLQueryItem(name: "include_reel", value: "false")]
        return c.url
    }

    /// Trimmed query, or nil when there is nothing worth asking for.
    static func cleaned(_ raw: String) -> String? {
        var q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.hasPrefix("@") { q.removeFirst() }
        return q.isEmpty ? nil : String(q.prefix(50))
    }

    enum Failure: Error { case signedOut, unavailable }

    /// One session for every search, so each keystroke reuses the same
    /// connection. Cookies are sent by hand from the web view's store above,
    /// so this session keeps none and caches nothing.
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    static func search(_ query: String) async throws -> [SearchAccount] {
        do {
            return try await search(query, endpoint: endpoints[0])
        } catch Failure.unavailable {
            return try await search(query, endpoint: endpoints[1])
        }
    }

    private static func search(_ query: String, endpoint: String) async throws -> [SearchAccount] {
        guard let url = url(for: query, endpoint: endpoint) else { return [] }
        let all = await cookies().filter { MessageAlerts.appliesToInstagram($0, path: url.path) }
        guard all.contains(where: { $0.name == "sessionid" }) else { throw Failure.signedOut }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue(InstagramWebView.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(MessageAlerts.webAppID, forHTTPHeaderField: "X-IG-App-ID")
        req.setValue("https://www.instagram.com/explore/search/", forHTTPHeaderField: "Referer")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        if let csrf = all.first(where: { $0.name == "csrftoken" })?.value {
            req.setValue(csrf, forHTTPHeaderField: "X-CSRFToken")
        }
        for (name, value) in HTTPCookie.requestHeaderFields(with: all) {
            req.setValue(value, forHTTPHeaderField: name)
        }
        let (data, response) = try await session.data(for: req, delegate: NoRedirectPolicy())
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 || (300..<400).contains(status) ||
            String(decoding: data.prefix(400), as: UTF8.self).contains("login_required") {
            throw Failure.signedOut
        }
        guard status == 200,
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
    enum Phase: Equatable { case idle, searching, results, nothingFound, unavailable, signedOut }

    @Published var query = "" { didSet { if query != oldValue { schedule() } } }
    @Published private(set) var results: [SearchAccount] = []
    @Published private(set) var recents: [SearchAccount]
    @Published private(set) var phase: Phase = .idle

    private let store: RecentSearches
    private let search: (String) async throws -> [SearchAccount]
    private var task: Task<Void, Never>?
    /// The cleaned query last sent (or being sent), so "sam" -> "sam " doesn't ask again.
    private var lastQuery: String?
    /// Wait this long after the last key before asking, so typing stays light.
    var debounce: Duration = .milliseconds(300)

    /// Instagram's own search page, hidden (see WebSearchPage); nil in tests.
    private(set) var page: WebSearchPage?

    /// The real screen: Instagram's own search page first, then the website's
    /// JSON search as a backup.
    static func live() -> AccountSearchModel {
        let page = WebSearchPage()
        let model = AccountSearchModel(search: { q in
            switch await page.search(q) {
            case .people(let people): return people
            case .signedOut: throw AccountSearchClient.Failure.signedOut
            case .unavailable:
                try Task.checkCancellation()
                return try await AccountSearchClient.search(q)
            }
        })
        model.page = page
        return model
    }

    init(store: RecentSearches = RecentSearches(),
         search: @escaping (String) async throws -> [SearchAccount] = AccountSearchClient.search) {
        self.store = store
        self.search = search
        self.recents = store.load()
    }

    private func schedule(force: Bool = false, wait: Bool = true) {
        guard let q = AccountSearchClient.cleaned(query) else {
            task?.cancel()
            lastQuery = nil
            results = []
            phase = .idle
            return
        }
        if !force && q == lastQuery { return }
        task?.cancel()
        lastQuery = q
        // Old results never stay tappable under a different search, unless
        // you're just typing more of the same name.
        if let first = results.first, !first.username.lowercased().hasPrefix(q.lowercased()),
           !first.fullName.lowercased().hasPrefix(q.lowercased()) {
            results = []
        }
        phase = .searching
        task = Task { [weak self, debounce] in
            if wait { try? await Task.sleep(for: debounce) }
            guard !Task.isCancelled, let self else { return }
            do {
                let found = try await self.search(q)
                guard !Task.isCancelled else { return }
                self.results = found
                self.phase = found.isEmpty ? .nothingFound : .results
            } catch {
                guard !Task.isCancelled else { return }
                self.results = []
                self.lastQuery = nil
                self.phase = (error as? AccountSearchClient.Failure) == .signedOut ? .signedOut : .unavailable
            }
        }
    }

    func retry() { schedule(force: true, wait: false) }

    /// The keyboard's search key: ask now, without waiting for the pause.
    func searchNow() {
        guard phase == .searching || phase == .idle else { return }
        schedule(force: true, wait: false)
    }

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
