import Foundation
import SwiftUI

/// What InstaHush hides. Saved in UserDefaults and passed to hush.js as window.__instahush.
struct HushSettings: Codable, Equatable {
    var hideReels = true
    var allowSingleReels = true
    var hideExplore = true
    var hideSuggested = true
    var limitFeed = false
    var feedLimit = 20
    var hideStories = false
    var followingFeed = true
    var messageAlerts = true
    var hideAds = false // no switch for it (App Store / Meta risk)

    /// Where the app opens. GUESS: ?variant=following shows only accounts you follow, newest first.
    var homeURL: URL {
        URL(string: followingFeed ? "https://www.instagram.com/?variant=following" : "https://www.instagram.com/")!
    }

    init() {}

    /// Missing keys (e.g. a setting added in a newer version) fall back to defaults
    /// instead of resetting every toggle.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = HushSettings()
        hideReels = try c.decodeIfPresent(Bool.self, forKey: .hideReels) ?? d.hideReels
        allowSingleReels = try c.decodeIfPresent(Bool.self, forKey: .allowSingleReels) ?? d.allowSingleReels
        hideExplore = try c.decodeIfPresent(Bool.self, forKey: .hideExplore) ?? d.hideExplore
        hideSuggested = try c.decodeIfPresent(Bool.self, forKey: .hideSuggested) ?? d.hideSuggested
        limitFeed = try c.decodeIfPresent(Bool.self, forKey: .limitFeed) ?? d.limitFeed
        feedLimit = try c.decodeIfPresent(Int.self, forKey: .feedLimit) ?? d.feedLimit
        hideStories = try c.decodeIfPresent(Bool.self, forKey: .hideStories) ?? d.hideStories
        followingFeed = try c.decodeIfPresent(Bool.self, forKey: .followingFeed) ?? d.followingFeed
        messageAlerts = try c.decodeIfPresent(Bool.self, forKey: .messageAlerts) ?? d.messageAlerts
        hideAds = try c.decodeIfPresent(Bool.self, forKey: .hideAds) ?? d.hideAds
    }

    static let storageKey = "hushSettings"

    static func load(from defaults: UserDefaults = .standard) -> HushSettings {
        guard let data = defaults.data(forKey: storageKey),
              let s = try? JSONDecoder().decode(HushSettings.self, from: data) else { return HushSettings() }
        return s
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.storageKey) }
    }

    var json: String {
        (try? String(data: JSONEncoder().encode(self), encoding: .utf8)) ?? "{}"
    }
}

final class SettingsStore: ObservableObject {
    @Published var settings: HushSettings {
        didSet {
            settings.save()
            // Turning message alerts off stops background inbox checks right away.
            if oldValue.messageAlerts && !settings.messageAlerts { MessageAlerts.shared.cancelRefresh() }
        }
    }
    init() {
        var s = HushSettings.load()
        s.hideReels = true // Reels are always hidden; there is no switch for them.
        s.limitFeed = false // tony removed "Stop the feed after N posts" (17 Dec).
        s.hideAds = false // Ignore retired preferences in older installs.
        settings = s
    }
}

extension Color {
    /// Brand indigo (AccentColor in the asset catalog; light and dark variants).
    static let hush = Color("AccentColor")
}
