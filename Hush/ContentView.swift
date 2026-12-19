import SwiftUI
import UIKit
import WebKit

struct ContentView: View {
    @EnvironmentObject var store: SettingsStore
    @State private var showSettings = false
    @State private var showActivity = false
    /// Something new in Activity (Instagram's red pill, hidden): a quiet
    /// indigo dot on the heart until Activity is opened (tony picked A, 19 Dec).
    @State private var activityDot = false
    /// When Activity was last closed: Instagram's own badge can take a moment
    /// to clear, so a report right after doesn't bring the dot straight back.
    @State private var activityClosedAt = Date.distantPast
    /// Followers, Following or a post's Likes, in a sheet like Activity (ListSheet).
    @State private var listPage: ListPage?
    /// Hush's calm people search (AccountSearchView).
    @State private var showSearch = false
    @State private var showAlertsPrompt = false
    @Environment(\.scenePhase) private var phase
    /// Created once per launch: a cold launch may reopen each tab where it was (PlaceMemory).
    @StateObject private var tabs = TabsModel(restorePlace: true)
    /// The heart's Notifications page, loaded ahead of time (see ActivityPreloader).
    @StateObject private var activity = ActivityPreloader()
    /// The keyboard is up (e.g. writing a comment): the tab bar steps aside so
    /// the page's comment box sits right on the keyboard.
    @State private var keyboardUp = false
    /// Signed in, for the tab bar's fade (set a moment after showBar, so the
    /// bar first appears see-through and then fades in; see body).
    @State private var tabBarShown = false
    /// "New in Hush" after an update, once per version.
    @State private var whatsNew: [WhatsNew.Item]?
    /// When Hush last went to the background (see reviveWebViews).
    @State private var leftAt: Date?
    /// The preloaded Notifications page was dropped to free memory: it loads
    /// again only when the heart is tapped.
    @State private var activityDropped = false
    /// "What are you here for?" (HereForSheet), at most once a day.
    @State private var showHereFor = false
    /// Hush was just opened: ask "What are you here for?" once signed in.
    /// Only at an open, never mid-session (e.g. scrolling past midnight).
    @State private var hereForPending = true

    var body: some View {
        VStack(spacing: 0) {
            HushTopBar(showActions: tabs.showBar,
                       activityDot: activityDot,
                       onSearch: { showSearch = true },
                       onCreatePost: { tabs.instagramAction("createPost", settings: store.settings) },
                       onCreateStory: { tabs.instagramAction("createStory", settings: store.settings) },
                       onActivity: {
                           activityDot = false
                           showActivity = true
                       },
                       onSettings: { showSettings = true })
            ZStack {
                // Behind the tabs, see-through: the preloaded Notifications
                // page waits here while its sheet is closed.
                if tabs.showBar {
                    ActivityParking(preloader: activity)
                        .opacity(0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                ForEach(tabs.opened) { tab in
                    InstagramWebView(controller: tabs.controller(tab), settings: store.settings,
                                     startURL: tabs.startURL(tab, settings: store.settings),
                                     isActive: tabs.selected == tab,
                                     onState: tabs.update)
                        // The moon, only while this tab has nothing to show yet.
                        .overlay { MoonLoadingOverlay(controller: tabs.controller(tab)) }
                        // Offline: this tab's web area only (bars stay).
                        .overlay { OfflineLayer(controller: tabs.controller(tab)) }
                        .opacity(tabs.selected == tab ? 1 : 0)
                        .allowsHitTesting(tabs.selected == tab)
                        .accessibilityHidden(tabs.selected != tab)
                }
            }
            // Behind every tab: the app's own background, never white.
            .background(Color(uiColor: .systemBackground))
            // A story or post was shared: the calm "Posted" moment over the
            // web area (the bars stay), then back to the feed.
            .overlay { PostedLayer(flow: tabs.posted) }
            // A calm note (e.g. signed out) over the top of the page only.
            .overlay(alignment: .top) {
                NoticeLayer(notice: tabs.notice) { tabs.dismissNotice() }
            }
            .onAppear { tabs.syncRoots(settings: store.settings) }
            .onChange(of: tabs.opened) { _ in tabs.syncRoots(settings: store.settings) }
            .onChange(of: tabs.state) { _ in
                tabs.syncRoots(settings: store.settings)
                preloadActivity()
            }
            .onChange(of: store.settings) { new in
                tabs.syncRoots(settings: new)
                activity.apply(new)
            }
            if tabs.showBar && !keyboardUp && !tabs.viewingStory {
                // A story is open: its reply row takes the bar's place (no
                // slide or fade, like every tab change).
                HushTabBar(tabs: tabs, settings: store.settings)
                    // Signing in, the bar fades in instead of popping (see
                    // signInFade). Only its opacity eases; the page's height
                    // still changes at once, and coming back after the
                    // keyboard or a story stays instant (tabBarShown is
                    // already true then).
                    .signInFade(tabBarShown)
            }
        }
        .onAppear { tabBarShown = tabs.showBar }
        .onChange(of: tabs.showBar) { shown in tabBarShown = shown }
        .ignoresSafeArea(.container, edges: tabs.showBar ? [] : .bottom)
            .onAppear {
                #if DEBUG
                // Debug builds only: open these screens directly for screenshots.
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--show-settings") { showSettings = true }
                if args.contains("--show-alerts-prompt") { showAlertsPrompt = true }
                if args.contains("--show-search") { showSearch = true }
                #endif
                RulesStore.shared.refreshIfStale()
                LimitsStore.shared.refreshIfStale()
            }
            // Shared from anywhere: the moment shows on Home, so close the
            // Activity sheet and the keyboard (e.g. after a caption).
            .onReceive(NotificationCenter.default.publisher(for: .hushPosted)) { _ in
                showActivity = false
                listPage = nil
                showSearch = false
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                // A calm moment for the rare rating ask: once the "Posted" moment
                // has played and the feed is back (see ReviewPrompt).
                ReviewPrompt.maybeAsk(after: 5)
            }
            .onReceive(NotificationCenter.default.publisher(for: .hushPageLoaded)) { _ in
                maybeAskForAlerts()
                maybeAskHereFor()
                preloadActivity()
            }
            // Will (not Did) show and hide, so the bar goes before the keyboard
            // moves and comes back as it leaves: no gap and no flicker.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                if !keyboardUp { keyboardUp = true }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                if keyboardUp { keyboardUp = false }
            }
            .onChange(of: phase) { p in
                // If iOS closes Hush in the background, each tab can come back here.
                if p == .background {
                    tabs.savePlace(settings: store.settings)
                    leftAt = Date()
                    hereForPending = true
                }
                guard p == .active else { return }
                if let leftAt, Date().timeIntervalSince(leftAt) > 15 * 60 { reviveWebViews() }
                leftAt = nil
                maybeAskForAlerts()
                maybeAskHereFor()
                // Hide rules: checked at most every 12 hours.
                RulesStore.shared.refreshIfStale()
                LimitsStore.shared.refreshIfStale()
                activity.refreshIfStale()
            }
            .sheet(isPresented: $showAlertsPrompt) {
                AlertsPromptView()
                    .environmentObject(store)
                    .tint(Color.hush)
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showHereFor) {
                HereForSheet(onMessages: {
                    showHereFor = false
                    // Same route as a shortcut: no extra haptic, opens the tab.
                    NotificationCenter.default.post(name: .hushOpenTab, object: HushTab.messages.rawValue)
                }, onFeed: { showHereFor = false })
                    .presentationDragIndicator(.visible)
                    .tint(Color.hush)
            }
            .sheet(isPresented: $showActivity) {
                ActivitySheet(preloader: activity, onOpen: { url in tabs.openInHome(url) })
                    .environmentObject(store)
                    .tint(Color.hush)
            }
            .sheet(item: $listPage) { page in
                ListSheet(page: page, onOpen: { url in tabs.openInSelected(url) })
                    .environmentObject(store)
                    .tint(Color.hush)
            }
            // Only from the tab you're looking at, and never over another sheet.
            .onReceive(NotificationCenter.default.publisher(for: .hushOpenList)) { note in
                guard (note.object as AnyObject?) === tabs.controller(tabs.selected),
                      let url = note.userInfo?["url"] as? URL, let page = ListPage.from(url),
                      listPage == nil, !showActivity, !showSearch, !showSettings else { return }
                listPage = page
            }
            .fullScreenCover(isPresented: $showSearch) {
                AccountSearchView(onOpen: { url in
                    showSearch = false
                    tabs.openInHome(url)
                }, onClose: { showSearch = false })
                    .tint(Color.hush)
            }
            .fullScreenCover(isPresented: $showSettings, onDismiss: { ReviewPrompt.maybeAsk() }) {
                SettingsView(username: HushTab.username(profilePath: tabs.state.profilePath) ?? "",
                             onReload: { tabs.reloadSelected() },
                             onSignOut: { tabs.signOutOfInstagram() },
                             onOpenPage: { url in tabs.openInSelected(url) })
                    .environmentObject(store)
                    .tint(Color.hush)
            }
            .hushGoodToKnow()
            .hushSupporterOffer(isClear: !showAlertsPrompt && !showActivity && listPage == nil && !showSearch && !showSettings && whatsNew == nil && !showHereFor)
            .onReceive(NotificationCenter.default.publisher(for: .hushActivityNew)) { _ in
                guard !showActivity, Date().timeIntervalSince(activityClosedAt) > 8 else { return }
                activityDot = true
            }
            .onChange(of: showActivity) { open in
                if open {
                    activityDot = false
                    activityDropped = false
                } else {
                    activityClosedAt = Date()
                }
            }
            // Low on memory: let go of the hidden Notifications page (it loads
            // again when the heart is tapped).
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                guard activity.isStarted, !showActivity else { return }
                activity.stop()
                activityDropped = true
            }
            .onAppear {
                // A fresh install has nothing "new"; the welcome says hello instead.
                if !UserDefaults.standard.bool(forKey: WelcomeView.shownKey) {
                    WhatsNew.markCurrentSeen()
                } else if let items = WhatsNew.itemsToShow() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { whatsNew = items }
                }
            }
            .sheet(isPresented: Binding(get: { whatsNew != nil }, set: { if !$0 { closeWhatsNew() } })) {
                WhatsNewView(items: whatsNew ?? []) { closeWhatsNew() }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .tint(Color.hush)
            }
    }

    private func closeWhatsNew() {
        WhatsNew.markCurrentSeen()
        whatsNew = nil
    }

    /// Signed in, once Home has drawn its first page (so app start isn't
    /// slowed): load the heart's Notifications page quietly in the background.
    /// Signed out: drop it, so another account never sees the old one.
    private func preloadActivity() {
        guard tabs.showBar else {
            if activity.isStarted { activity.stop() }
            return
        }
        guard !activity.isStarted, !activityDropped, tabs.controller(.home).hasContent else { return }
        // A moment later, so Home's own pictures come first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard tabs.showBar, !activityDropped else { return }
            activity.start(settings: store.settings)
        }
    }

    /// Back after a long time away: iOS may have ended a page's web process,
    /// which leaves a white page. A page that no longer answers is reloaded.
    private func reviveWebViews() {
        var controllers = tabs.opened.map { tabs.controller($0) }
        if activity.isStarted { controllers.append(activity.controller) }
        for controller in controllers {
            guard let webView = controller.webView else { continue }
            if webView.url == nil {
                controller.reload()
                continue
            }
            webView.evaluateJavaScript("1") { _, error in
                if error != nil { controller.reload() }
            }
        }
    }

    /// "What are you here for?" on the first ordinary open of the day (HereFor).
    /// A moment after opening, so a message alert or shortcut can switch tab
    /// first (then it isn't asked), and never over another sheet.
    private func maybeAskHereFor() {
        guard hereForPending, tabs.showBar else { return }
        hereForPending = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            guard UIApplication.shared.applicationState == .active,
                  tabs.showBar, tabs.selected == .home,
                  UserDefaults.standard.bool(forKey: WelcomeView.shownKey),
                  !showSettings, !showAlertsPrompt, !showActivity, listPage == nil,
                  !showSearch, whatsNew == nil, !showHereFor,
                  HereFor.shouldShow() else { return }
            HereFor.markShown()
            showHereFor = true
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
