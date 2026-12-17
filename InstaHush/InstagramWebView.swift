import SwiftUI
import WebKit

final class WebController: ObservableObject {
    weak var webView: WKWebView?
    /// The tab's first page. A swipe from the left edge with no history left
    /// (e.g. a chat opened from an alert) goes back here.
    var rootURL: URL?
    func reload() { webView?.reload() }

    func load(_ url: URL) { webView?.load(URLRequest(url: url)) }

    /// Tapping the tab you're already on: back to its first page, or to the
    /// top if you're already there (like any iPhone app).
    func goToRoot(_ root: URL) {
        guard let wv = webView else { return }
        if wv.url?.path == root.path {
            wv.evaluateJavaScript("window.scrollTo({ top: 0, behavior: 'smooth' })")
        } else {
            wv.load(URLRequest(url: root))
        }
    }
}

/// What the page tells the app (see reportState in hush.js).
struct PageState: Equatable {
    var loggedIn = false
    var profilePath = ""
    /// The page shows Instagram's login form.
    var loggedOut = false
}

struct InstagramWebView: UIViewRepresentable {
    let controller: WebController
    let settings: HushSettings
    var startURL: URL? = nil
    var onState: ((PageState) -> Void)? = nil

    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1"

    func makeCoordinator() -> Coordinator { Coordinator(settings: settings, onState: onState) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Persistent store keeps you logged in between launches.
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all // no autoplay
        config.userContentController = context.coordinator.contentController
        context.coordinator.installScripts(settings: settings)

        let webView = WKWebView(frame: .zero, configuration: config)
        // Stable mobile Safari identity, so Instagram serves the normal mobile site.
        webView.customUserAgent = Self.userAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.observe(webView)
        controller.webView = webView
        // Native pull to refresh.
        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.pulled(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
        // Swipe back from the left edge works even when there's no page to go
        // back to: it returns to the tab's first page.
        let edge = UIScreenEdgePanGestureRecognizer(target: context.coordinator,
                                                    action: #selector(Coordinator.edgeSwiped(_:)))
        edge.edges = .left
        edge.delegate = context.coordinator
        webView.addGestureRecognizer(edge)
        context.coordinator.controller = controller
        webView.load(URLRequest(url: startURL ?? settings.homeURL))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.apply(settings, to: webView)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UIGestureRecognizerDelegate {
        weak var controller: WebController?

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

        init(settings: HushSettings, onState: ((PageState) -> Void)?) {
            self.settings = settings
            self.onState = onState
            super.init()
            contentController.add(WeakHandler(self), name: "hush")
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            let state = PageState(loggedIn: body["loggedIn"] as? Bool ?? false,
                                  profilePath: body["profile"] as? String ?? "",
                                  loggedOut: body["loggedOut"] as? Bool ?? false)
            onState?(state)
        }

        @objc func pulled(_ sender: UIRefreshControl) {
            (sender.superview?.superview as? WKWebView)?.reload()
            // Stop the spinner once the reload is under way; the cover fade takes over.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { sender.endRefreshing() }
        }

        private static let hushSource: String = {
            guard let url = Bundle.main.url(forResource: "hush", withExtension: "js"),
                  let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
            return s
        }()

        func installScripts(settings: HushSettings) {
            contentController.removeAllUserScripts()
            // CI screenshots (--preview-tabs) show the logged-in look without logging in.
            let preview = ProcessInfo.processInfo.arguments.contains("--preview-tabs") ? " window.__instahushPreview = true;" : ""
            let prelude = "window.__instahush = \(settings.json); window.__instahushNative = true;" + preview
            contentController.addUserScript(WKUserScript(source: prelude + "\n" + Self.hushSource,
                                                         injectionTime: .atDocumentStart,
                                                         forMainFrameOnly: true))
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
                    return
                }
                self.sectionChanged(to: url, in: wv)
            }
        }

        // Any move to another page (a tab, a chat, a profile, a post), whether
        // from Hush's buttons or Instagram's own links, cross-fades: a picture of
        // the old screen sits on top while Instagram draws the new one, then
        // fades away. The page itself is never dimmed or hidden.
        private var lastPath: String?

        static func shouldCrossFade(from old: String?, to new: String) -> Bool {
            guard let old, old != new else { return false }
            // Stories change the address every few seconds by themselves.
            if old.hasPrefix("/stories/") && new.hasPrefix("/stories/") { return false }
            return true
        }

        private func sectionChanged(to url: URL, in webView: WKWebView) {
            let path = url.path
            defer { lastPath = path }
            guard Self.shouldCrossFade(from: lastPath, to: path), cover == nil, !webView.isLoading,
                  let shot = webView.snapshotView(afterScreenUpdates: false) else { return }
            addCover(shot, to: webView)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in self?.uncover(duration: 0.16) }
        }

        private func addCover(_ shot: UIView, to webView: WKWebView) {
            shot.frame = webView.bounds
            shot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            shot.isUserInteractionEnabled = false
            webView.addSubview(shot)
            cover = shot
            // Never leave a stale picture up for long.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self, weak shot] in
                if let shot, self?.cover === shot { self?.uncover() }
            }
        }

        // Full page loads (login, Reload, some links) would flash white. Hold a
        // picture of the old page over the view, then fade it away once the new
        // page has started drawing.
        private weak var cover: UIView?

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            guard cover == nil, webView.url != nil,
                  let shot = webView.snapshotView(afterScreenUpdates: false) else { return }
            addCover(shot, to: webView)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            // Give the new page a moment to paint its first frame.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.uncover() }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { uncover() }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { uncover() }

        private func uncover(duration: TimeInterval = 0.2) {
            guard let shot = cover else { return }
            cover = nil
            let reduce = UIAccessibility.isReduceMotionEnabled
            UIView.animate(withDuration: reduce ? 0 : duration, delay: 0, options: [.curveEaseOut, .beginFromCurrentState],
                           animations: { shot.alpha = 0 }, completion: { _ in shot.removeFromSuperview() })
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            uncover()
            NotificationCenter.default.post(name: .hushPageLoaded, object: nil)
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
}
