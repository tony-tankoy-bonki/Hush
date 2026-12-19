import SwiftUI

/// Hush Settings' "Instagram settings" row (tony, 19 Dec, Profile v2 option
/// A): Instagram's own account page (edit profile, privacy, password) in a
/// native iOS sheet, built like the Followers / Likes sheet (ListSheet): the
/// Hush logo, Done, swipe down to close, and the moon until the page has
/// drawn, then the same soft fade.
///
/// Instagram's settings pages stay in the sheet. Tapping through to the feed,
/// a profile or a post closes the sheet (and Settings) and opens it in the
/// tab you were on, like the list sheets.
struct InstagramSettingsSheet: View {
    static let url = URL(string: "https://www.instagram.com/accounts/edit/")!
    /// Tells hush.js its page is in a sheet (window.__instahushSheet): it then
    /// treats it like the other sheets (never a feed, header back hidden).
    /// No hush.js change is needed for a new name: it only checks for
    /// "activity" and "list" by name.
    static let sheetName = "settings"

    /// Called with a page opened from Instagram's settings (see leavesSettings).
    var onOpen: (URL) -> Void

    @EnvironmentObject var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = InstagramSettingsModel()

    var body: some View {
        NavigationStack {
            InstagramWebView(controller: model.controller, settings: store.settings,
                             startURL: Self.url, sheet: Self.sheetName)
                // The moon only while nothing has been drawn yet.
                .overlay { MoonLoadingOverlay(controller: model.controller) }
                .overlay { OfflineLayer(controller: model.controller) }
                .background(Color(uiColor: .systemBackground))
                .ignoresSafeArea(.container, edges: .bottom)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    // In a sheet hush.js hides Instagram's own back arrow, so a
                    // page deeper in (e.g. Password) gets a native one.
                    ToolbarItem(placement: .cancellationAction) {
                        if model.canGoBack {
                            Button {
                                model.controller.webView?.goBack()
                            } label: {
                                Image(systemName: "chevron.backward")
                                    .font(.body.weight(.semibold))
                            }
                            .accessibilityLabel("Back")
                        }
                    }
                    ToolbarItem(placement: .principal) { SheetLogo(label: "Instagram settings") }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .onAppear {
            model.controller.rootURL = Self.url
            model.onLeave = { url in onOpen(url) }
        }
    }

    /// Instagram's own pages that are never a username (first part of a path).
    private static let ownPages: Set<String> = ["accounts", "challenge", "emails", "session", "download",
                                                "your_activity", "privacy", "legal", "about", "help"]

    /// True for a page that isn't part of Instagram's settings: the feed, a
    /// profile, a post, a story, a chat. Everything under /accounts/ (and any
    /// other host, such as Accounts Center) stays in the sheet.
    static func leavesSettings(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), host == "instagram.com" || host == "www.instagram.com" else { return false }
        let parts = url.path.lowercased().split(separator: "/").map(String.init)
        guard let first = parts.first else { return true } // the feed
        if ["p", "reel", "reels", "stories", "direct", "explore"].contains(first) { return true }
        return parts.count == 1 && !ownPages.contains(first)
    }
}

/// The sheet's web page, whether it can go back, and what it does when a page
/// outside Instagram's settings opens.
final class InstagramSettingsModel: ObservableObject {
    let controller = WebController()
    @Published private(set) var canGoBack = false
    var onLeave: ((URL) -> Void)?
    /// Already handed a page to the tab: ignore further routes (a redirect).
    private var left = false

    init() {
        // The sheet never shows half-built: its moon waits for the page, 4s at most.
        controller.holdMax = 4
        controller.onRoute = { [weak self] url in
            guard let self else { return }
            let back = self.controller.webView?.canGoBack ?? false
            if back != self.canGoBack { self.canGoBack = back }
            guard !self.left, InstagramSettingsSheet.leavesSettings(url) else { return }
            self.left = true
            self.onLeave?(url)
        }
    }
}
