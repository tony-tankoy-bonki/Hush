import SwiftUI
import WebKit

final class WebController: ObservableObject {
    weak var webView: WKWebView?
    func reload() { webView?.reload() }
}

struct InstagramWebView: UIViewRepresentable {
    let controller: WebController
    let settings: HushSettings

    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1"

    func makeCoordinator() -> Coordinator { Coordinator(settings: settings) }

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
        // A tapped message alert opens that chat.
        MessageAlerts.shared.openURL = { [weak webView] url in webView?.load(URLRequest(url: url)) }
        let start = MessageAlerts.shared.takePendingURL() ?? settings.homeURL
        webView.load(URLRequest(url: start))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.apply(settings, to: webView)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let contentController = WKUserContentController()
        private var settings: HushSettings
        private var urlObservation: NSKeyValueObservation?

        init(settings: HushSettings) { self.settings = settings }

        private static let hushSource: String = {
            guard let url = Bundle.main.url(forResource: "hush", withExtension: "js"),
                  let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
            return s
        }()

        func installScripts(settings: HushSettings) {
            contentController.removeAllUserScripts()
            let prelude = "window.__instahush = \(settings.json);"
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

        // Switching section (Home, Messages, a profile...) cross-fades: a picture
        // of the old screen sits on top while Instagram draws the new one, then
        // fades away. The page itself is never dimmed or hidden.
        private var lastSection: String?

        private static func section(of url: URL) -> String {
            url.path.split(separator: "/").first.map(String.init) ?? ""
        }

        private func sectionChanged(to url: URL, in webView: WKWebView) {
            let now = Self.section(of: url)
            defer { lastSection = now }
            guard let before = lastSection, before != now, cover == nil, !webView.isLoading,
                  let shot = webView.snapshotView(afterScreenUpdates: false) else { return }
            addCover(shot, to: webView)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.uncover(duration: 0.22) }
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

extension Notification.Name {
    /// Posted when Instagram finishes loading a page (e.g. right after login).
    static let hushPageLoaded = Notification.Name("hushPageLoaded")
}
