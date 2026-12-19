import Foundation
import MetricKit

/// A short, technical summary of one crash of Hush, built from Apple's MetricKit.
/// It never leaves the phone on its own: it is only added to a bug report the
/// person writes and sends themselves, and only if they leave it switched on.
struct CrashSummary: Codable, Equatable {
    var date: Date
    /// The build number of Hush that crashed (MetricKit's applicationBuildVersion).
    var appVersion: String
    var exceptionType: Int?
    var exceptionCode: Int?
    var signal: Int?
    /// Apple's short termination reason, at most `maxReasonLength` characters.
    var terminationReason: String?
    /// The top frames of the crashed thread, e.g. "Hush +0x1a2b3c".
    var frames: [String]

    static let maxReasonLength = 200
    static let maxFrames = 8
    /// Caps any single line (a frame or the version) in the report text.
    static let maxLineLength = 120

    /// The "Crash details" section of a bug report, in plain text. `maxFrames`
    /// and `reasonLimit` let a report shorten it to fit a link.
    func text(maxFrames: Int = CrashSummary.maxFrames, reasonLimit: Int = CrashSummary.maxReasonLength) -> String {
        var lines = ["Crash details:",
                     "Date: " + Self.dateFormatter.string(from: date),
                     "App build: " + BugReport.truncate(appVersion, to: 40)]
        var codes: [String] = []
        if let t = exceptionType { codes.append("exception type \(t)") }
        if let c = exceptionCode { codes.append("code \(c)") }
        if let s = signal { codes.append("signal \(s)") }
        if !codes.isEmpty { lines.append("Exception: " + codes.joined(separator: ", ")) }
        if let reason = terminationReason.map(BugReport.clean), !reason.isEmpty, reasonLimit > 0 {
            lines.append("Reason: " + BugReport.truncate(reason, to: reasonLimit))
        }
        let shown = frames.prefix(max(maxFrames, 0))
        if !shown.isEmpty {
            lines.append("Top frames:")
            lines += shown.map { BugReport.truncate($0, to: Self.maxLineLength) }
        }
        return lines.joined(separator: "\n")
    }

    /// Fixed, locale-free format (UTC), e.g. "2026-12-17 09:30 UTC".
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm 'UTC'"
        return f
    }()
}

/// Keeps short summaries of Hush's recent crashes, on the phone only.
///
/// MetricKit hands the app its own crash diagnostics (usually on the next launch).
/// No third-party SDK and no network: the newest few summaries are kept in
/// UserDefaults until the person includes one in a bug report, which clears them.
final class CrashReports: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashReports()

    static let storageKey = "hush.crashes.v1"
    /// The newest crash date already taken in, so past payloads MetricKit hands
    /// over again on later launches are not added back after `clear()`.
    static let seenKey = "hush.crashes.seenUntil.v1"
    static let maxKept = 3

    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
    }

    /// Subscribes to MetricKit and takes in any diagnostics delivered earlier.
    /// Subscribing is quick; reading and summarising the earlier payloads
    /// happens off the main thread so it never slows Hush's launch.
    func start() {
        let manager = MXMetricManager.shared
        manager.add(self)
        DispatchQueue.global(qos: .utility).async { [self] in
            didReceive(manager.pastDiagnosticPayloads)
        }
    }

    // MARK: MXMetricManagerSubscriber

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        var summaries: [CrashSummary] = []
        for payload in payloads {
            for diagnostic in payload.crashDiagnostics ?? [] {
                summaries.append(Self.summary(date: payload.timeStampEnd,
                                              appVersion: diagnostic.metaData.applicationBuildVersion,
                                              exceptionType: diagnostic.exceptionType,
                                              exceptionCode: diagnostic.exceptionCode,
                                              signal: diagnostic.signal,
                                              terminationReason: diagnostic.terminationReason,
                                              callStackJSON: diagnostic.callStackTree.jsonRepresentation()))
            }
        }
        ingest(summaries)
    }

    /// Usage metrics are not used.
    func didReceive(_ payloads: [MXMetricPayload]) {}

    // MARK: Pure helpers

    static func summary(date: Date, appVersion: String, exceptionType: NSNumber?, exceptionCode: NSNumber?,
                        signal: NSNumber?, terminationReason: String?, callStackJSON: Data) -> CrashSummary {
        let reason = terminationReason.map(BugReport.clean).flatMap { $0.isEmpty ? nil : $0 }
        return CrashSummary(date: date,
                            appVersion: appVersion,
                            exceptionType: exceptionType?.intValue,
                            exceptionCode: exceptionCode?.intValue,
                            signal: signal?.intValue,
                            terminationReason: reason.map { BugReport.truncate($0, to: CrashSummary.maxReasonLength) },
                            frames: frames(fromCallStackJSON: callStackJSON, limit: CrashSummary.maxFrames))
    }

    /// The top `limit` frames of the crashed (attributed) thread, as
    /// "binaryName +0xoffset", from MXCallStackTree's JSON. Any unexpected shape
    /// gives [] rather than a crash.
    static func frames(fromCallStackJSON data: Data, limit: Int = 8) -> [String] {
        guard limit > 0,
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let stacks = root["callStacks"] as? [[String: Any]], !stacks.isEmpty else { return [] }
        let thread = stacks.first { ($0["threadAttributed"] as? Bool) == true } ?? stacks[0]
        // The first root frame is where the thread was; each frame's subFrames
        // lead to the code that called it.
        var result: [String] = []
        var level = thread["callStackRootFrames"] as? [[String: Any]]
        while let frame = level?.first, result.count < limit {
            let name = (frame["binaryName"] as? String).map(BugReport.clean).flatMap { $0.isEmpty ? nil : $0 } ?? "?"
            if let offset = (frame["offsetIntoBinaryTextSegment"] as? NSNumber)?.uint64Value {
                result.append("\(name) +0x" + String(offset, radix: 16))
            } else {
                result.append(name)
            }
            level = frame["subFrames"] as? [[String: Any]]
        }
        return result
    }

    // MARK: Storage

    /// Takes in new crashes from MetricKit, skipping any already seen before.
    /// MetricKit may deliver on its own queue while launch's past payloads are
    /// read, so the check and the add happen under one lock.
    func ingest(_ summaries: [CrashSummary]) {
        lock.lock(); defer { lock.unlock() }
        let seen = defaults.object(forKey: Self.seenKey) as? Date ?? .distantPast
        let fresh = summaries.filter { $0.date > seen }
        if let newest = fresh.map(\.date).max() { defaults.set(newest, forKey: Self.seenKey) }
        addLocked(fresh)
    }

    /// Adds summaries, keeping only the newest `maxKept`.
    func add(_ summaries: [CrashSummary]) {
        lock.lock(); defer { lock.unlock() }
        addLocked(summaries)
    }

    private func addLocked(_ summaries: [CrashSummary]) {
        guard !summaries.isEmpty else { return }
        var all = load()
        for s in summaries where !all.contains(s) { all.append(s) }
        all.sort { $0.date > $1.date }
        save(Array(all.prefix(Self.maxKept)))
    }

    /// All kept summaries, newest first.
    func all() -> [CrashSummary] {
        lock.lock(); defer { lock.unlock() }
        return load()
    }

    /// The newest crash from the last `within` seconds, if any.
    func latest(within: TimeInterval = 14 * 86400, now: Date = Date()) -> CrashSummary? {
        all().filter { now.timeIntervalSince($0.date) <= within }.max { $0.date < $1.date }
    }

    /// Forgets every kept crash (after one was sent in a report).
    func clear() {
        lock.lock(); defer { lock.unlock() }
        defaults.removeObject(forKey: Self.storageKey)
    }

    private func load() -> [CrashSummary] {
        guard let data = defaults.data(forKey: Self.storageKey),
              let list = try? JSONDecoder().decode([CrashSummary].self, from: data) else { return [] }
        return list.sorted { $0.date > $1.date }
    }

    private func save(_ list: [CrashSummary]) {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: Self.storageKey) }
    }
}
