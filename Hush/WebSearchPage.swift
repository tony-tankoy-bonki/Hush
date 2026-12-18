import SwiftUI
import WebKit

/// Instagram's own search page (/explore/search/), signed in, kept out of
/// sight while the search screen is open. Hush types into its search box and
/// reads the people back out (Resources/search-page.js), so results come from
/// the real website exactly as Safari would show them, without its grid.
@MainActor
final class WebSearchPage: NSObject, WKNavigationDelegate {
    static let pageURL = URL(string: "https://www.instagram.com/explore/search/")!

    enum Outcome { case people([SearchAccount]), signedOut, unavailable }

    private(set) var webView: WKWebView?
    private var loaded = false
    private var loadFailed = false

    private static let script: String = {
        guard let url = Bundle.main.url(forResource: "search-page", withExtension: "js"),
              let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return s
    }()

    /// Creates the page and starts loading it (call as the screen opens, so it
    /// is ready by the time you've typed a name).
    @discardableResult
    func start() -> WKWebView {
        if let webView { return webView }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // the app's own Instagram sign-in
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.allowsInlineMediaPlayback = true
        config.userContentController.addUserScript(
            WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let wv = KeyboardlessWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        wv.customUserAgent = InstagramWebView.userAgent
        wv.navigationDelegate = self
        wv.isUserInteractionEnabled = false
        wv.accessibilityElementsHidden = true
        webView = wv
        #if DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return wv }
        #endif
        wv.load(URLRequest(url: Self.pageURL))
        return wv
    }

    func stop() {
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
        loaded = false
        loadFailed = false
    }

    /// Asks Instagram's page for people matching `query`.
    func search(_ query: String) async -> Outcome {
        let wv = start()
        if loadFailed { reload(wv) }
        // Wait (up to ~10s) for the page and its search box.
        var ready = false
        for _ in 0..<50 {
            if Task.isCancelled { return .unavailable }
            if loaded, let url = wv.url, Self.isSignInPage(url) { return .signedOut }
            if loaded, (try? await wv.evaluateJavaScript("!!(window.__hushSearchReady && window.__hushSearchReady())")) as? Bool == true {
                ready = true
                break
            }
            if loadFailed { return .unavailable }
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard ready, !Task.isCancelled else { return .unavailable }
        // A newer search stops this one inside the page ("cancelled").
        let raw = try? await wv.callAsyncJavaScript(
            "return await window.__hushSearch(q, { timeoutMs: 8000, pollMs: 150 });",
            arguments: ["q": query], contentWorld: .page)
        return Self.outcome(from: raw)
    }

    /// Turns the script's answer into people (pure, so it can be tested).
    nonisolated static func outcome(from raw: Any?) -> Outcome {
        guard let dict = raw as? [String: Any], let status = dict["status"] as? String else { return .unavailable }
        switch status {
        case "none":
            return .people([])
        case "ok", "timeout":
            let list = (dict["users"] as? [[String: Any]]) ?? []
            var seen = Set<String>()
            let people = list.compactMap { u -> SearchAccount? in
                guard let name = u["username"] as? String, AccountSearchParser.isValidUsername(name),
                      seen.insert(name.lowercased()).inserted else { return nil }
                let pic = (u["picture"] as? String).flatMap(URL.init(string:))
                return SearchAccount(username: name,
                                     fullName: (u["fullName"] as? String) ?? "",
                                     pictureURL: pic.flatMap { AccountSearchParser.isInstagramPicture($0) ? $0 : nil },
                                     isVerified: (u["verified"] as? Bool) ?? false)
            }
            // A timeout with nothing to show is not "no one found".
            if status == "timeout" && people.isEmpty { return .unavailable }
            return .people(people)
        default:
            return .unavailable
        }
    }

    nonisolated static func isSignInPage(_ url: URL) -> Bool {
        url.path.hasPrefix("/accounts/login") || url.path.hasPrefix("/accounts/emailsignup") ||
            url.path.hasPrefix("/challenge")
    }

    private func reload(_ wv: WKWebView) {
        loaded = false
        loadFailed = false
        wv.load(URLRequest(url: Self.pageURL))
    }

    // MARK: WKNavigationDelegate

    /// Stays on Instagram: the search page, or the sign-in page it may send
    /// you to. Nothing else opens here.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        let host = url.host?.lowercased() ?? ""
        let onInstagram = url.scheme == "https" && (host == "www.instagram.com" || host == "instagram.com")
        if action.targetFrame?.isMainFrame == false { return decisionHandler(onInstagram || url.scheme == "about" ? .allow : .cancel) }
        let allowed = onInstagram && (url.path.hasPrefix("/explore/search") || Self.isSignInPage(url))
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { loadFailed = true }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // A cancelled redirect (e.g. one we refused) isn't a failure of the page.
        if (error as NSError).code == NSURLErrorCancelled { return }
        loadFailed = true
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { reload(webView) }
}

/// A web view that can never take the keyboard, so typing always stays in
/// Hush's own search field (tony's phone, 18 Dec 23:56: after a few letters
/// the hidden page grabbed the keyboard and the field stopped typing).
final class KeyboardlessWebView: WKWebView {
    override var canBecomeFirstResponder: Bool { false }
    override func becomeFirstResponder() -> Bool { false }
    override var inputAccessoryView: UIView? { nil }
}

/// Puts the search page in the window, invisibly and behind everything, so
/// WebKit keeps its timers running at full speed.
struct WebSearchPageHost: UIViewRepresentable {
    let page: WebSearchPage

    func makeUIView(context: Context) -> UIView {
        let host = UIView(frame: .zero)
        host.isUserInteractionEnabled = false
        host.accessibilityElementsHidden = true
        let wv = page.start()
        wv.alpha = 0.01 // drawn, so not throttled, but never seen
        host.addSubview(wv)
        return host
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
