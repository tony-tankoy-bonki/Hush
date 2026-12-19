import Foundation

/// Decides which Instagram pages never open. Kept identical to shouldBlockPath in hush.js.
enum URLBlocker {
    static func shouldBlock(url: URL, settings: HushSettings) -> Bool {
        guard let host = url.host?.lowercased(),
              host == "instagram.com" || host.hasSuffix(".instagram.com") else { return false }
        return shouldBlock(path: url.path, settings: settings)
    }

    static func shouldBlock(path rawPath: String, settings: HushSettings) -> Bool {
        let path = rawPath.isEmpty ? "/" : rawPath.lowercased()
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if settings.hideReels {
            // /reels/, /reels/ID: the endless Reels feed
            if parts.first == "reels" { return true }
            // /reel/ID: one reel, e.g. sent in DMs. Allowed unless the user turns that off.
            if parts.first == "reel", !settings.allowSingleReels { return true }
            // /username/reels/ (profile Reels tab)
            if parts.count == 2, parts[1] == "reels" { return true }
        }
        if settings.hideExplore, parts.first == "explore" {
            // Search lives under /explore/search/ and stays allowed.
            if parts.count >= 2, parts[1] == "search" { return false }
            return true
        }
        return false
    }

    /// Schemes that belong to another app (Mail, Phone, Messages, FaceTime,
    /// Maps). WebKit can't load them; a tapped one opens that app.
    static let otherAppSchemes: Set<String> = ["mailto", "tel", "sms", "facetime", "facetime-audio", "maps"]

    static func opensInOtherApp(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return otherAppSchemes.contains(scheme)
    }

    /// Links that should open in Safari instead of inside the app.
    static func isExternal(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        guard let host = url.host?.lowercased() else { return false }
        let allowed = ["instagram.com", "facebook.com", "fbcdn.net", "cdninstagram.com", "fbsbx.com"]
        return !allowed.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
