import SwiftUI
import UIKit
import WebKit

/// Hush's own bottom tabs. Each tab keeps its own Instagram page alive, so
/// switching is instant and you keep your place, like a real iPhone app.
enum HushTab: String, CaseIterable, Identifiable {
    case home, messages, profile
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .messages: return "Messages"
        case .profile: return "Profile"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .messages: return "paperplane"
        case .profile: return "person.crop.circle"
        }
    }

    /// The word under the tab's icon. The profile tab shows your Instagram
    /// username, so you can see which account Hush is signed in to (tony,
    /// 19 Dec, Profile v2 option A); "Profile" until it is known.
    func label(profilePath: String) -> String {
        guard self == .profile else { return title }
        return Self.username(profilePath: profilePath) ?? title
    }

    /// "/yourname/" → "yourname"; nil when no profile is known yet.
    static func username(profilePath: String) -> String? {
        guard let first = profilePath.split(separator: "/").first, !first.isEmpty else { return nil }
        return String(first)
    }
}

final class TabsModel: ObservableObject {
    @Published var selected: HushTab = .home
    /// Tabs whose page has been created (created on first visit).
    @Published private(set) var opened: [HushTab] = [.home]
    @Published private(set) var state = PageState()
    /// The calm note shown over the top of the page, if any (see NoticeView).
    @Published private(set) var notice: NoticeKind?
    /// The "Posted" moment over the web area (see PostedFlow, PostedLayer).
    @Published private(set) var posted = PostedFlow()
    var noticeRule = SignOutNoticeRule()
    #if DEBUG
    /// Debug builds: --preview-tabs shows the bar without logging in.
    let forceBar = ProcessInfo.processInfo.arguments.contains("--preview-tabs")
    #else
    let forceBar = false
    #endif
    private var controllers: [HushTab: WebController] = [:]
    private var pendingStart: [HushTab: URL] = [:]

    private static let profileKey = "profilePath"
    static let inbox = URL(string: "https://www.instagram.com/direct/inbox/")!
    /// Instagram's login form, back to the feed after (hush.js sends signed-out
    /// pages here too, see handleSignedOut).
    static let login = URL(string: "https://www.instagram.com/accounts/login/?next=%2F")!
    /// Signed out and reset (see resetForSignOut): once signed in again, Home
    /// goes to its own first page (the Following feed).
    private(set) var awaitingSignIn = false

    /// `restorePlace`: a cold launch of the app (ContentView), so each tab may
    /// come back on the page it was on (see PlaceMemory). Tests leave it off.
    init(restorePlace: Bool = false) {
        let saved = UserDefaults.standard.string(forKey: Self.profileKey) ?? ""
        state.profilePath = Self.validProfile(saved)
        if restorePlace { restoreSavedPlace(settings: HushSettings.load()) }
        // A tapped message alert opens that chat in Messages.
        if let url = MessageAlerts.shared.takePendingURL() { openInMessages(url) }
        MessageAlerts.shared.openURL = { [weak self] url in self?.openInMessages(url) }
        tabObserver = NotificationCenter.default.addObserver(forName: .hushOpenTab, object: nil, queue: .main) { [weak self] note in
            _ = ShortcutRouter.takePending()
            guard let self, let raw = note.object as? String, let tab = HushTab(rawValue: raw), self.isEnabled(tab) else { return }
            if !self.opened.contains(tab) { self.opened.append(tab) }
            self.selected = tab
        }
        // A shortcut that launched Hush before the tabs existed (see ShortcutRouter).
        if let raw = ShortcutRouter.takePending(), let tab = HushTab(rawValue: raw), isEnabled(tab) {
            if !opened.contains(tab) { opened.append(tab) }
            selected = tab
        }
        postedObserver = NotificationCenter.default.addObserver(forName: .hushPosted, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?["kind"] as? String, let kind = PostedKind(rawValue: raw) else { return }
            self?.handlePosted(kind, from: note.object as? WebController)
        }
    }
    private var tabObserver: NSObjectProtocol?
    private var postedObserver: NSObjectProtocol?
    deinit {
        for o in [tabObserver, postedObserver].compactMap({ $0 }) { NotificationCenter.default.removeObserver(o) }
    }

    /// Signed in: the tab bar, and the top bar's +, heart and settings.
    /// Signed out (or not known yet): only the moon and "Hush".
    var showBar: Bool { state.loggedIn || forceBar }

    func controller(_ tab: HushTab) -> WebController {
        if let c = controllers[tab] { return c }
        let c = WebController()
        c.onRoute = { [weak self] url in self?.recordRoute(url, in: tab) }
        if tab == .home { c.onContentReady = { [weak self] in self?.posted.feedReady() } }
        controllers[tab] = c
        return c
    }

    /// Keeps each tab's swipe-back target current (profile path can arrive later).
    func syncRoots(settings: HushSettings) {
        for tab in opened { controller(tab).rootURL = root(tab, settings: settings) }
    }

    func root(_ tab: HushTab, settings: HushSettings) -> URL {
        switch tab {
        case .home: return settings.homeURL
        case .messages: return Self.inbox
        case .profile:
            return URL(string: "https://www.instagram.com" + state.profilePath) ?? settings.homeURL
        }
    }

    func startURL(_ tab: HushTab, settings: HushSettings) -> URL {
        pendingStart.removeValue(forKey: tab) ?? root(tab, settings: settings)
    }

    func isEnabled(_ tab: HushTab) -> Bool { tab != .profile || !state.profilePath.isEmpty }

    func tap(_ tab: HushTab, settings: HushSettings) {
        guard isEnabled(tab) else { return }
        // The bar's button plays the haptic (HushTabBar), so one tap is one tick.
        if tab == selected {
            controller(tab).goToRoot(root(tab, settings: settings))
            return
        }
        if !opened.contains(tab) { opened.append(tab) }
        selected = tab
    }

    // A link can change sections inside one WKWebView. Keep the web view
    // and its back history in place, but reflect the visible section in the bar.
    // Kept in its own small model (TabRoutes) that only the tab bar watches,
    // so moving between pages doesn't redraw the whole screen.
    let routeState = TabRoutes()
    private var routes: [HushTab: HushTab] {
        get { routeState.byTab }
        set { routeState.byTab = newValue }
    }
    var highlighted: HushTab { routeState.highlighted(selected: selected) }

    func recordRoute(_ url: URL, in owner: HushTab) {
        let first = url.path.split(separator: "/").first?.lowercased() ?? ""
        let section: HushTab
        switch first {
        case "", "notifications", "activity": section = .home
        case "direct": section = .messages
        default:
            let profile = state.profilePath.split(separator: "/").first?.lowercased()
            section = first == profile ? .profile : owner
        }
        if routes[owner] != section { routeState.byTab[owner] = section }
        let story = first == "stories"
        if storyTabs.contains(owner) != story {
            if story { storyTabs.insert(owner) } else { storyTabs.remove(owner) }
        }
    }

    // A story is open in these tabs. While the visible tab shows one, the tab
    // bar steps aside and Instagram's reply row (styled by hush.js) takes its
    // place: one bottom bar, not two (tony, 19 Dec, mockup A).
    @Published private var storyTabs: Set<HushTab> = []
    var viewingStory: Bool { storyTabs.contains(selected) }

    private static func validProfile(_ path: String) -> String {
        path.range(of: #"^/[a-zA-Z0-9._]{1,30}/?$"#, options: .regularExpression) != nil ? path : ""
    }

    func update(_ new: PageState) {
        DispatchQueue.main.async {
            if new.loggedOut {
                // Logged out: drop the old account's alert history, badge and alerts.
                if !self.state.loggedOut { MessageAlerts.shared.resetAfterLogout() }
                // No "You're signed out" card (tony, 18 Dec): Instagram's own
                // sign-in screen says it, and the card covered its logo.
                // Signing out (or the first report says signed out): start over
                // on Home's login form, never stuck on a signed-out page.
                if !self.state.loggedOut { self.resetForSignOut() }
                self.state = PageState(loggedOut: true)
                if !self.routes.isEmpty { self.routes = [:] }
                UserDefaults.standard.removeObject(forKey: Self.profileKey)
                return
            }
            var merged = new
            merged.profilePath = Self.validProfile(new.profilePath)
            // Keep the last known profile if this page didn't show it.
            if merged.profilePath.isEmpty { merged.profilePath = self.state.profilePath }
            if merged.background.isEmpty { merged.background = self.state.background }
            // Some pages (a chat) have no Instagram tab bar, so stay signed in
            // until a page reports signed out (handled above, at once).
            merged.loggedIn = new.loggedIn || self.state.loggedIn
            _ = self.noticeRule.shouldShow(after: merged)
            if merged.loggedIn, self.notice == .signedOut { self.notice = nil }
            if merged.loggedIn, self.awaitingSignIn {
                self.awaitingSignIn = false
                self.goHomeAfterSignIn()
            }
            if merged.profilePath != self.state.profilePath {
                UserDefaults.standard.set(merged.profilePath, forKey: Self.profileKey)
            }
            if merged != self.state { self.state = merged }
        }
    }

    /// Pages where you sign in (or prove it's you): Home stays there.
    static func isSignInPage(_ url: URL?) -> Bool {
        guard let path = url?.path.lowercased() else { return false }
        return path.hasPrefix("/accounts/") || path == "/accounts" || path.hasPrefix("/challenge")
    }

    /// Signed out: Home only, on Instagram's login form. Messages and Profile
    /// are dropped (their pages belong to the old session) and open fresh
    /// after signing in. The Activity preloader stops on its own once the bar
    /// goes (ContentView.preloadActivity).
    func resetForSignOut() {
        awaitingSignIn = true
        selected = .home
        if !routes.isEmpty { routes = [:] }
        for tab in opened where tab != .home {
            controllers[tab]?.clearOffline()
            controllers.removeValue(forKey: tab)
            pendingStart.removeValue(forKey: tab)
        }
        if opened != [.home] { opened = [.home] }
        let home = controller(.home)
        if let wv = home.webView {
            // Already on a way in (login form, Instagram's "Continue" chooser
            // or Meta's password page): never reload over it while you type.
            if !Self.isSignInPage(wv.url) && !home.showsSignIn { home.load(Self.login) }
        } else if !Self.isSignInPage(pendingStart[.home]) {
            pendingStart[.home] = Self.login
        }
    }

    /// Hush Settings' "Sign out of Instagram" (tony, 19 Dec, Profile v2
    /// option A): removes Instagram's cookies and site data from the store
    /// every Hush web view uses (WKWebsiteDataStore.default(), see
    /// InstagramWebView.makeWebView), then runs the usual signed-out path
    /// (update with loggedOut: alert history and badge cleared, Home back on
    /// Instagram's login form, Messages and Profile dropped).
    @MainActor func signOutOfInstagram() {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { [weak self] records in
            let instagram = records.filter { TabsModel.isInstagramRecord($0.displayName) }
            store.removeData(ofTypes: types, for: instagram) {
                DispatchQueue.main.async { self?.update(PageState(loggedOut: true)) }
            }
        }
    }

    /// A website data record that belongs to Instagram (instagram.com,
    /// cdninstagram.com...). Other sites' data is left alone.
    static func isInstagramRecord(_ displayName: String) -> Bool {
        displayName.lowercased().contains("instagram")
    }

    /// Signed in again after a reset: Home's feed, unless it is already there.
    private func goHomeAfterSignIn() {
        let home = controller(.home)
        pendingStart.removeValue(forKey: .home)
        guard let root = home.rootURL, let wv = home.webView else { return }
        if wv.url?.path != root.path || wv.url?.query != root.query { home.load(root) }
    }

    func reloadSelected() { controller(selected).reload() }

    // MARK: Remember your place (see PlaceMemory)

    /// The tabs' first pages, for PlaceMemory. Profile only once its path is known.
    private func placeRoots(settings: HushSettings) -> [HushTab: URL] {
        var roots: [HushTab: URL] = [:]
        for tab in HushTab.allCases where isEnabled(tab) { roots[tab] = root(tab, settings: settings) }
        return roots
    }

    /// Going to the background: remember each open tab's page. Signed out,
    /// nothing is remembered (and an older place is dropped).
    func savePlace(settings: HushSettings, now: Date = Date(), defaults: UserDefaults = .standard) {
        guard state.loggedIn, !awaitingSignIn else { PlaceMemory.clear(defaults: defaults); return }
        var urls: [HushTab: URL] = [:]
        for tab in opened {
            if let url = controllers[tab]?.webView?.url { urls[tab] = url }
        }
        PlaceMemory.save(urls, selected: selected, now: now, settings: settings,
                         roots: placeRoots(settings: settings), defaults: defaults)
    }

    /// Cold launch: each remembered tab starts on its saved page (once).
    func restoreSavedPlace(settings: HushSettings, now: Date = Date(), defaults: UserDefaults = .standard) {
        let restore = PlaceMemory.takeRestore(now: now, settings: settings,
                                              roots: placeRoots(settings: settings), defaults: defaults)
        for tab in HushTab.allCases {
            guard let url = restore.urls[tab] else { continue }
            pendingStart[tab] = url
            if !opened.contains(tab) { opened.append(tab) }
        }
        if let tab = restore.selected { selected = tab }
    }

    func show(_ kind: NoticeKind) { notice = kind }
    func dismissNotice() { notice = nil }

    /// The Hush bar's + (new post) and heart (activity) run Instagram's own
    /// controls in the Home tab, so they behave exactly like Instagram's.
    func instagramAction(_ kind: String, settings: HushSettings) {
        if selected != .home { selected = .home }
        controller(.home).runAction(kind)
    }

    /// A story or post was shared (hush.js's `posted`, from any tab): the
    /// "Posted" moment over the web area with a success tap, on the Home tab.
    /// After `PostedFlow.hold` Home loads its feed (and the tab it came from,
    /// if another, leaves Instagram's editor); the moment fades once the feed
    /// is ready, or after `PostedFlow.maxWait`.
    func handlePosted(_ kind: PostedKind, from source: WebController?) {
        guard posted.show(kind) else { return }
        Haptics.success()
        if !opened.contains(.home) { opened.insert(.home, at: 0) }
        if selected != .home { selected = .home }
        let gen = posted.generation
        DispatchQueue.main.asyncAfter(deadline: .now() + PostedFlow.hold) { [weak self] in
            guard let self, self.posted.holdElapsed(generation: gen) else { return }
            let home = self.controller(.home)
            if let source, source !== home, let root = source.rootURL { source.load(root) }
            home.load(home.rootURL ?? HushSettings().homeURL)
            DispatchQueue.main.asyncAfter(deadline: .now() + PostedFlow.maxWait) { [weak self] in
                self?.posted.timedOut(generation: gen)
            }
        }
    }

    /// A page opened from the Activity sheet: show it in Home, keeping Home's
    /// back history so back returns to the feed.
    func openInHome(_ url: URL) {
        DispatchQueue.main.async {
            self.selected = .home
            if self.controllers[.home]?.webView != nil {
                self.controller(.home).open(url)
            } else {
                self.pendingStart[.home] = url
            }
        }
    }

    /// A page opened from a Followers / Following / Likes sheet: show it in
    /// the tab you were on, keeping its back history.
    func openInSelected(_ url: URL) {
        DispatchQueue.main.async {
            if self.controllers[self.selected]?.webView != nil {
                self.controller(self.selected).open(url)
            } else {
                self.openInHome(url)
            }
        }
    }

    private func openInMessages(_ url: URL) {
        DispatchQueue.main.async {
            if self.opened.contains(.messages) {
                self.controller(.messages).open(url)
            } else {
                self.pendingStart[.messages] = url
                self.opened.append(.messages)
            }
            self.selected = .messages
        }
    }
}

/// Which section each tab's page is showing (see TabsModel.recordRoute).
/// Only the tab bar observes this, so in-page navigation redraws just the bar.
final class TabRoutes: ObservableObject {
    @Published var byTab: [HushTab: HushTab] = [:]

    func highlighted(selected: HushTab) -> HushTab { byTab[selected] ?? selected }
}

struct HushTabBar: View {
    @ObservedObject var tabs: TabsModel
    let settings: HushSettings

    var body: some View {
        HushTabBarButtons(tabs: tabs, routes: tabs.routeState, settings: settings)
    }
}

/// The bar itself, also watching TabRoutes for the highlighted tab.
/// Every tab has its icon above a small label, the profile tab your username
/// (tony, 19 Dec, Profile v2 option A). Same 49pt height as before: a
/// slightly smaller icon makes room for the label.
private struct HushTabBarButtons: View {
    @ObservedObject var tabs: TabsModel
    @ObservedObject var routes: TabRoutes
    let settings: HushSettings

    /// One box for every icon, so the three symbols sit on one line and the
    /// labels on one baseline, whatever each symbol's own height.
    private static let iconBox: CGFloat = 26
    private static let labelHeight: CGFloat = 13

    var body: some View {
        GeometryReader { geo in
            // Equal slots: a long username truncates, it never widens its tab.
            let slot = geo.size.width / CGFloat(HushTab.allCases.count)
            HStack(spacing: 0) {
                ForEach(HushTab.allCases) { tab in
                    button(tab, width: slot, height: geo.size.height)
                }
            }
        }
        .frame(height: 49)
        .background(Color(.systemBackground).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
        }
    }

    private func button(_ tab: HushTab, width: CGFloat, height: CGFloat) -> some View {
        let on = routes.highlighted(selected: tabs.selected) == tab
        let label = tab.label(profilePath: tabs.state.profilePath)
        let symbol = on ? tab.icon + ".fill" : tab.icon
        return Button {
            if tabs.selected != tab { Haptics.select() } else { Haptics.tap() }
            tabs.tap(tab, settings: settings)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .regular))
                    .frame(height: Self.iconBox)
                Text(label)
                    .font(.system(size: 10.5, weight: on ? .semibold : .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: max(width - 12, 0), minHeight: Self.labelHeight, maxHeight: Self.labelHeight)
            }
            .foregroundStyle(on ? Color.hush : Color.primary)
            .frame(width: width, height: height) // whole slot is the tap target
            .contentShape(Rectangle())
            // No colour fade (tony, 19 Dec): flicking between tabs,
            // the old tab stayed indigo for a moment.
        }
        .buttonStyle(.plain)
        .disabled(!tabs.isEnabled(tab))
        .opacity(tabs.isEnabled(tab) ? 1 : 0.35)
        .accessibilityLabel(tab.title)
        .accessibilityValue(tab == .profile ? (HushTab.username(profilePath: tabs.state.profilePath) ?? "") : "")
        .accessibilityAddTraits(on ? .isSelected : [])
        // Like iOS's tab bar: touch and hold shows the tab enlarged at large text sizes.
        .accessibilityShowsLargeContentViewer {
            Image(systemName: symbol)
            Text(label)
        }
    }
}
