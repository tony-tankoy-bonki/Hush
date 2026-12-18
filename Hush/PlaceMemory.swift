import Foundation

/// "Remember your place": when Hush goes to the background, each tab's page
/// (a chat, a profile, a post) is saved; if iOS closes Hush and it is opened
/// again soon, each tab comes back there instead of its first page.
///
/// Home's feed always reopens at the top of Following, by design: feed URLs
/// count as Home's first page and are never restored.
enum PlaceMemory {
    static let key = "hush.place.v1"
    /// A place older than this is stale: the app opens fresh.
    static let maxAge: TimeInterval = 30 * 60

    struct Restore: Equatable {
        var urls: [HushTab: URL] = [:]
        /// The tab that was on screen, if it has a page to come back to.
        var selected: HushTab?
    }

    /// Saves each tab's page (only the restorable ones; nothing to save clears
    /// what was saved before).
    static func save(_ urls: [HushTab: URL], selected: HushTab? = nil, now: Date,
                     settings: HushSettings, roots: [HushTab: URL],
                     defaults: UserDefaults = .standard) {
        var kept: [String: String] = [:]
        for (tab, url) in urls where isRestorable(url, tab: tab, root: roots[tab], settings: settings) {
            kept[tab.rawValue] = url.absoluteString
        }
        guard !kept.isEmpty else { clear(defaults: defaults); return }
        var place: [String: Any] = ["savedAt": now.timeIntervalSince1970, "urls": kept]
        if let selected, kept[selected.rawValue] != nil { place["selected"] = selected.rawValue }
        defaults.set(place, forKey: key)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }

    /// Cold launch: the saved pages to reopen, at most once (the saved place is
    /// cleared whatever the answer). Only tabs listed in `roots` are restored,
    /// so leave out a tab that can't open yet (Profile with no profile path).
    static func takeRestore(now: Date, settings: HushSettings, roots: [HushTab: URL],
                            defaults: UserDefaults = .standard) -> Restore {
        let place = defaults.dictionary(forKey: key)
        clear(defaults: defaults)
        guard let place,
              let savedAt = place["savedAt"] as? Double,
              let raw = place["urls"] as? [String: String] else { return Restore() }
        let age = now.timeIntervalSince1970 - savedAt
        guard age >= 0, age < maxAge else { return Restore() }
        var restore = Restore()
        for (name, string) in raw {
            guard let tab = HushTab(rawValue: name), let root = roots[tab],
                  let url = URL(string: string),
                  isRestorable(url, tab: tab, root: root, settings: settings) else { continue }
            restore.urls[tab] = url
        }
        if let name = place["selected"] as? String, let tab = HushTab(rawValue: name), restore.urls[tab] != nil {
            restore.selected = tab
        }
        return restore
    }

    /// An Instagram page worth coming back to: https on instagram.com, not a
    /// blocked page (URLBlocker), not a sign-in page, and not the tab's own
    /// first page (for Home, any feed URL).
    static func isRestorable(_ url: URL, tab: HushTab, root: URL?, settings: HushSettings) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == "instagram.com" || host == "www.instagram.com" else { return false }
        if URLBlocker.shouldBlock(url: url, settings: settings) { return false }
        let path = normalized(url.path)
        if path.hasPrefix("/accounts/") || path == "/accounts" || path.hasPrefix("/challenge")
            || path.hasPrefix("/login") { return false }
        if tab == .home {
            // The feed, with or without ?variant=following: Home's first page.
            if path == "/" || path == normalized(settings.homeURL.path) { return false }
        }
        if let root, path == normalized(root.path) { return false }
        return true
    }

    /// Lowercased, with one leading slash and no trailing slash ("/" for the top).
    private static func normalized(_ rawPath: String) -> String {
        var p = rawPath.lowercased()
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        if !p.hasPrefix("/") { p = "/" + p }
        return p
    }
}
