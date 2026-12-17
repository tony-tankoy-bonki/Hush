import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = MessageAlerts.shared
        return true
    }
}

@main
struct InstaHushApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = SettingsStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .tint(Color.hush)
        }
            .onChange(of: phase) { newPhase in
                let enabled = store.settings.messageAlerts
                switch newPhase {
                case .active:
                    MessageAlerts.shared.clearBadge()
                case .background:
                    Task { await MessageAlerts.shared.scheduleRefreshIfAllowed(enabled: enabled) }
                default: break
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
