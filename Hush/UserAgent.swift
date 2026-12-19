import Foundation

/// Mobile Safari's user agent for the iOS version this iPhone runs, so
/// Instagram serves its normal mobile site (and never a page for an old or
/// unknown browser).
enum HushUserAgent {
    static let string: String = {
        // Same numbers as UIDevice's systemVersion, readable from any thread.
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return make(major: v.majorVersion, minor: v.minorVersion, patch: v.patchVersion)
    }()

    /// Safari's format, e.g. iOS 18.1: "... iPhone OS 18_1 ... Version/18.1 ...".
    /// From iOS 26 Safari keeps the OS part at 18_6 and only Version moves.
    static func make(major: Int, minor: Int, patch: Int) -> String {
        var version = "\(major).\(minor)"
        if patch > 0 { version += ".\(patch)" }
        let os = major >= 26 ? "18_6" : version.replacingOccurrences(of: ".", with: "_")
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(os) like Mac OS X) AppleWebKit/605.1.15 "
            + "(KHTML, like Gecko) Version/\(version) Mobile/15E148 Safari/604.1"
    }
}
