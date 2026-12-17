import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: SettingsStore
    @State private var showSettings = false
    @State private var showAlertsPrompt = false
    @Environment(\.scenePhase) private var phase
    @StateObject private var web = WebController()

    var body: some View {
        VStack(spacing: 0) {
            HushTopBar { showSettings = true }
            InstagramWebView(controller: web, settings: store.settings)
        }
        .ignoresSafeArea(.container, edges: .bottom)
            .onAppear {
                // Used by CI to screenshot these screens.
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--show-settings") { showSettings = true }
                if args.contains("--show-alerts-prompt") { showAlertsPrompt = true }
            }
            .onReceive(NotificationCenter.default.publisher(for: .hushPageLoaded)) { _ in maybeAskForAlerts() }
            .onChange(of: phase) { p in if p == .active { maybeAskForAlerts() } }
            .sheet(isPresented: $showAlertsPrompt) {
                AlertsPromptView()
                    .environmentObject(store)
                    .tint(Color.hush)
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(onReload: { web.reload() })
                    .environmentObject(store)
                    .tint(Color.hush)
                    .presentationDetents([.medium, .large])
            }
    }

    /// Ask once, after login, with our own screen first (see AlertsPromptView).
    private func maybeAskForAlerts() {
        guard store.settings.messageAlerts, !showSettings, !showAlertsPrompt,
              !UserDefaults.standard.bool(forKey: AlertsPromptView.shownKey) else { return }
        Task {
            guard await MessageAlerts.shared.permissionStatus() == .notDetermined,
                  await MessageAlerts.shared.isLoggedIn() else { return }
            await MainActor.run { showAlertsPrompt = true }
        }
    }
}
