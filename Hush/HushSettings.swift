import Foundation
import SwiftUI

/// Hush's internal configuration, passed to hush.js as window.__instahush.
///
/// Hush gives everyone one fixed, calm experience: there are no switches for what
/// is hidden (see `applyingFixedPolicy()`). The fields stay so a future daily limit
/// or remote rules can still adjust them. The only user choice is `messageAlerts`,
/// which is a notification permission, not a hide/show choice.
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

    /// The one calm experience every user gets. Older installs may have saved
    /// other values from the retired switches; those are always overridden.
    func applyingFixedPolicy() -> HushSettings {
        var s = self
        s.hideReels = true          // No Reels feed.
        s.hideExplore = true        // No Explore page.
        s.hideSuggested = true      // No suggested posts or accounts.
        s.hideStories = false       // The Stories bar stays.
        s.allowSingleReels = true   // A reel a friend sends plays once, on its own.
        s.followingFeed = true      // Home opens the people you follow.
        s.limitFeed = false         // Retired "stop the feed after N posts".
        s.hideAds = false           // Never had a switch (App Store / Meta risk).
        return s
    }

    /// Saved settings with the fixed policy applied. Only `messageAlerts` (and the
    /// internal `feedLimit`) survive from what was stored.
    static func load(from defaults: UserDefaults = .standard) -> HushSettings {
        loadSaved(from: defaults).applyingFixedPolicy()
    }

    /// Exactly what is stored, without the fixed policy (for tests and migrations).
    static func loadSaved(from defaults: UserDefaults = .standard) -> HushSettings {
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
    private let defaults: UserDefaults

    @Published var settings: HushSettings {
        didSet {
            // Nothing can switch the protections back off, whoever sets this.
            let fixed = settings.applyingFixedPolicy()
            if fixed != settings { settings = fixed }
            settings.save(to: defaults)
            // Turning message alerts off stops background inbox checks right away.
            if oldValue.messageAlerts && !settings.messageAlerts { MessageAlerts.shared.cancelRefresh() }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let s = HushSettings.load(from: defaults)
        settings = s
        // Overwrite preferences saved by older versions with the fixed policy.
        s.save(to: defaults)
    }
}

extension Color {
    /// Brand indigo (AccentColor in the asset catalog; light and dark variants).
    static let hush = Color("AccentColor")
}
