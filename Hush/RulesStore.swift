import Foundation

/// Hide rules that can be updated without an app release: plain data (CSS
/// selectors, heading texts and page paths), never code. hush.js reads them as
/// `window.__instahushRules` and decides what to do with each string.
struct HushRules: Equatable {
    var hideSelectors: [String] = []
    var hideHeadings: [String] = []
    var blockPaths: [String] = []

    static let empty = HushRules()

    /// Safe to place straight into a script: JSON from validated strings only.
    var json: String {
        let object: [String: Any] = ["version": RulesValidator.schemaVersion,
                                     "hideSelectors": hideSelectors,
                                     "hideHeadings": hideHeadings,
                                     "blockPaths": blockPaths]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return Self.emptyJSON }
        // Line and paragraph separators are rejected by the validator; escape
        // them anyway, as older JavaScript engines treat them as line breaks.
        return text.replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    static let emptyJSON = #"{"blockPaths":[],"hideHeadings":[],"hideSelectors":[],"version":1}"#
}

/// Strict checks for rules from the bundle, the cache or the network.
/// Anything that isn't schema version 1 is refused; inside it, each item that
/// breaks a rule is dropped on its own and the rest are kept.
enum RulesValidator {
    static let schemaVersion = 1
    static let maxBytes = 64 * 1024
    static let maxSelectors = 50
    static let maxSelectorLength = 200
    static let maxHeadings = 30
    static let maxHeadingLength = 60
    static let maxPaths = 20
    static let maxPathLength = 100

    /// Characters a hide selector may never contain: no rule blocks, no
    /// at-rules, no statement breaks, no markup.
    private static let selectorForbidden = Set("{}<;@")
    /// Selectors that would hide the whole page.
    private static let selectorTooBroad: Set<String> = ["*", "html", "body", ":root", "html body", "html > body"]

    /// A network response: HTTPS, status 200, a JSON content type, at most 64 KB.
    static func validate(data: Data, response: URLResponse?) -> HushRules? {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme?.lowercased() == "https",
              isJSONType(http.mimeType) else { return nil }
        return validate(data)
    }

    static func isJSONType(_ mime: String?) -> Bool {
        guard let mime = mime?.lowercased() else { return false }
        return mime == "application/json" || mime == "text/json" || mime.hasSuffix("+json")
    }

    static func validate(_ data: Data) -> HushRules? {
        guard !data.isEmpty, data.count <= maxBytes,
              let object = try? JSONSerialization.jsonObject(with: data, options: []) else { return nil }
        return validate(object: object)
    }

    static func validate(object: Any) -> HushRules? {
        guard let dict = object as? [String: Any], isVersionOne(dict["version"]) else { return nil }
        return HushRules(
            hideSelectors: items(dict["hideSelectors"], limit: maxSelectors, where: isValidSelector),
            hideHeadings: items(dict["hideHeadings"], limit: maxHeadings, where: isValidHeading),
            blockPaths: items(dict["blockPaths"], limit: maxPaths, where: isValidPath))
    }

    /// Exactly the number 1 (not true, not "1", not 1.5).
    private static func isVersionOne(_ value: Any?) -> Bool {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
        return number.doubleValue == Double(schemaVersion)
    }

    /// The valid strings of an array, trimmed, without repeats, at most `limit`.
    /// Anything that isn't an array of strings gives no items.
    private static func items(_ value: Any?, limit: Int, where valid: (String) -> Bool) -> [String] {
        guard let array = value as? [Any] else { return [] }
        var out: [String] = []
        for case let raw as String in array {
            let s = raw.trimmingCharacters(in: .whitespaces)
            guard valid(s), !out.contains(s) else { continue }
            out.append(s)
            if out.count == limit { break }
        }
        return out
    }

    static func isValidSelector(_ s: String) -> Bool {
        guard !s.isEmpty, s.count <= maxSelectorLength, !hasControlCharacters(s),
              !s.contains(where: { selectorForbidden.contains($0) }) else { return false }
        let collapsed = s.lowercased().split(whereSeparator: { $0 == " " }).joined(separator: " ")
        return !selectorTooBroad.contains(collapsed)
    }

    static func isValidHeading(_ s: String) -> Bool {
        !s.isEmpty && s.count <= maxHeadingLength && !hasControlCharacters(s) && !s.contains("<")
    }

    static func isValidPath(_ s: String) -> Bool {
        s.count <= maxPathLength && s.range(of: #"^/[A-Za-z0-9/_-]+$"#, options: .regularExpression) != nil
    }

    /// Control characters, including tabs, new lines and Unicode line or
    /// paragraph separators.
    private static func hasControlCharacters(_ s: String) -> Bool {
        s.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator, .format: return true
            default: return false
            }
        }
    }
}

/// Keeps the current hide rules: the bundled rules.json at first, then the
/// last good copy fetched from Hush's own site (checked at most every 12
/// hours, and on launch when it's older than that). Main thread only.
final class RulesStore {
    static let shared = RulesStore()

    static let remoteURL = URL(string: "https://tony-tankoy-bonki.github.io/Hush/rules.json")!
    static let refreshInterval: TimeInterval = 12 * 60 * 60
    /// After a failed check (offline, a broken file), try again this soon.
    static let retryInterval: TimeInterval = 60 * 60
    static let lastCheckKey = "rulesLastCheck"

    private(set) var rules: HushRules
    private(set) var json: String
    private let defaults: UserDefaults
    private let cacheURL: URL?
    private var fetching = false

    static var defaultCacheURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Hush", isDirectory: true)
            .appendingPathComponent("rules.json")
    }

    init(defaults: UserDefaults = .standard,
         cacheURL: URL? = RulesStore.defaultCacheURL,
         bundledURL: URL? = Bundle.main.url(forResource: "rules", withExtension: "json")) {
        self.defaults = defaults
        self.cacheURL = cacheURL
        let load: (URL?) -> HushRules? = { url in
            url.flatMap { try? Data(contentsOf: $0) }.flatMap { RulesValidator.validate($0) }
        }
        let initial = load(cacheURL) ?? load(bundledURL) ?? .empty
        rules = initial
        json = initial.json
    }

    /// A check that failed is stale again `retryInterval` after it started,
    /// not a whole `refreshInterval` later.
    func checkFailed(at start: Date) {
        defaults.set(start.addingTimeInterval(Self.retryInterval - Self.refreshInterval), forKey: Self.lastCheckKey)
    }

    func isStale(now: Date = Date()) -> Bool {
        guard let last = defaults.object(forKey: Self.lastCheckKey) as? Date else { return true }
        // A clock set back also counts as stale.
        return now.timeIntervalSince(last) >= Self.refreshInterval || now < last
    }

    /// Fetches new rules if the last check is 12 hours old or more. No
    /// cookies, no cache, nothing about the person is sent.
    func refreshIfStale(now: Date = Date()) {
        guard !fetching, isStale(now: now) else { return }
        #if DEBUG
        // Debug builds: never go online under unit tests or --offline-preview.
        if ProcessInfo.processInfo.arguments.contains("--offline-preview") ||
            ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
        #endif
        fetching = true
        // Counts as a check at once, so it isn't asked twice; a failure is
        // tried again after `retryInterval` (see checkFailed).
        defaults.set(now, forKey: Self.lastCheckKey)
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config)
        var request = URLRequest(url: Self.remoteURL)
        request.httpShouldHandleCookies = false
        session.dataTask(with: request) { [weak self] data, response, _ in
            let fresh = data.flatMap { RulesValidator.validate(data: $0, response: response) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.fetching = false
                if let fresh { self.adopt(fresh) } else { self.checkFailed(at: now) }
            }
        }.resume()
        session.finishTasksAndInvalidate()
    }

    /// Uses validated rules from now on (next page load) and keeps them for
    /// later launches.
    func adopt(_ new: HushRules) {
        save(new)
        guard new != rules else { return }
        rules = new
        json = new.json
        NotificationCenter.default.post(name: .hushRulesUpdated, object: nil)
    }

    private func save(_ new: HushRules) {
        guard let url = cacheURL, let data = new.json.data(using: .utf8) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
