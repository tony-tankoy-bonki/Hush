import Foundation

/// A bug report the user writes and sends themselves (bugs only, no feature requests).
///
/// Besides what the user types, a report contains exactly four facts: the app
/// version, the build number, the iOS version and the iPhone model identifier.
/// Nothing else: no web content, cookies, screenshots or account details.
struct BugReport: Equatable {
    /// Where reports are emailed. The owner must choose an address (for example a
    /// dedicated support inbox) before setting this. While it is nil, reports open
    /// a pre-filled GitHub issue instead.
    static let supportEmail: String? = nil

    static let newIssueURL = "https://github.com/tony-tankoy-bonki/InstaHush/issues/new"
    /// Keeps the GitHub link well under browser and server URL limits.
    static let maxIssueURLLength = 6000

    /// The only facts about the phone that a report includes.
    struct DeviceInfo: Equatable {
        var appVersion: String
        var build: String
        var systemVersion: String
        var model: String

        static var current: DeviceInfo {
            let info = Bundle.main.infoDictionary ?? [:]
            let v = ProcessInfo.processInfo.operatingSystemVersion
            var system = "\(v.majorVersion).\(v.minorVersion)"
            if v.patchVersion > 0 { system += ".\(v.patchVersion)" }
            return DeviceInfo(appVersion: info["CFBundleShortVersionString"] as? String ?? "?",
                              build: info["CFBundleVersion"] as? String ?? "?",
                              systemVersion: system,
                              model: machineIdentifier())
        }

        /// "Version 0.1.0 (build 1)", shown at the bottom of Settings.
        var versionLabel: String { "Version \(appVersion) (build \(build))" }

        /// The hardware model, e.g. "iPhone15,2" (from utsname). In the simulator,
        /// the model it simulates.
        static func machineIdentifier() -> String {
            if let sim = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"], !sim.isEmpty {
                return sim
            }
            var info = utsname()
            uname(&info)
            let bytes = Mirror(reflecting: info.machine).children.compactMap { child -> UInt8? in
                guard let c = child.value as? Int8, c != 0 else { return nil }
                return UInt8(bitPattern: c)
            }
            let id = String(decoding: bytes, as: UTF8.self)
            return id.isEmpty ? "unknown" : id
        }
    }

    var whatWentWrong: String
    var whatWereYouDoing: String = ""
    var device: DeviceInfo

    /// A report needs at least a description of what went wrong.
    var canSend: Bool { !Self.clean(whatWentWrong).isEmpty }

    /// "Bug: " plus the first line of the description, kept short.
    var title: String {
        let firstLine = Self.clean(whatWentWrong).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return "Bug: " + Self.truncate(firstLine.isEmpty ? "Report" : firstLine, to: 80)
    }

    /// The device lines, exactly as they appear at the end of every report.
    var deviceLines: [String] {
        ["App version: \(device.appVersion) (build \(device.build))",
         "iOS version: \(device.systemVersion)",
         "iPhone model: \(device.model)"]
    }

    var body: String { text(limit: nil) }

    /// The report text. `limit` caps each of the user's fields (in characters);
    /// the device lines are never cut.
    func text(limit: Int?) -> String {
        var wrong = Self.clean(whatWentWrong)
        var doing = Self.clean(whatWereYouDoing)
        if let limit = limit {
            wrong = Self.truncate(wrong, to: limit)
            doing = Self.truncate(doing, to: limit)
        }
        var parts = ["What went wrong:\n" + wrong]
        if !doing.isEmpty { parts.append("What I was doing:\n" + doing) }
        parts.append(deviceLines.joined(separator: "\n"))
        return parts.joined(separator: "\n\n")
    }

    /// A pre-filled "new issue" link, at most `maxIssueURLLength` characters.
    /// Long descriptions are shortened (ending in "…") to fit.
    func githubIssueURL() -> URL {
        func link(_ limit: Int?) -> String {
            Self.newIssueURL + "?title=" + Self.encode(title) + "&body=" + Self.encode(text(limit: limit))
        }
        var best = link(nil)
        if best.count > Self.maxIssueURLLength {
            // Largest per-field limit that still fits.
            var lo = 0, hi = max(Self.clean(whatWentWrong).count, Self.clean(whatWereYouDoing).count)
            best = link(0)
            while lo <= hi {
                let mid = (lo + hi) / 2
                let candidate = link(mid)
                if candidate.count <= Self.maxIssueURLLength { best = candidate; lo = mid + 1 } else { hi = mid - 1 }
            }
        }
        return URL(string: best) ?? URL(string: Self.newIssueURL)!
    }

    /// Percent-encodes everything except unreserved characters, so "+", "&", "#"
    /// and newlines survive in a query value.
    static func encode(_ s: String) -> String {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func truncate(_ s: String, to limit: Int) -> String {
        guard s.count > limit else { return s }
        guard limit > 0 else { return "" }
        return String(s.prefix(max(limit - 1, 0))).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}
