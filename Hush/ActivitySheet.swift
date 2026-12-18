import SwiftUI

/// The heart: Instagram's activity in a native iOS sheet (title, Done, swipe
/// down to close) instead of switching the Home tab to another page. Home
/// keeps its place, and Instagram's own header never flashes under the bar.
/// Tapping something in the list (a post, a profile) closes the sheet and
/// opens it in Home, where back works as usual.
struct ActivitySheet: View {
    static let url = URL(string: "https://www.instagram.com/notifications/")!

    @EnvironmentObject var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = WebController()
    /// Called with a page opened from the list.
    var onOpen: (URL) -> Void

    var body: some View {
        NavigationStack {
            InstagramWebView(controller: controller, settings: store.settings, startURL: Self.url)
                .overlay { MoonLoadingOverlay(controller: controller) }
                .background(Color(uiColor: .systemBackground))
                .ignoresSafeArea(.container, edges: .bottom)
                .navigationTitle("Activity")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .onAppear {
            controller.onRoute = { url in
                guard Self.leavesActivity(url) else { return }
                dismiss()
                onOpen(url)
            }
        }
    }

    /// True for a page the user opened from the list. Activity itself, and
    /// Instagram's login pages, stay in the sheet.
    static func leavesActivity(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), host == "instagram.com" || host.hasSuffix(".instagram.com") else { return false }
        let path = url.path.lowercased()
        if path.hasPrefix("/notifications") || path.hasPrefix("/accounts/") || path.hasPrefix("/challenge") { return false }
        return path != "/" && !path.isEmpty
    }
}
