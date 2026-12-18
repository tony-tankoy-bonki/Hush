import SwiftUI
import UIKit
import WebKit

/// The heart: Instagram's notifications in a native iOS sheet (title, Done,
/// swipe down to close) instead of switching the Home tab to another page.
/// Home keeps its place. The native bar carries the Hush logo and Done;
/// Instagram's own "Notifications" row stays as the page's heading, with its
/// back chevron hidden (hush.js, see window.__instahushSheet).
/// Tapping something in the list (a post, a profile) closes the sheet and
/// opens it in Home, where back works as usual.
///
/// The page is loaded ahead of time (see ActivityPreloader), so the sheet
/// slides up with the list already there.
struct ActivitySheet: View {
    static let url = URL(string: "https://www.instagram.com/notifications/")!
    /// Tells hush.js which sheet its page is in (window.__instahushSheet).
    static let sheetName = "activity"

    @EnvironmentObject var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var preloader: ActivityPreloader
    /// Called with a page opened from the list.
    var onOpen: (URL) -> Void

    var body: some View {
        NavigationStack {
            ActivityWebSlot(preloader: preloader, settings: store.settings)
                // The moon only while nothing has been drawn yet.
                .overlay { MoonLoadingOverlay(controller: preloader.controller) }
                .overlay { OfflineLayer(controller: preloader.controller) }
                .background(Color(uiColor: .systemBackground))
                .ignoresSafeArea(.container, edges: .bottom)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Image("AppIconPreview")
                            .resizable()
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                            .accessibilityElement()
                            .accessibilityLabel("Notifications")
                            .accessibilityAddTraits(.isHeader)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .onAppear {
            preloader.onLeave = { url in
                dismiss()
                onOpen(url)
            }
        }
        // Backup for dismantleUIView: the web view always goes back to its
        // parking spot once the sheet is gone.
        .onDisappear { preloader.hide() }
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

/// Keeps the Notifications page loaded while its sheet is closed, so opening
/// it shows the list at once.
///
/// One WKWebView, owned here (not by a SwiftUI view), that lives in one of
/// two places at a time: the sheet's ActivityWebSlot while the sheet is open,
/// otherwise the see-through ActivityParking behind the tabs in ContentView
/// (in the window, so WebKit keeps drawing it, like the tabs in the
/// background). Moving it is a plain addSubview: a view has one superview, so
/// it is never in two hierarchies at once.
final class ActivityPreloader: ObservableObject {
    /// Older than this, the page is refreshed in place when the sheet opens.
    static let maxAge: TimeInterval = 120

    let controller = WebController()
    /// A page from the list was tapped while the sheet is open (set by the sheet).
    var onLeave: ((URL) -> Void)?
    private(set) var webView: WKWebView?
    private var coordinator: InstagramWebView.Coordinator?
    /// When the page was last (re)loaded.
    private(set) var lastLoad: Date?
    private(set) var isVisible = false
    /// This opening already handed a page to Home: ignore further routes
    /// (e.g. a redirect) until the sheet opens again.
    private var left = false
    private weak var parking: WebViewContainer?
    private weak var slot: WebViewContainer?

    init() {
        controller.rootURL = ActivitySheet.url
        // The sheet never shows half-built: its moon waits for the page, 4s at most.
        controller.holdMax = 4
        controller.onRoute = { [weak self] url in
            guard let self, self.isVisible, !self.left, ActivitySheet.leavesActivity(url) else { return }
            self.left = true
            self.onLeave?(url)
        }
    }

    var isStarted: Bool { webView != nil }

    /// True when the page was loaded long enough ago to fetch it again.
    static func needsRefresh(lastLoad: Date?, now: Date = Date()) -> Bool {
        guard let lastLoad else { return true }
        let age = now.timeIntervalSince(lastLoad)
        return age >= maxAge || age < 0 // the clock went back: don't trust it
    }

    /// Creates the web view and starts loading Notifications, quietly (it sits
    /// in the parking spot, paused). Does nothing if it already exists.
    func start(settings: HushSettings) {
        guard webView == nil else { return }
        let c = InstagramWebView.Coordinator(settings: settings, onState: nil, sheet: ActivitySheet.sheetName)
        let wv = InstagramWebView.makeWebView(controller: controller, settings: settings,
                                              startURL: ActivitySheet.url, coordinator: c)
        coordinator = c
        webView = wv
        lastLoad = Date()
        place()
        setActive(isVisible)
    }

    /// Signed out: drop the page, so the next account starts fresh.
    func stop() {
        webView?.removeFromSuperview()
        webView = nil
        coordinator = nil
        lastLoad = nil
        controller.clearOffline()
        // Nothing on screen any more: a new page shows the moon until drawn.
        controller.contentProcessTerminated()
    }

    func apply(_ settings: HushSettings) {
        guard let wv = webView else { return }
        coordinator?.apply(settings, to: wv)
    }

    /// The app came back: if the sheet is closed and the page is old, fetch it
    /// again now, so the next opening is already fresh.
    func refreshIfStale() {
        guard webView != nil, !isVisible, Self.needsRefresh(lastLoad: lastLoad) else { return }
        refresh()
    }

    // MARK: Where the web view lives

    func park(in container: WebViewContainer) {
        parking = container
        place()
    }

    /// The sheet opened: show the page there, refreshing it in place if old.
    func show(in container: WebViewContainer, settings: HushSettings) {
        slot = container
        isVisible = true
        left = false
        if webView == nil {
            start(settings: settings)
        } else {
            place()
            setActive(true)
            if Self.needsRefresh(lastLoad: lastLoad) { refresh() }
        }
    }

    /// The sheet closed (its view is gone): back to the parking spot, paused,
    /// and back to the list if a page was opened from it.
    func hide(from container: WebViewContainer? = nil) {
        guard let current = slot, container == nil || current === container else { return }
        slot = nil
        isVisible = false
        place()
        setActive(false)
        if let url = webView?.url, ActivitySheet.leavesActivity(url) {
            controller.load(ActivitySheet.url)
            lastLoad = Date()
        }
    }

    private func place() {
        guard let wv = webView, let target = slot ?? parking, wv.superview !== target else { return }
        target.adopt(wv)
    }

    private func refresh() {
        controller.refreshInPlace()
        lastLoad = Date()
    }

    /// Plays nothing while the sheet is closed (same as a tab in the background).
    private func setActive(_ active: Bool) {
        guard let wv = webView else { return }
        coordinator?.wasActive = active
        if active {
            wv.evaluateJavaScript("window.__instahushResume && window.__instahushResume()")
        } else {
            wv.evaluateJavaScript("window.__instahushPause && window.__instahushPause()")
        }
        wv.setAllMediaPlaybackSuspended(!active)
    }
}

/// Holds a web view that moves between places, sized to fill it.
final class WebViewContainer: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        // Never white, even for a moment while the web view moves in.
        backgroundColor = .systemBackground
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func adopt(_ view: UIView) {
        addSubview(view) // takes it out of its old place
        view.frame = bounds
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for v in subviews where v.frame != bounds { v.frame = bounds }
    }
}

/// Where the preloaded web view waits while the sheet is closed: behind the
/// tabs in ContentView, full size (so the page needn't lay out again when it
/// opens) and see-through.
struct ActivityParking: UIViewRepresentable {
    let preloader: ActivityPreloader

    func makeUIView(context: Context) -> WebViewContainer {
        let container = WebViewContainer()
        container.isUserInteractionEnabled = false
        container.accessibilityElementsHidden = true
        preloader.park(in: container)
        return container
    }

    func updateUIView(_ container: WebViewContainer, context: Context) {}
}

/// The web view's place in the sheet.
struct ActivityWebSlot: UIViewRepresentable {
    let preloader: ActivityPreloader
    let settings: HushSettings

    func makeCoordinator() -> Holder { Holder(preloader) }

    func makeUIView(context: Context) -> WebViewContainer {
        let container = WebViewContainer()
        preloader.show(in: container, settings: settings)
        return container
    }

    func updateUIView(_ container: WebViewContainer, context: Context) {
        preloader.apply(settings)
    }

    static func dismantleUIView(_ container: WebViewContainer, coordinator: Holder) {
        coordinator.preloader?.hide(from: container)
    }

    final class Holder {
        weak var preloader: ActivityPreloader?
        init(_ preloader: ActivityPreloader) { self.preloader = preloader }
    }
}
