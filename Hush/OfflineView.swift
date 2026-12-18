import SwiftUI
import Network

/// How the offline note shows over a tab.
enum OfflineStyle: Equatable {
    /// Nothing of the page is on screen: the whole web area is replaced by the
    /// offline screen (the moon, "You're offline", Try again).
    case full
    /// A page is already there: it stays, and a small "No connection · Retry"
    /// capsule sits at the top.
    case capsule
}

/// The pure decisions behind the offline screen (no UIKit, no WebKit).
enum OfflinePolicy {
    /// The NSURLError codes that mean "no usable connection". Anything else
    /// (bad certificate, bad URL, blocked, unsupported...) is not shown as offline.
    static let connectivityCodes: Set<Int> = [
        NSURLErrorNotConnectedToInternet,   // -1009
        NSURLErrorNetworkConnectionLost,    // -1005
        NSURLErrorTimedOut,                 // -1001
        NSURLErrorCannotFindHost,           // -1003
        NSURLErrorCannotConnectToHost,      // -1004
        NSURLErrorDataNotAllowed,           // -1020
        NSURLErrorInternationalRoamingOff,  // -1018
    ]

    static func isConnectivityError(domain: String, code: Int) -> Bool {
        domain == NSURLErrorDomain && connectivityCodes.contains(code)
    }

    static func isConnectivityError(_ error: Error) -> Bool {
        let e = error as NSError
        return isConnectivityError(domain: e.domain, code: e.code)
    }

    /// NSURLErrorCancelled: a load replaced by another one (a redirect, a new
    /// tap, a blocked link). Never an error to the person.
    static func isCancellation(_ error: Error) -> Bool {
        let e = error as NSError
        return e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled
    }

    /// What to show for a failed load, or nil for "nothing" (cancelled and
    /// non-network errors). `hasContent`: an earlier page is on screen;
    /// `committed`: the failing load had already replaced it (a partly drawn
    /// page). Either one keeps the page and shows only the capsule.
    static func style(domain: String, code: Int, hasContent: Bool, committed: Bool) -> OfflineStyle? {
        guard isConnectivityError(domain: domain, code: code) else { return nil }
        return (hasContent || committed) ? .capsule : .full
    }

    static func style(for error: Error, hasContent: Bool, committed: Bool) -> OfflineStyle? {
        let e = error as NSError
        return style(domain: e.domain, code: e.code, hasContent: hasContent, committed: committed)
    }
}

extension Notification.Name {
    /// The network came back (it was down, now usable). Posted on the main queue.
    static let hushNetworkRestored = Notification.Name("hushNetworkRestored")
}

/// Watches the network only while some tab is showing the offline note, and
/// posts `.hushNetworkRestored` when a connection returns. Counted: the first
/// `begin()` starts the monitor, the last `end()` cancels it.
final class ConnectivityMonitor {
    static let shared = ConnectivityMonitor()
    private var monitor: NWPathMonitor?
    private var users = 0
    private var wasSatisfied: Bool?

    func begin() {
        users += 1
        guard monitor == nil else { return }
        wasSatisfied = nil
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            // Delivered on the main queue (see start below).
            guard let self else { return }
            let satisfied = path.status == .satisfied
            let back = self.wasSatisfied == false && satisfied
            self.wasSatisfied = satisfied
            if back { NotificationCenter.default.post(name: .hushNetworkRestored, object: nil) }
        }
        m.start(queue: .main)
        monitor = m
    }

    func end() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        monitor?.cancel()
        monitor = nil
        wasSatisfied = nil
    }
}

/// The offline screen (design 1A): the pulsing moon, a title, one line and a
/// Try again button, on the app's calm background.
struct OfflineScreen: View {
    let onRetry: () -> Void

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
            VStack(spacing: 10) {
                MoonLoader(size: 42)
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                Text("You're offline")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Check your connection.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    Haptics.tap()
                    onRetry()
                } label: {
                    Text("Try again")
                        .font(.headline)
                        .foregroundColor(Color(uiColor: .systemBackground))
                        .padding(.horizontal, 28)
                        .frame(minHeight: 44)
                        .background(Color.hush, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 14)
                .accessibilityLabel("Try again")
                .accessibilityHint("Loads the page again")
            }
            .padding(.horizontal, 32)
            .multilineTextAlignment(.center)
        }
    }
}

/// The small "No connection · Retry" capsule over a page that is still there.
struct OfflineCapsule: View {
    let onRetry: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            onRetry()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityHidden(true)
                Text("No connection · Retry")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundColor(Color(uiColor: .systemBackground))
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Color.hush, in: Capsule())
            .frame(minHeight: 44) // a 44pt tap target around the 36pt capsule
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
        .accessibilityLabel("No connection. Retry")
        .accessibilityHint("Loads the page again")
    }
}

/// The offline slot over one tab's web view (only that tab; the top bar and
/// tab bar stay). The animation lives here, like NoticeLayer, never in ContentView.
struct OfflineLayer: View {
    @ObservedObject var controller: WebController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            switch controller.offline {
            case .full:
                OfflineScreen { controller.retry() }
                    .transition(.opacity)
            case .capsule:
                OfflineCapsule { controller.retry() }
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            case nil:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeOut(duration: 0.2), value: controller.offline)
    }
}
