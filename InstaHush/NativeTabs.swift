import SwiftUI
import UIKit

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
}

final class TabsModel: ObservableObject {
    @Published var selected: HushTab = .home
    /// Tabs whose page has been created (created on first visit).
    @Published private(set) var opened: [HushTab] = [.home]
    @Published private(set) var state = PageState()
    /// CI screenshots show the bar without logging in.
    let forceBar = ProcessInfo.processInfo.arguments.contains("--preview-tabs")
    private var controllers: [HushTab: WebController] = [:]
    private var pendingStart: [HushTab: URL] = [:]

    private static let profileKey = "profilePath"
    static let inbox = URL(string: "https://www.instagram.com/direct/inbox/")!

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.profileKey) ?? ""
        state.profilePath = saved
        // A tapped message alert opens that chat in Messages.
        if let url = MessageAlerts.shared.takePendingURL() { openInMessages(url) }
        MessageAlerts.shared.openURL = { [weak self] url in self?.openInMessages(url) }
        tabObserver = NotificationCenter.default.addObserver(forName: .hushOpenTab, object: nil, queue: .main) { [weak self] note in
            guard let self, let raw = note.object as? String, let tab = HushTab(rawValue: raw), self.isEnabled(tab) else { return }
            if !self.opened.contains(tab) { self.opened.append(tab) }
            self.selected = tab
        }
    }
    private var tabObserver: NSObjectProtocol?
    deinit { if let o = tabObserver { NotificationCenter.default.removeObserver(o) } }

    var showBar: Bool { state.loggedIn || forceBar }

    func controller(_ tab: HushTab) -> WebController {
        if let c = controllers[tab] { return c }
        let c = WebController()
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
        UISelectionFeedbackGenerator().selectionChanged()
        if tab == selected {
            controller(tab).goToRoot(root(tab, settings: settings))
            return
        }
        if !opened.contains(tab) { opened.append(tab) }
        selected = tab
    }

    func update(_ new: PageState) {
        DispatchQueue.main.async {
            var merged = new
            // Keep the last known profile if this page didn't show it.
            if merged.profilePath.isEmpty { merged.profilePath = self.state.profilePath }
            if merged.background.isEmpty { merged.background = self.state.background }
            // Some pages (a chat) have no Instagram tab bar; only a login form
            // means you're logged out.
            merged.loggedIn = new.loggedIn || (self.state.loggedIn && !new.loggedOut)
            if merged != self.state { self.state = merged }
            if !new.profilePath.isEmpty {
                UserDefaults.standard.set(new.profilePath, forKey: Self.profileKey)
            }
        }
    }

    func reloadSelected() { controller(selected).reload() }

    /// The Hush bar's + (new post) and heart (activity) run Instagram's own
    /// controls in the Home tab, so they behave exactly like Instagram's.
    func instagramAction(_ kind: String, settings: HushSettings) {
        UISelectionFeedbackGenerator().selectionChanged()
        if selected != .home { selected = .home }
        controller(.home).runAction(kind)
    }

    private func openInMessages(_ url: URL) {
        DispatchQueue.main.async {
            if self.opened.contains(.messages) {
                self.controller(.messages).load(url)
            } else {
                self.pendingStart[.messages] = url
                self.opened.append(.messages)
            }
            self.selected = .messages
        }
    }
}

struct HushTabBar: View {
    @ObservedObject var tabs: TabsModel
    let settings: HushSettings

    var body: some View {
        HStack(spacing: 0) {
            ForEach(HushTab.allCases) { tab in
                let on = tabs.selected == tab
                Button { tabs.tap(tab, settings: settings) } label: {
                    Image(systemName: on ? tab.icon + ".fill" : tab.icon)
                        .font(.system(size: 23, weight: .regular))
                        .foregroundStyle(on ? Color.hush : Color.primary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity) // whole slot is the tap target
                        .contentShape(Rectangle())
                        .animation(.easeOut(duration: 0.2), value: on)
                }
                .buttonStyle(.plain)
                .disabled(!tabs.isEnabled(tab))
                .opacity(tabs.isEnabled(tab) ? 1 : 0.35)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(height: 49)
        .background(Color(.systemBackground).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
        }
    }
}
