import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject var store: SettingsStore
    @State private var showSettings = false
    @State private var showActivity = false
    @State private var showAlertsPrompt = false
    @Environment(\.scenePhase) private var phase
    @StateObject private var tabs = TabsModel()
    /// The keyboard is up (e.g. writing a comment): the tab bar steps aside so
    /// the page's comment box sits right on the keyboard.
    @State private var keyboardUp = false

    var body: some View {
        VStack(spacing: 0) {
            HushTopBar(showActions: tabs.showBar,
                       onCreate: { kind in tabs.instagramAction(kind, settings: store.settings) },
                       onActivity: { showActivity = true },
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
                NoticeLayer(notice: tabs.notice) { tabs.dismissNotice() }
            }
            .onAppear { tabs.syncRoots(settings: store.settings) }
            .onChange(of: tabs.opened) { _ in tabs.syncRoots(settings: store.settings) }
            .onChange(of: tabs.state) { _ in tabs.syncRoots(settings: store.settings) }
            .onChange(of: store.settings) { _ in tabs.syncRoots(settings: store.settings) }
            if tabs.showBar && !keyboardUp {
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
            // Will (not Did) show and hide, so the bar goes before the keyboard
            // moves and comes back as it leaves: no gap and no flicker.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                if !keyboardUp { keyboardUp = true }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                if keyboardUp { keyboardUp = false }
            }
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
            .sheet(isPresented: $showActivity) {
                ActivitySheet(onOpen: { url in tabs.openInHome(url) })
                    .environmentObject(store)
                    .tint(Color.hush)
            }
            .fullScreenCover(isPresented: $showSettings) {
                SettingsView(onReload: { tabs.reloadSelected() })
                    .environmentObject(store)
                    .tint(Color.hush)
            }
    }

    /// Ask once, after login, with our own screen first (see AlertsPromptView).
    private func maybeAskForAlerts() {
        guard UserDefaults.standard.bool(forKey: WelcomeView.shownKey), // never over the welcome
              store.settings.messageAlerts, !showSettings, !showAlertsPrompt,
              !UserDefaults.standard.bool(forKey: AlertsPromptView.shownKey) else { return }
        Task {
            guard await MessageAlerts.shared.permissionStatus() == .notDetermined,
                  await MessageAlerts.shared.isLoggedIn() else { return }
            await MainActor.run { showAlertsPrompt = true }
        }
    }
}
