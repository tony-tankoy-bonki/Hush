import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: SettingsStore
    @State private var showSettings = false
    @State private var showAlertsPrompt = false
    @Environment(\.scenePhase) private var phase
    @StateObject private var tabs = TabsModel()

    var body: some View {
        VStack(spacing: 0) {
            HushTopBar(showActions: tabs.showBar,
                       onCreate: { tabs.instagramAction("create", settings: store.settings) },
                       onActivity: { tabs.instagramAction("activity", settings: store.settings) },
                       onSettings: { showSettings = true })
            ZStack {
                ForEach(tabs.opened) { tab in
                    InstagramWebView(controller: tabs.controller(tab), settings: store.settings,
                                     startURL: tabs.startURL(tab, settings: store.settings),
                                     isActive: tabs.selected == tab,
                                     onState: tabs.update)
                        // The moon, only while this tab has nothing to show yet.
                        .overlay { MoonLoadingOverlay(controller: tabs.controller(tab)) }
                        .opacity(tabs.selected == tab ? 1 : 0)
                        .allowsHitTesting(tabs.selected == tab)
                        .accessibilityHidden(tabs.selected != tab)
                }
            }
            // Behind every tab: the app's own background, never white.
            .background(Color(uiColor: .systemBackground))
            // A calm note (e.g. signed out) over the top of the page only.
            .overlay(alignment: .top) {
                ZStack {
                    if let notice = tabs.notice {
                        NoticeCard(kind: notice) { tabs.dismissNotice() }
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .clipped() // slides in from under the top bar, not over it
                .animation(.easeOut(duration: 0.25), value: tabs.notice)
            }
            .onAppear { tabs.syncRoots(settings: store.settings) }
            .onChange(of: tabs.opened) { _ in tabs.syncRoots(settings: store.settings) }
            .onChange(of: tabs.state) { _ in tabs.syncRoots(settings: store.settings) }
            .onChange(of: store.settings) { _ in tabs.syncRoots(settings: store.settings) }
            if tabs.showBar {
                HushTabBar(tabs: tabs, settings: store.settings)
            }
        }
        .ignoresSafeArea(.container, edges: tabs.showBar ? [] : .bottom)
            .onAppear {
                #if DEBUG
                // Debug builds only: open these screens directly for screenshots.
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--show-settings") { showSettings = true }
                if args.contains("--show-alerts-prompt") { showAlertsPrompt = true }
                #endif
                RulesStore.shared.refreshIfStale()
            }
            .onReceive(NotificationCenter.default.publisher(for: .hushPageLoaded)) { _ in maybeAskForAlerts() }
            .onChange(of: phase) { p in
                guard p == .active else { return }
                maybeAskForAlerts()
                // Hide rules: checked at most every 12 hours.
                RulesStore.shared.refreshIfStale()
            }
            .sheet(isPresented: $showAlertsPrompt) {
                AlertsPromptView()
                    .environmentObject(store)
                    .tint(Color.hush)
                    .presentationDetents([.large])
            }
            .fullScreenCover(isPresented: $showSettings) {
                SettingsView(onReload: { tabs.reloadSelected() })
                    .environmentObject(store)
                    .tint(Color.hush)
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
