import SwiftUI
import WebKit

/// When a tab shows the loading moon. Pure state, driven by WebController
/// from WKNavigationDelegate callbacks, hush.js's page reports and timers.
///
/// Two behaviours:
/// - The first load of a tab after the app starts is HELD: the moon shows at
///   once and stays until hush.js says the page has real content (`ready`:
///   not Instagram's own splash or grey skeleton), but at least
///   `minimumShow` from when it first showed and at most `holdMax`. Neither
///   didFinish nor the early state reports end it.
/// - Any later full page load is quick: the moon shows only if it takes longer
///   than `delay` (a quick one never flashes it) and ends at didFinish, a
///   state report or `ready`, whichever comes first. A reload after a crash,
///   or a pull to refresh, shows it at once the same way.
/// In-page navigation never starts a load here, so it never shows the moon.
struct LoadTracker: Equatable {
    static let delay: TimeInterval = 0.35
    /// After a quick load's new page is committed it draws within moments; if
    /// neither didFinish nor hush.js has said so by then, stop covering it anyway.
    static let committedGrace: TimeInterval = 2.5
    /// A held (cold launch) load shows the moon at least this long...
    static let minimumShow: TimeInterval = 1.1
    /// ...and gives up waiting for hush.js's `ready` after this long.
    static let holdMax: TimeInterval = 6
    /// The moon fades out over this long.
    static let fade: TimeInterval = 0.25

    /// The tab has a page on screen (false before the first load, after a
    /// crash, and on an explicit reload).
    private(set) var hasContent = false
    private(set) var showing = false
    /// A full page load is under way.
    private(set) var inFlight = false
    /// The current load has replaced the old page.
    private(set) var committed = false
    private(set) var waitingForDelay = false
    /// No page of this tab has been shown since the app started.
    private(set) var cold = true
    /// The current load is a held one (see above).
    private(set) var held = false
    private var readyIn = false
    private var minimumElapsed = false

    /// didStartProvisionalNavigation. Returns true when the caller should
    /// call `delayElapsed()` after `delay`. When `held` turns true the caller
    /// runs the hold timers (`minimumShowElapsed()`, `holdExpired()`).
    mutating func start() -> Bool {
        inFlight = true
        committed = false
        if !hasContent {
            showing = true
            waitingForDelay = false
            beginHold()
            return false
        }
        waitingForDelay = true
        return true
    }

    /// A refresh in place (e.g. the preloaded Notifications sheet getting
    /// newer content): the old page stays on screen and the moon never shows,
    /// unless there is nothing on screen yet.
    mutating func startQuietly() {
        inFlight = true
        committed = false
        waitingForDelay = false
        if !hasContent {
            showing = true
            beginHold()
        }
    }

    private mutating func beginHold() {
        guard cold else { return }
        // A redirect during the same cold load keeps the clock running, but
        // a `ready` from the page before it no longer counts.
        if !held { minimumElapsed = false }
        held = true
        readyIn = false
    }

    mutating func delayElapsed() {
        guard waitingForDelay else { return }
        waitingForDelay = false
        // Once the new page is committed it is already drawing: no moon.
        if inFlight && !committed { showing = true }
    }

    /// didCommit. Returns true when the caller should call `graceElapsed()`
    /// after `committedGrace` (never for a held load: it waits for `ready`).
    mutating func commit() -> Bool {
        guard inFlight else { return false }
        committed = true
        return showing && !held
    }

    mutating func graceElapsed() {
        if inFlight && committed && !held { done() }
    }

    /// hush.js reported the page's state (logged in, profile...). On a quick
    /// load the page is there. A held load waits for `ready` instead: the
    /// state is reported while Instagram still shows its splash. A report
    /// from the old page while the new one is still on its way doesn't count.
    mutating func pageReady() {
        if held || (inFlight && !committed) { return }
        done()
    }

    /// hush.js reported `ready`: the page has real content.
    mutating func contentReady() {
        if inFlight && !committed { return }
        if held {
            readyIn = true
            releaseIfReady()
        } else {
            done()
        }
    }

    /// `minimumShow` after a held load first showed.
    mutating func minimumShowElapsed() {
        guard held else { return }
        minimumElapsed = true
        releaseIfReady()
    }

    /// `holdMax` after a held load first showed: stop waiting.
    mutating func holdExpired() {
        if held { done() }
    }

    private mutating func releaseIfReady() {
        if held && readyIn && minimumElapsed { done() }
    }

    /// didFinish. A held load goes on waiting for `ready`.
    mutating func finish() {
        if held { inFlight = false; return }
        done()
    }

    /// didFail / didFailProvisionalNavigation: stop covering whatever is there.
    mutating func fail() {
        inFlight = false
        committed = false
        waitingForDelay = false
        showing = false
        held = false
        readyIn = false
    }

    /// The page is gone (web content process crashed) or is being reloaded
    /// on purpose: the next load shows the moon at once.
    mutating func contentLost() { hasContent = false }

    /// A refresh you asked for (pull to refresh, Refresh, the tab bar): held
    /// like a cold launch, so the moon covers Instagram's splash, its grey
    /// boxes and an empty feed until real posts are there (tony's phone, 18
    /// Dec: a pull to refresh flashed the splash and "You're all caught up").
    mutating func refreshing() {
        hasContent = false
        cold = true
    }

    private mutating func done() {
        hasContent = true
        cold = false
        held = false
        readyIn = false
        inFlight = false
        committed = false
        waitingForDelay = false
        showing = false
    }
}

final class WebController: ObservableObject {
    weak var webView: WKWebView?
    var onRoute: ((URL) -> Void)?
    /// hush.js said the page on screen has real content (`ready`), e.g. the
    /// feed the "Posted" moment waits for. Not for the old page while a new
    /// one is still on its way.
    var onContentReady: (() -> Void)?
    /// The tab's first page. A swipe from the left edge with no history left
    /// (e.g. a chat opened from an alert) goes back here.
    var rootURL: URL?
    /// The page on screen is one of Instagram's sign-in screens (login form,
    /// saved-profile chooser, Meta password page), as hush.js last said.
    var showsSignIn = false
    /// The loading moon covers this tab (see LoadTracker).
    @Published private(set) var isLoading = false
    /// The offline screen or capsule over this tab (see OfflinePolicy); nil when online.
    @Published private(set) var offline: OfflineStyle? = nil {
        didSet {
            if oldValue == nil && offline != nil {
                ConnectivityMonitor.shared.begin()
            } else if oldValue != nil && offline == nil {
                ConnectivityMonitor.shared.end()
            }
        }
    }
    /// The URL whose load failed for lack of a connection (what Try again loads).
    private var failedURL: URL?
    private var restoredObserver: NSObjectProtocol?

    init() {
        // The network came back: try the failed load once more.
        restoredObserver = NotificationCenter.default.addObserver(forName: .hushNetworkRestored, object: nil,
                                                                  queue: .main) { [weak self] _ in
            guard let self, self.offline != nil else { return }
            self.retry()
        }
    }

    deinit {
        if let o = restoredObserver { NotificationCenter.default.removeObserver(o) }
        // Balance the monitor count (didSet does not run in deinit).
        if offline != nil { ConnectivityMonitor.shared.end() }
    }
    private var tracker = LoadTracker() {
        didSet {
            if isLoading != tracker.showing { isLoading = tracker.showing }
            if tracker.held && !oldValue.held { startHoldTimers() }
            else if !tracker.held && oldValue.held { holdGen += 1 }
        }
    }
    /// How long a held (cold launch) load waits for the page's `ready`.
    var holdMax: TimeInterval = LoadTracker.holdMax
    /// Invalidates the hold timers once the hold is over.
    private var holdGen = 0
    /// The navigation the tracker follows; callbacks for older ones are ignored.
    private var currentNavigation: WKNavigation?
    private var timerGen = 0
    /// The next navigation is a refresh in place (see refreshInPlace).
    private var quietNext = false

    /// Something of the page has been drawn (see LoadTracker.hasContent).
    var hasContent: Bool { tracker.hasContent }

    func reload() {
        tracker.refreshing()
        // After a failed first load WebKit has no URL, and reload() does nothing.
        if let wv = webView, wv.url == nil, let url = failedURL ?? rootURL {
            wv.load(URLRequest(url: url))
        } else {
            webView?.reload()
        }
    }

    /// Try again (the button, the capsule, or the network coming back): loads
    /// the URL that failed, or reloads the page. The offline note stays until
    /// a load commits (see navigationCommitted).
    func retry() {
        guard let wv = webView else { return }
        if let url = failedURL {
            wv.load(URLRequest(url: url))
        } else if wv.url != nil {
            wv.reload()
        } else if let root = rootURL {
            wv.load(URLRequest(url: root))
        }
    }

    /// Drops the offline note (e.g. the Notifications page is thrown away).
    func clearOffline() {
        offline = nil
        failedURL = nil
    }

    /// Reloads while the old page stays on screen: no moon, unless nothing
    /// has been drawn yet.
    func refreshInPlace() {
        guard let wv = webView else { return }
        quietNext = true
        wv.reload()
    }

    // MARK: Loading state (called on the main thread by the coordinator)

    func navigationStarted(_ navigation: WKNavigation?) {
        currentNavigation = navigation
        timerGen += 1
        if quietNext {
            quietNext = false
            tracker.startQuietly()
            return
        }
        if tracker.start() { after(LoadTracker.delay) { $0.tracker.delayElapsed() } }
    }

    func navigationCommitted(_ navigation: WKNavigation?) {
        guard isCurrent(navigation) else { return }
        // A page is arriving: the connection works.
        if offline != nil { offline = nil }
        failedURL = nil
        if tracker.commit() { after(LoadTracker.committedGrace) { $0.tracker.graceElapsed() } }
    }

    func navigationFinished(_ navigation: WKNavigation?) {
        guard isCurrent(navigation) else { return }
        tracker.finish()
    }

    func navigationFailed(_ navigation: WKNavigation?, error: Error? = nil) {
        guard isCurrent(navigation) else { return }
        // Decide before tracker.fail() resets what it knows of this load.
        if let error, !OfflinePolicy.isCancellation(error),
           let style = OfflinePolicy.style(for: error, hasContent: tracker.hasContent, committed: tracker.committed) {
            let url = (error as NSError).userInfo[NSURLErrorFailingURLErrorKey] as? URL
            if let url, url.scheme == "http" || url.scheme == "https" { failedURL = url }
            // Never downgrade a full screen to the capsule (nothing is on screen).
            if offline != .full { offline = style }
        }
        tracker.fail()
    }

    func pageReported() { tracker.pageReady() }

    /// hush.js says the page has real content (message key `ready`).
    func pageIsReady() {
        let stale = tracker.inFlight && !tracker.committed
        tracker.contentReady()
        if !stale { onContentReady?() }
    }

    private func startHoldTimers() {
        let gen = holdGen
        let hold = holdMax
        DispatchQueue.main.asyncAfter(deadline: .now() + LoadTracker.minimumShow) { [weak self] in
            guard let self, gen == self.holdGen else { return }
            self.tracker.minimumShowElapsed()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) { [weak self] in
            guard let self, gen == self.holdGen else { return }
            self.tracker.holdExpired()
        }
    }

    func contentProcessTerminated() { tracker.contentLost() }

    private func isCurrent(_ navigation: WKNavigation?) -> Bool {
        // WebKit can pass nil (e.g. some back/forward loads); treat it as current.
        guard let navigation, let current = currentNavigation else { return true }
        return navigation === current
    }

    /// Runs `body` later unless another navigation has started meanwhile.
    private func after(_ seconds: TimeInterval, _ body: @escaping (WebController) -> Void) {
        let gen = timerGen
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, gen == self.timerGen else { return }
            body(self)
        }
    }

    func load(_ url: URL) { webView?.load(URLRequest(url: url)) }

    /// Opens an Instagram page in this tab the way Instagram's own links do,
    /// without reloading the site (no Instagram logo screen, and Back is
    /// instant). Falls back to a full load when the page can't (see softGo in
    /// hush.js). Used for search results, Activity, lists and the Home tab.
    private var openGen = 0
    func open(_ url: URL) {
        openGen += 1
        let gen = openGen
        guard let wv = webView, let path = Self.softPath(url, from: wv.url), !tracker.inFlight,
              let data = try? JSONEncoder().encode(path), let arg = String(data: data, encoding: .utf8) else {
            load(url)
            return
        }
        if let here = wv.url, let herePath = Self.softPath(here, from: here), Self.samePlace(herePath, path) { return }
        // The page just before this one (e.g. Home's feed after a profile):
        // Back, exactly as Instagram's own back arrow would.
        if let back = wv.backForwardList.backItem?.url,
           let backPath = Self.softPath(back, from: wv.url), Self.samePlace(backPath, path) {
            wv.goBack()
            return
        }
        wv.evaluateJavaScript("window.__instahushGo ? window.__instahushGo(\(arg)) : 'missing'") { [weak self] result, _ in
            guard let self, gen == self.openGen else { return }
            switch result as? String {
            case "same": break
            case "clicked", "routed": self.checkOpen(gen: gen, step: 0)
            default: self.load(url)
            }
        }
    }

    /// When to look again after a "clicked" or "routed" open; only the last
    /// look may load the page in full.
    static let openChecks: [TimeInterval] = [1.0, 1.6, 2.2, 3.2]
    private func checkOpen(gen: Int, step: Int) {
        guard step < Self.openChecks.count else { return }
        let wait = Self.openChecks[step] - (step == 0 ? 0 : Self.openChecks[step - 1])
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, gen == self.openGen, let wv = self.webView else { return }
            let isLast = step == Self.openChecks.count - 1
            wv.evaluateJavaScript("window.__instahushGoCheck ? window.__instahushGoCheck(\(isLast)) : 'ok'") { [weak self] result, _ in
                guard let self, gen == self.openGen, (result as? String) == "waiting" else { return }
                self.checkOpen(gen: gen, step: step + 1)
            }
        }
    }

    /// "/neymarjr" and "/neymarjr/" are the same page.
    static func samePlace(_ a: String, _ b: String) -> Bool {
        func trimmed(_ p: String) -> String {
            let parts = p.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
            var path = String(parts.first ?? "")
            while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
            return parts.count > 1 ? path + "?" + parts[1] : path
        }
        return trimmed(a) == trimmed(b)
    }

    /// The path (and query) to open in place, or nil when only a full load
    /// will do: another site, or nothing of Instagram's on screen yet.
    static func softPath(_ url: URL, from current: URL?) -> String? {
        guard let current, current.host == url.host, url.scheme == "https", current.scheme == "https",
              let host = url.host, host == "www.instagram.com",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let path = parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath
        guard path.hasPrefix("/"), !path.hasPrefix("//") else { return nil }
        if let q = parts.percentEncodedQuery, !q.isEmpty { return path + "?" + q }
        return path
    }

    /// What runAction may ask hush.js to do (see runAction in hush.js):
    /// "create" opens Instagram's + menu, "createPost" / "createStory" pick
    /// that item from it without showing it, "activity" opens the heart.
    static let actions: Set<String> = ["create", "createPost", "createStory", "activity"]

    /// One of `actions`: taps Instagram's own control (see runAction in
    /// hush.js). Instagram's + only exists on the feed, so when the page has
    /// none, go to the feed and try again while it renders (about 6s at most).
    /// A new tap cancels any earlier retry, so + is never tapped twice.
    private var actionGen = 0
    func runAction(_ kind: String) {
        actionGen += 1
        runAction(kind, attempt: 0, gen: actionGen)
    }
    private func runAction(_ kind: String, attempt: Int, gen: Int) {
        guard gen == actionGen, Self.actions.contains(kind), let wv = webView else { return }
        wv.evaluateJavaScript("window.__instahushAction ? window.__instahushAction('\(kind)') : 'missing'") { [weak self] result, _ in
            guard let self, gen == self.actionGen, (result as? String) ?? "missing" == "missing", attempt < 15 else { return }
            if attempt == 0, let root = self.rootURL { wv.load(URLRequest(url: root)) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.runAction(kind, attempt: attempt + 1, gen: gen) }
        }
    }

    /// Tapping the tab you're already on: back to its first page, or to the
    /// top if you're already there (like any iPhone app).
    func goToRoot(_ root: URL) {
        guard let wv = webView else { return }
        if wv.url?.path == root.path {
            wv.evaluateJavaScript("window.scrollTo({ top: 0, behavior: 'smooth' })")
        } else {
            open(root)
        }
    }
}

/// What the page tells the app (see reportState in hush.js).
struct PageState: Equatable {
    var loggedIn = false
    var profilePath = ""
    /// The page shows Instagram's login form.
    var loggedOut = false
    /// One of Instagram's sign-in screens is showing (a way in, so the app
    /// never reloads over it while you type).
    var signIn = false
    /// Instagram's page background, e.g. "rgb(12, 16, 20)" (reported, not used yet).
    var background = ""
}


struct InstagramWebView: UIViewRepresentable {
    let controller: WebController
    let settings: HushSettings
    var startURL: URL? = nil
    /// False for tabs in the background. The view stays in the window (only
    /// see-through), never isHidden: WebKit drops a hidden view's drawing and
    /// shows a blank frame when it comes back, a flash on every tab switch.
    /// Background tabs pause their videos instead (hush.js).
    var isActive: Bool = true
    var onState: ((PageState) -> Void)? = nil
    /// Set for a web view shown in a sheet (e.g. "activity"): hush.js then
    /// hides Instagram's own header row there (see prelude).
    var sheet: String? = nil

    /// Turns off iOS's long-press "Save Image" / "Save Video" menu on every
    /// photo and video, so Hush can't be used to download anyone's media
    /// (App Review 5.2.3). Instagram's own buttons are unchanged.
    static let noSaveScript = """
    (function () {
      var css = "img, video, picture, a img { -webkit-touch-callout: none !important; }";
      function add() {
        if (document.getElementById("__ih-nosave")) return;
        var el = document.createElement("style");
        el.id = "__ih-nosave";
        el.textContent = css;
        (document.head || document.documentElement).appendChild(el);
      }
      if (document.documentElement) add();
      else document.addEventListener("DOMContentLoaded", add);
    })();
    """

    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1"

    func makeCoordinator() -> Coordinator { Coordinator(settings: settings, onState: onState, sheet: sheet) }

    func makeUIView(context: Context) -> WKWebView {
        Self.makeWebView(controller: controller, settings: settings, startURL: startURL,
                         coordinator: context.coordinator)
    }

    /// Builds a configured web view and starts loading it. Also used by
    /// ActivityPreloader, which owns its web view outside any one SwiftUI view.
    static func makeWebView(controller: WebController, settings: HushSettings, startURL: URL?,
                            coordinator: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Persistent store keeps you logged in between launches.
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all // no autoplay
        config.userContentController = coordinator.contentController
        coordinator.installScripts(settings: settings)

        let webView = WKWebView(frame: .zero, configuration: config)
        // No white flash: until Instagram draws its page (a new tab, a reload,
        // a page change) the app's own background shows through, black in dark
        // mode, instead of WebKit's default white.
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        // Stable mobile Safari identity, so Instagram serves the normal mobile site.
        webView.customUserAgent = Self.userAgent
        // Follows iOS's Larger Text setting (Instagram's pages ignore it).
        TextScale.track(webView)
        webView.allowsBackForwardNavigationGestures = true
        // Hush never saves anyone's photos or videos (App Review 5.2.3): no
        // long-press preview or "Save to Photos" menu on images, videos or links.
        webView.allowsLinkPreview = false
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        coordinator.observe(webView)
        controller.webView = webView
        // Native pull to refresh.
        let refresh = UIRefreshControl()
        refresh.addTarget(coordinator, action: #selector(Coordinator.pulled(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
        // Swipe back from the left edge works even when there's no page to go
        // back to: it returns to the tab's first page.
        let edge = UIScreenEdgePanGestureRecognizer(target: coordinator,
                                                    action: #selector(Coordinator.edgeSwiped(_:)))
        edge.edges = .left
        edge.delegate = coordinator
        webView.addGestureRecognizer(edge)
        coordinator.controller = controller
        #if DEBUG
        // Debug builds only: under unit tests, or with --offline-preview, load a
        // local placeholder instead of the live site, so nothing goes online.
        // Release builds never take this path. foryou.html is used only if it
        // has been added to the app bundle; otherwise the page is empty.
        if ProcessInfo.processInfo.arguments.contains("--offline-preview") ||
            ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            let fixture = Bundle.main.url(forResource: "foryou", withExtension: "html")
            let html = fixture.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            webView.loadHTMLString(html ?? "<main></main>", baseURL: settings.homeURL)
            return webView
        }
        #endif
        webView.load(URLRequest(url: startURL ?? settings.homeURL))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.wasActive != isActive {
            context.coordinator.wasActive = isActive
            // A tab in the background plays nothing (and can't start again
            // until you come back to it).
            if isActive {
                webView.evaluateJavaScript("window.__instahushResume && window.__instahushResume()")
            } else {
                webView.evaluateJavaScript("window.__instahushPause && window.__instahushPause()")
            }
            webView.setAllMediaPlaybackSuspended(!isActive)
        }
        context.coordinator.apply(settings, to: webView)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UIGestureRecognizerDelegate {
        weak var controller: WebController?
        let picker = NativePhotoPicker()
        var wasActive = true

        @objc func edgeSwiped(_ g: UIScreenEdgePanGestureRecognizer) {
            guard g.state == .ended, let wv = g.view as? WKWebView, !wv.canGoBack,
                  let root = controller?.rootURL, wv.url?.path != root.path else { return }
            // Only a real swipe, not a touch at the edge.
            guard g.translation(in: wv).x > 60 || g.velocity(in: wv).x > 500 else { return }
            wv.load(URLRequest(url: root))
        }

        // Only steps in when WebKit's own back swipe can't (no history).
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let wv = g.view as? WKWebView else { return false }
            return !wv.canGoBack
        }

        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        let contentController = WKUserContentController()
        private var settings: HushSettings
        private var urlObservation: NSKeyValueObservation?
        private let onState: ((PageState) -> Void)?
        /// See InstagramWebView.sheet.
        let sheet: String?

        private var rulesObserver: NSObjectProtocol?
        /// Recent web content crashes, so a page that keeps crashing WebKit
        /// isn't reloaded forever.
        private var crashTimes: [Date] = []

        init(settings: HushSettings, onState: ((PageState) -> Void)?, sheet: String? = nil) {
            self.settings = settings
            self.onState = onState
            self.sheet = sheet
            super.init()
            contentController.add(WeakHandler(self), name: "hush")
            // Updated hide rules apply from the next page load.
            rulesObserver = NotificationCenter.default.addObserver(forName: .hushRulesUpdated, object: nil,
                                                                   queue: .main) { [weak self] _ in
                guard let self else { return }
                self.installScripts(settings: self.settings)
            }
        }

        deinit { if let o = rulesObserver { NotificationCenter.default.removeObserver(o) } }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            let origin = message.frameInfo.securityOrigin
            guard message.frameInfo.isMainFrame, origin.protocol == "https",
                  ["www.instagram.com", "instagram.com", "m.instagram.com"].contains(origin.host.lowercased()),
                  let body = message.body as? [String: Any] else { return }
            // The caught-up screen's Messages button: switch to the Messages tab.
            if let tab = body["openTab"] as? String {
                NotificationCenter.default.post(name: .hushOpenTab, object: tab)
                return
            }
            // Followers, Following or a post's Likes was tapped in a tab: the app
            // shows it in its own sheet (ListSheet). Never from inside a sheet.
            if let raw = body["openList"] as? String {
                if sheet == nil, let url = URL(string: raw), ListPage.from(url) != nil {
                    NotificationCenter.default.post(name: .hushOpenList, object: self.controller,
                                                    userInfo: ["url": url])
                }
                return
            }
            // A story or post was shared: the app's "Posted" moment, then the feed
            // (see TabsModel.posted). Never from the Activity sheet.
            if body["posted"] != nil {
                if sheet == nil, let kind = PostedKind(message: body) {
                    NotificationCenter.default.post(name: .hushPosted, object: self.controller,
                                                    userInfo: ["kind": kind.rawValue])
                }
                return
            }
            // The feed's "You're all caught up" screen appeared (not in the Activity sheet).
            if body["caughtUp"] != nil {
                if sheet == nil {
                    NotificationCenter.default.post(name: .hushCaughtUp, object: self.controller)
                }
                return
            }
            // New activity (a follower, a like): the dot on the Hush bar's heart.
            if body["activityNew"] != nil {
                if sheet == nil {
                    NotificationCenter.default.post(name: .hushActivityNew, object: self.controller)
                }
                return
            }
            // A photo upload in the page: the iOS photo picker instead of WebKit's menu.
            if let pick = body["pick"] as? [String: Any] {
                if let wv = message.webView {
                    picker.present(for: wv, accept: pick["accept"] as? String ?? "",
                                   multiple: pick["multiple"] as? Bool ?? false)
                }
                return
            }
            let state = PageState(loggedIn: body["loggedIn"] as? Bool ?? false,
                                  profilePath: body["profile"] as? String ?? "",
                                  loggedOut: body["loggedOut"] as? Bool ?? false,
                                  signIn: body["signIn"] as? Bool ?? false,
                                  background: body["background"] as? String ?? "")
            // `ready`: the page has real content, not Instagram's splash or
            // skeleton (see reportReady in hush.js). Nothing else in it.
            if body["ready"] as? Bool == true {
                self.controller?.pageIsReady()
                return
            }
            // A state report: hush.js is running on the page (a quick load
            // is there; a cold launch waits for `ready`).
            self.controller?.pageReported()
            self.controller?.showsSignIn = state.signIn
            onState?(state)
        }

        @objc func pulled(_ sender: UIRefreshControl) {
            if let controller, controller.webView != nil {
                // The moon takes over from the spinner until the posts are back.
                controller.reload()
            } else {
                (sender.superview?.superview as? WKWebView)?.reload()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { sender.endRefreshing() }
        }

        private static let hushSource: String = {
            guard let url = Bundle.main.url(forResource: "hush", withExtension: "js"),
                  let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
            return s
        }()

        func installScripts(settings: HushSettings) {
            contentController.removeAllUserScripts()
            var prelude = InstagramWebView.prelude(settingsJSON: settings.json,
                                                   rulesJSON: RulesStore.shared.json, sheet: sheet)
            #if DEBUG
            // Debug builds only: --preview-tabs shows the logged-in look without logging in.
            if ProcessInfo.processInfo.arguments.contains("--preview-tabs") {
                prelude += " window.__instahushPreview = true;"
            }
            if ProcessInfo.processInfo.arguments.contains("--preview-suggestions") {
                prelude += " window.__instahush.hideSuggested = false;"
            }
            #endif
            contentController.addUserScript(WKUserScript(source: prelude + "\n" + Self.hushSource,
                                                         injectionTime: .atDocumentStart,
                                                         forMainFrameOnly: true))
            contentController.addUserScript(WKUserScript(source: InstagramWebView.noSaveScript,
                                                         injectionTime: .atDocumentStart,
                                                         forMainFrameOnly: false))
        }

        func apply(_ new: HushSettings, to webView: WKWebView) {
            guard new != settings else { return }
            settings = new
            installScripts(settings: new) // for future page loads
            webView.evaluateJavaScript("window.__instahushApply && window.__instahushApply(\(new.json));")
        }

        /// Backup for single-page navigation that slips past hush.js.
        func observe(_ webView: WKWebView) {
            urlObservation = webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
                guard let self, let url = wv.url else { return }
                if URLBlocker.shouldBlock(url: url, settings: self.settings) {
                    DispatchQueue.main.async { wv.load(URLRequest(url: self.settings.homeURL)) }
                } else {
                    DispatchQueue.main.async { [weak self] in self?.controller?.onRoute?(url) }
                }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            controller?.navigationStarted(navigation)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            controller?.navigationCommitted(navigation)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller?.navigationFinished(navigation)
            // A tab in the background that loaded a new page (e.g. after a
            // crash) stays paused.
            if !wasActive { webView.evaluateJavaScript("window.__instahushPause && window.__instahushPause()") }
            NotificationCenter.default.post(name: .hushPageLoaded, object: nil)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            controller?.navigationFailed(navigation, error: error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            controller?.navigationFailed(navigation, error: error)
        }

        /// WebKit's page process crashed or was killed (e.g. low memory): the
        /// view is blank. Load the same page again, with the moon showing.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            controller?.contentProcessTerminated()
            let now = Date()
            crashTimes = crashTimes.filter { now.timeIntervalSince($0) < 60 } + [now]
            guard crashTimes.count <= 3 else { return }
            let url = webView.url ?? controller?.rootURL ?? settings.homeURL
            webView.load(URLRequest(url: url))
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { return decisionHandler(.allow) }
            if URLBlocker.shouldBlock(url: url, settings: settings) {
                decisionHandler(.cancel)
                if webView.url == nil { webView.load(URLRequest(url: settings.homeURL)) }
                return
            }
            if action.targetFrame?.isMainFrame != false, URLBlocker.isExternal(url) {
                UIApplication.shared.open(url)
                return decisionHandler(.cancel)
            }
            decisionHandler(.allow)
        }

        // target=_blank links: open in the same view (or Safari if external).
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url {
                if URLBlocker.isExternal(url) { UIApplication.shared.open(url) }
                else if !URLBlocker.shouldBlock(url: url, settings: settings) { webView.load(action.request) }
            }
            return nil
        }
    }
}

extension InstagramWebView {
    /// The script that runs before hush.js at document start: settings, hide
    /// rules (plain data, validated by RulesStore, never code) and, for a web
    /// view in a sheet, which sheet it is (letters only).
    static func prelude(settingsJSON: String, rulesJSON: String, sheet: String?) -> String {
        var s = "window.__instahush = \(settingsJSON); window.__instahushNative = true;"
            + " window.__instahushRules = \(rulesJSON);"
        if let sheet {
            let name = sheet.filter { $0.isASCII && $0.isLetter }
            if !name.isEmpty { s += " window.__instahushSheet = \"\(name)\";" }
        }
        return s
    }
}

/// WKUserContentController keeps its handlers alive; this avoids a retain cycle.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}

extension Notification.Name {
    /// Posted when Instagram finishes loading a page (e.g. right after login).
    static let hushPageLoaded = Notification.Name("hushPageLoaded")
    /// A page asks to switch tab (object: the tab's raw value, e.g. "messages").
    static let hushOpenTab = Notification.Name("hushOpenTab")
    /// A story or post was shared (object: the tab's WebController; userInfo
    /// "kind": a PostedKind raw value).
    static let hushPosted = Notification.Name("hushPosted")
    /// RulesStore adopted new hide rules (they apply from the next page load).
    static let hushRulesUpdated = Notification.Name("hushRulesUpdated")
}
