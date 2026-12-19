import AppIntents
import Foundation

/// Shortcuts and Siri: open Hush on a page, or ask for this week's time.
/// Everything here runs on the device; nothing is sent anywhere.

/// The pages a shortcut can open. Raw values match `HushTab`.
enum HushTabChoice: String, AppEnum {
    case home, messages, profile

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Hush page"
    static var caseDisplayRepresentations: [HushTabChoice: DisplayRepresentation] = [
        .home: "Home",
        .messages: "Messages",
        .profile: "Profile",
    ]
}

struct OpenHushIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Hush"
    static var description = IntentDescription("Opens Hush on Home, Messages or Profile.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Page", default: .home)
    var page: HushTabChoice

    static var parameterSummary: some ParameterSummary {
        Summary("Open Hush on \(\.$page)")
    }

    init() {}

    init(page: HushTabChoice) {
        self.page = page
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        ShortcutRouter.open(page.rawValue)
        return .result()
    }
}

// Separate, parameterless intents for the spoken shortcuts: iOS 16's App
// Shortcuts metadata can't rely on preset parameter values.
struct OpenHushMessagesIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Messages in Hush"
    static var description = IntentDescription("Opens Hush on Messages.")
    static var openAppWhenRun: Bool = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ShortcutRouter.open(HushTabChoice.messages.rawValue)
        return .result()
    }
}

struct OpenHushProfileIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Profile in Hush"
    static var description = IntentDescription("Opens Hush on your profile.")
    static var openAppWhenRun: Bool = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ShortcutRouter.open(HushTabChoice.profile.rawValue)
        return .result()
    }
}

struct WeekInHushIntent: AppIntent {
    static var title: LocalizedStringResource = "Time in Hush this week"
    static var description = IntentDescription("Tells you how long you’ve spent in Hush this week and today.")
    static var openAppWhenRun: Bool = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let tracker = UsageTracker.shared
        let text = Self.sentence(week: tracker.weekSeconds, today: tracker.todaySeconds)
        return .result(dialog: "\(text)")
    }

    /// "You've spent 2h 10m in Hush this week, 18 min today."
    static func sentence(week: TimeInterval, today: TimeInterval) -> String {
        guard week.isFinite, week >= 60 else { return "You haven’t spent any time in Hush this week." }
        func lower(_ s: String) -> String { s == "Less than a minute" ? "less than a minute" : s }
        return "You’ve spent \(lower(UsageTracker.format(week))) in Hush this week, \(lower(UsageTracker.format(today))) today."
    }
}

struct HushShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenHushIntent(), phrases: [
            "Open \(.applicationName)",
        ])
        AppShortcut(intent: OpenHushMessagesIntent(), phrases: [
            "Open my messages in \(.applicationName)",
            "Show my \(.applicationName) messages",
        ])
        AppShortcut(intent: OpenHushProfileIntent(), phrases: [
            "Open my profile in \(.applicationName)",
        ])
        AppShortcut(intent: WeekInHushIntent(), phrases: [
            "How long have I spent in \(.applicationName) this week",
            "My time in \(.applicationName) this week",
        ])
    }
}

/// Hands a shortcut's page to the tabs. The page is kept until TabsModel takes
/// it, so it also works when the shortcut launches Hush before the tabs exist.
/// Main thread only (App Intents run `perform` on the main actor here, and
/// TabsModel reads it on the main queue). Not marked @MainActor so the
/// non-isolated TabsModel can call it in Swift 5 mode.
enum ShortcutRouter {
    private static var pending: String?

    static func open(_ raw: String) {
        remember(raw)
        NotificationCenter.default.post(name: .hushOpenTab, object: raw)
    }

    /// Stores a page to open later (open() uses it; tests call it directly).
    static func remember(_ raw: String) {
        pending = raw
    }

    /// Returns the waiting page, if any, and clears it.
    static func takePending() -> String? {
        defer { pending = nil }
        return pending
    }
}
