import UIKit
import WebKit

/// Larger Text for Instagram's pages. Instagram's website uses fixed pixel
/// sizes, so iOS's text size setting doesn't reach it. When someone has chosen
/// larger text, Hush zooms the page to match (like Safari's page zoom, which
/// reflows the page rather than making it scroll sideways). At the default
/// size and smaller, pages are untouched.
enum TextScale {
    /// Page zoom for a text size setting. Capped at 1.5 so pages stay usable.
    static func pageZoom(for category: UIContentSizeCategory) -> CGFloat {
        switch category {
        case .extraLarge: return 1.1
        case .extraExtraLarge: return 1.15
        case .extraExtraExtraLarge: return 1.2
        case .accessibilityMedium: return 1.3
        case .accessibilityLarge: return 1.35
        case .accessibilityExtraLarge: return 1.4
        case .accessibilityExtraExtraLarge: return 1.45
        case .accessibilityExtraExtraExtraLarge: return 1.5
        default: return 1.0 // .large (the iOS default) and smaller
        }
    }

    static var current: CGFloat { pageZoom(for: UIApplication.shared.preferredContentSizeCategory) }

    private static let webViews = NSHashTable<WKWebView>.weakObjects()
    private static var observing = false

    /// Applies the current zoom now and whenever the text size setting changes.
    static func track(_ webView: WKWebView) {
        webView.pageZoom = current
        webViews.add(webView)
        guard !observing else { return }
        observing = true
        NotificationCenter.default.addObserver(forName: UIContentSizeCategory.didChangeNotification,
                                               object: nil, queue: .main) { _ in
            let zoom = current
            for view in webViews.allObjects where view.pageZoom != zoom { view.pageZoom = zoom }
        }
    }
}
