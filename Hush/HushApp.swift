import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = MessageAlerts.shared
        // Listen for purchases from the start (Family Sharing, Ask to Buy, refunds).
        Task { @MainActor in SupporterStore.shared.start() }
        // Crash summaries from MetricKit; kept on the phone, sent only in a bug report.
        CrashReports.shared.start()
        return true
    }
}

@main
struct HushApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = SettingsStore()
    @Environment(\.scenePhase) private var phase
    /// First launch only: a calm welcome before the sign-in page.
    @State private var showWelcome = WelcomeView.shouldShow()

    var body: some Scene {
        WindowGroup {
            ZStack {
                // Loads the sign-in page underneath, so it is ready after the welcome.
                ContentView()
                    .environmentObject(store)
                    .accessibilityHidden(showWelcome)
                    .allowsHitTesting(!showWelcome)
                if showWelcome {
                    WelcomeView { showWelcome = false }
                        // Reduce Motion: a fade, never a slide. (Read from
                        // UIAccessibility: an App's @Environment isn't a view's.)
                        .transition(UIAccessibility.isReduceMotionEnabled ? .opacity : .move(edge: .bottom))
                        .zIndex(1)
                }
            }
            .tint(Color.hush)
            .onAppear { if phase == .active { UsageTracker.shared.start() } }
        }
            .onChange(of: phase) { newPhase in
                let enabled = store.settings.messageAlerts
                switch newPhase {
                case .active:
                    UsageTracker.shared.start()
                    MessageAlerts.shared.clearBadge()
                case .background:
                    Task { await MessageAlerts.shared.scheduleRefreshIfAllowed(enabled: enabled) }
                    UsageTracker.shared.stop()
                default:
                    // Inactive (Control Center, a call, the app switcher): stop
                    // counting, but only redraw the widget once Hush really leaves.
                    UsageTracker.shared.pause()
                }
            }
            .backgroundTask(.appRefresh(MessageAlerts.refreshTaskID)) {
                // Keep the chain going only while alerts are on and permitted.
                let enabled = HushSettings.load().messageAlerts
                await MessageAlerts.shared.scheduleRefreshIfAllowed(enabled: enabled)
                await MessageAlerts.shared.check(enabled: enabled)
            }
    }
}
