import Foundation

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

    /// Where the app opens. GUESS: ?variant=following shows only accounts you follow, newest first.
    var homeURL: URL {
        URL(string: followingFeed ? "https://www.instagram.com/?variant=following" : "https://www.instagram.com/")!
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
    @Published var settings: HushSettings { didSet { settings.save() } }
    init() { settings = HushSettings.load() }
}
