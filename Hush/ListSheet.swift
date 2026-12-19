import SwiftUI
import WebKit

/// A page that lists accounts: a profile's Followers or Following, or the
/// people who liked a post.
struct ListPage: Identifiable, Equatable {
    enum Kind: String { case followers, following, likes }

    let url: URL
    let kind: Kind
    var id: String { url.absoluteString }

    var title: String {
        switch kind {
        case .followers: return "Followers"
        case .following: return "Following"
        case .likes: return "Likes"
        }
    }

    /// First parts of a path that are Instagram's own pages, never a username.
    private static let reserved: Set<String> = ["p", "reel", "reels", "explore", "direct", "accounts",
                                                "stories", "notifications", "challenge", "tv"]

    /// The list page at `url`, or nil for any other page.
    /// /NAME/followers/, /NAME/following/ (and their mutualOnly views),
    /// /p/CODE/liked_by/ and /NAME/p/CODE/liked_by/.
    static func from(_ url: URL) -> ListPage? {
        guard isInstagram(url) else { return nil }
        let parts = url.path.split(separator: "/").map { $0.lowercased() }
        if parts.count == 2 || parts.count == 3, !reserved.contains(parts[0]),
           parts[1] == "followers" || parts[1] == "following" {
            if parts.count == 3 && parts[2] != "mutualonly" { return nil }
            return ListPage(url: url, kind: parts[1] == "followers" ? .followers : .following)
        }
        var post = parts[...]
        if post.count == 4, !reserved.contains(post[post.startIndex]) { post = post.dropFirst() }
        if post.count == 3, post[post.startIndex] == "p", post[post.startIndex + 2] == "liked_by" {
            return ListPage(url: url, kind: .likes)
        }
        return nil
    }

    /// True for a page the user opened from the list (a profile, a post).
    /// The lists themselves, and Instagram's login pages, stay in the sheet.
    static func leavesList(_ url: URL) -> Bool {
        guard isInstagram(url), from(url) == nil else { return false }
        let path = url.path.lowercased()
        if path.hasPrefix("/accounts/") || path.hasPrefix("/challenge") { return false }
        return path != "/" && !path.isEmpty
    }

    private static func isInstagram(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "instagram.com" || host.hasSuffix(".instagram.com")
    }
}

/// Followers, Following and Likes in a native iOS sheet, the same as the
/// heart's Activity sheet (tony, 19 Dec): the Hush logo, Done, swipe down to
/// close. Instagram's own heading row (and its Followers / Following tabs)
/// stays, with its back chevron hidden (hush.js, window.__instahushSheet).
/// Tapping an account closes the sheet and opens it in the tab you were on.
struct ListSheet: View {
    /// Tells hush.js its page is in a sheet (window.__instahushSheet).
    static let sheetName = "list"

    let page: ListPage
    /// Called with a page opened from the list.
    var onOpen: (URL) -> Void

    @EnvironmentObject var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = ListSheetModel()

    var body: some View {
        NavigationStack {
            InstagramWebView(controller: model.controller, settings: store.settings,
                             startURL: page.url, sheet: Self.sheetName)
                // The moon only while nothing has been drawn yet.
                .overlay { MoonLoadingOverlay(controller: model.controller) }
                .overlay { OfflineLayer(controller: model.controller) }
                .background(Color(uiColor: .systemBackground))
                .ignoresSafeArea(.container, edges: .bottom)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { SheetLogo(label: page.title) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .onAppear {
            model.controller.rootURL = page.url
            model.onLeave = { url in
                dismiss()
                onOpen(url)
            }
        }
    }
}

/// The sheet's web page and what it does when you tap someone in the list.
final class ListSheetModel: ObservableObject {
    let controller = WebController()
    var onLeave: ((URL) -> Void)?
    /// Already handed a page to the tab: ignore further routes (a redirect).
    private var left = false

    init() {
        // The sheet never shows half-built: its moon waits for the page, 4s at most.
        controller.holdMax = 4
        controller.onRoute = { [weak self] url in
            guard let self, !self.left, ListPage.leavesList(url) else { return }
            self.left = true
            self.onLeave?(url)
        }
    }
}

/// The Hush logo in a sheet's native bar (Activity, Followers, Likes).
struct SheetLogo: View {
    let label: String

    var body: some View {
        Image("AppIconPreview")
            .resizable()
            .frame(width: 28, height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isHeader)
    }
}

extension Notification.Name {
    /// A tab's page asked for an account list (object: the tab's WebController;
    /// userInfo "url": the list's URL). ContentView shows it in a ListSheet.
    static let hushOpenList = Notification.Name("hushOpenList")
}
