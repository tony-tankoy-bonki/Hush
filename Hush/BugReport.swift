import Foundation

/// A bug report the user writes and sends themselves (bugs only, no feature requests).
///
/// A report contains exactly:
/// - what the user types ("What went wrong" and, optionally, "What I was doing");
/// - four facts: the app version, the build number, the iOS version and the
///   iPhone model (its name, e.g. "iPhone 18 Pro", worked out from the hardware
///   identifier);
/// - only if the user leaves "Include crash details" on: a short "Crash details"
///   section about Hush's latest crash, from Apple's MetricKit (date, build
///   number, exception type, code and signal, Apple's termination reason and the
///   top lines of the crashed thread as binary name plus offset). See `CrashSummary`.
/// Nothing else: no web content, cookies, screenshots or account details.
struct BugReport: Equatable {
    /// Where reports are emailed. The owner must choose an address (for example a
    /// dedicated support inbox) before setting this. While it is nil, reports open
    /// a pre-filled GitHub issue instead.
    static let supportEmail: String? = nil

    static let newIssueURL = "https://github.com/tony-tankoy-bonki/tony-tankoy-bonki.github.io/issues/new"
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
                              model: modelName(machineIdentifier(), isSimulator: isSimulator))
        }

        static var isSimulator: Bool {
            #if targetEnvironment(simulator)
            return true
            #else
            return false
            #endif
        }

        /// The name people know their phone by, e.g. "iPhone 18 Pro" for
        /// "iPhone19,2". An identifier that isn't listed yet (a newer phone)
        /// shows as "iPhone (iPhone19,9)"; the simulator as "Simulator (…)".
        static func modelName(_ identifier: String, isSimulator: Bool = false) -> String {
            if isSimulator { return "Simulator (\(identifier))" }
            if let name = modelNames[identifier] { return name }
            return identifier.hasPrefix("iPhone") ? "iPhone (\(identifier))" : identifier
        }

        /// Hardware identifiers of recent iPhones. Only identifiers confirmed by
        /// public listings (everymac.com, theapplewiki.com) or a real device.
        static let modelNames: [String: String] = [
            "iPhone12,1": "iPhone 11",
            "iPhone12,3": "iPhone 11 Pro",
            "iPhone12,5": "iPhone 11 Pro Max",
            "iPhone12,8": "iPhone SE (2nd generation)",
            "iPhone13,1": "iPhone 12 mini",
            "iPhone13,2": "iPhone 12",
            "iPhone13,3": "iPhone 12 Pro",
            "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,4": "iPhone 13 mini",
            "iPhone14,5": "iPhone 13",
            "iPhone14,2": "iPhone 13 Pro",
            "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,6": "iPhone SE (3rd generation)",
            "iPhone14,7": "iPhone 14",
            "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro",
            "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone15,4": "iPhone 15",
            "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro",
            "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,3": "iPhone 16",
            "iPhone17,4": "iPhone 16 Plus",
            "iPhone17,1": "iPhone 16 Pro",
            "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,5": "iPhone 16e",
            "iPhone18,3": "iPhone 17",
            "iPhone18,4": "iPhone Air",
            "iPhone18,1": "iPhone 17 Pro",
            "iPhone18,2": "iPhone 17 Pro Max",
            "iPhone18,5": "iPhone 17e",
            "iPhone19,2": "iPhone 18 Pro",
            "iPhone19,3": "iPhone 18 Pro Max",
            "iPhone19,7": "iPhone 18 Pro Max",
            "iPhone19,4": "iPhone Duo",
        ]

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
    /// Crash details the user chose to include (nil when there are none or they
    /// switched them off).
    var crash: CrashSummary? = nil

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
    /// `crashFrames` and `crashReasonLimit` shorten the crash section;
    /// the device lines are never cut.
    func text(limit: Int?, crashFrames: Int = CrashSummary.maxFrames,
              crashReasonLimit: Int = CrashSummary.maxReasonLength) -> String {
        var wrong = Self.clean(whatWentWrong)
        var doing = Self.clean(whatWereYouDoing)
        if let limit = limit {
            wrong = Self.truncate(wrong, to: limit)
            doing = Self.truncate(doing, to: limit)
        }
        var parts = ["What went wrong:\n" + wrong]
        if !doing.isEmpty { parts.append("What I was doing:\n" + doing) }
        if let crash = crash { parts.append(crash.text(maxFrames: crashFrames, reasonLimit: crashReasonLimit)) }
        parts.append(deviceLines.joined(separator: "\n"))
        return parts.joined(separator: "\n\n")
    }

    /// A pre-filled "new issue" link, at most `maxIssueURLLength` characters.
    /// To fit, crash frames are dropped first, then the crash reason is shortened,
    /// and only then are long descriptions shortened (ending in "…").
    func githubIssueURL() -> URL {
        var frames = CrashSummary.maxFrames
        var reason = CrashSummary.maxReasonLength
        func link(_ limit: Int?) -> String {
            Self.newIssueURL + "?title=" + Self.encode(title) + "&body="
                + Self.encode(text(limit: limit, crashFrames: frames, crashReasonLimit: reason))
        }
        var best = link(nil)
        if crash != nil {
            while best.count > Self.maxIssueURLLength && frames > 0 { frames -= 1; best = link(nil) }
            while best.count > Self.maxIssueURLLength && reason > 0 { reason = max(reason - 20, 0); best = link(nil) }
        }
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
