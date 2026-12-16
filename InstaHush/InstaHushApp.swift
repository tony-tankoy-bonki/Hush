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
        WindowGroup { ContentView().environmentObject(store) }
            .onChange(of: phase) { newPhase in
                let enabled = store.settings.messageAlerts
                switch newPhase {
                case .active:
                    MessageAlerts.shared.clearBadge()
                    if enabled { MessageAlerts.shared.requestPermission() }
                case .background:
                    if enabled { MessageAlerts.shared.scheduleRefresh() }
                default: break
                }
            }
            .backgroundTask(.appRefresh(MessageAlerts.refreshTaskID)) {
                MessageAlerts.shared.scheduleRefresh() // keep the chain going
                await MessageAlerts.shared.check(enabled: HushSettings.load().messageAlerts)
            }
    }
}
