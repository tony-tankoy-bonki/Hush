import Foundation

/// One thing that works differently in Hush because it shows Instagram's mobile
/// website. Plain data from limits.json, never code.
struct HushLimit: Equatable, Identifiable {
    enum Instead: String { case instagram, safari, none }

    var id: String
    var group: String
    var title: String
    var text: String
    var instead: Instead
    var contextual: Bool
    var confirmed: Bool
    var updated: String
}

/// Strict checks for limits from the bundle, the cache or the network. Anything
/// that isn't schema version 1 is refused; inside it, each entry that breaks a
/// rule is dropped on its own and the rest are kept.
enum LimitsValidator {
    static let schemaVersion = 1
    static let maxBytes = 64 * 1024
    static let maxEntries = 60
    /// The groups the How Hush works page shows, in this order.
    static let groups = ["Posting", "Comments", "Messages", "Alerts", "Account"]
    static let maxTitleLength = 80
    static let maxTextLength = 300

    static func validate(data: Data, response: URLResponse?) -> [HushLimit]? {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme?.lowercased() == "https",
              RulesValidator.isJSONType(http.mimeType) else { return nil }
        return validate(data)
    }

    static func validate(_ data: Data) -> [HushLimit]? {
        guard !data.isEmpty, data.count <= maxBytes,
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = object as? [String: Any], isVersionOne(dict["version"]),
              let array = dict["limits"] as? [Any] else { return nil }
        var out: [HushLimit] = []
        for raw in array {
            guard let item = limit(from: raw), !out.contains(where: { $0.id == item.id }) else { continue }
            out.append(item)
            if out.count == maxEntries { break }
        }
        return out
    }

    private static func isVersionOne(_ value: Any?) -> Bool {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
        return number.doubleValue == Double(schemaVersion)
    }

    private static func isBool(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    static func limit(from raw: Any) -> HushLimit? {
        guard let d = raw as? [String: Any],
              let id = d["id"] as? String, isValidID(id),
              let group = d["group"] as? String, groups.contains(group),
              let title = d["title"] as? String, isValidText(title, max: maxTitleLength),
              let text = d["text"] as? String, isValidText(text, max: maxTextLength),
              let insteadRaw = d["instead"] as? String, let instead = HushLimit.Instead(rawValue: insteadRaw),
              let contextual = isBool(d["contextual"]),
              let confirmed = isBool(d["confirmed"]),
              let updated = d["updated"] as? String, isValidDate(updated) else { return nil }
        return HushLimit(id: id, group: group, title: title, text: text, instead: instead,
                         contextual: contextual, confirmed: confirmed, updated: updated)
    }

    static func isValidID(_ s: String) -> Bool {
        s.range(of: #"^[a-z0-9][a-z0-9-]{0,39}$"#, options: .regularExpression) != nil
    }

    static func isValidDate(_ s: String) -> Bool {
        s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
    }

    /// Plain text only: no control characters, no markup.
    static func isValidText(_ s: String, max: Int) -> Bool {
        guard !s.isEmpty, s.count <= max, s == s.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.contains("<"), !s.contains(">") else { return false }
        return !s.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator, .format: return true
            default: return false
            }
        }
    }
}

/// Keeps the current list of limits: the bundled limits.json at first, then the
/// last good copy fetched from Hush's own site (checked at most every 12 hours).
/// Only entries with "confirmed": true are ever shown. Main thread only.
final class LimitsStore: ObservableObject {
    static let shared = LimitsStore()

    static let remoteURL = URL(string: "https://tony-tankoy-bonki.github.io/Hush/limits.json")!
    static let refreshInterval: TimeInterval = 12 * 60 * 60
    /// After a failed check (offline, a broken file), try again this soon.
    static let retryInterval: TimeInterval = 60 * 60
    static let lastCheckKey = "limitsLastCheck"

    @Published private(set) var all: [HushLimit]
    private let defaults: UserDefaults
    private let cacheURL: URL?
    private var fetching = false

    static var defaultCacheURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Hush", isDirectory: true)
            .appendingPathComponent("limits.json")
    }

    init(defaults: UserDefaults = .standard,
         cacheURL: URL? = LimitsStore.defaultCacheURL,
         bundledURL: URL? = Bundle.main.url(forResource: "limits", withExtension: "json")) {
        self.defaults = defaults
        self.cacheURL = cacheURL
        let load: (URL?) -> [HushLimit]? = { url in
            url.flatMap { try? Data(contentsOf: $0) }.flatMap { LimitsValidator.validate($0) }
        }
        all = load(cacheURL) ?? load(bundledURL) ?? []
    }

    /// What people see: confirmed entries only.
    var confirmed: [HushLimit] { all.filter(\.confirmed) }

    func limit(id: String) -> HushLimit? { confirmed.first { $0.id == id } }

    /// Confirmed entries by group, in the fixed group order; empty groups left out.
    var groupedConfirmed: [(group: String, items: [HushLimit])] {
        LimitsValidator.groups.compactMap { name in
            let items = confirmed.filter { $0.group == name }
            return items.isEmpty ? nil : (group: name, items: items)
        }
    }

    /// A check that failed is stale again `retryInterval` after it started,
    /// not a whole `refreshInterval` later.
    func checkFailed(at start: Date) {
        defaults.set(start.addingTimeInterval(Self.retryInterval - Self.refreshInterval), forKey: Self.lastCheckKey)
    }

    func isStale(now: Date = Date()) -> Bool {
        guard let last = defaults.object(forKey: Self.lastCheckKey) as? Date else { return true }
        return now.timeIntervalSince(last) >= Self.refreshInterval || now < last
    }

    /// Fetches a new list if the last check is 12 hours old or more. No cookies,
    /// no cache, nothing about the person is sent.
    func refreshIfStale(now: Date = Date()) {
        guard !fetching, isStale(now: now) else { return }
        #if DEBUG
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
            let fresh = data.flatMap { LimitsValidator.validate(data: $0, response: response) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.fetching = false
                if let fresh, let data { self.adopt(fresh, raw: data) } else { self.checkFailed(at: now) }
            }
        }.resume()
        session.finishTasksAndInvalidate()
    }

    /// Uses a validated list from now on and keeps it for later launches.
    func adopt(_ new: [HushLimit], raw: Data? = nil) {
        if let url = cacheURL, let raw {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try? raw.write(to: url, options: .atomic)
        }
        if new != all { all = new }
    }
}
