import Network
import SwiftUI

/// What Hush can't do, because it uses Instagram's website. One list for
/// Settings (and, in the same words, the App Store text and website).
enum GoodToKnow {
    static let items = [
        "You can't delete your own comments",
        "No going live or creator tools",
        "Some story stickers and music are missing",
        "Message alerts can arrive a little late",
    ]
    static let footer = "Hush uses Instagram's website, so a few tools aren't here. That's the trade: fewer tools, a lot more time back in your day."
}

/// A tab whose page couldn't load for want of a connection: a calm screen
/// with the moon and Try again, never WebKit's blank page. Tries again by
/// itself as soon as the connection is back.
struct OfflineView: View {
    @ObservedObject var controller: WebController
    @ObservedObject private var network = NetworkWatch.shared

    var body: some View {
        if controller.offline {
            ZStack {
                Color(uiColor: .systemBackground)
                VStack(spacing: 12) {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(Color.hush)
                        .accessibilityHidden(true)
                    Text("You're offline")
                        .font(.title3.bold())
                        .padding(.top, 6)
                    Text("A good moment for a break. Hush will pick up where you left off.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        Haptics.tap()
                        controller.retry()
                    } label: {
                        Text("Try again")
                            .font(.body.weight(.semibold))
                            .padding(.horizontal, 28)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .tint(Color.hush)
                    .padding(.top, 8)
                }
                .padding(32)
            }
            .transition(.opacity)
            .onChange(of: network.online) { online in
                if online { controller.retry() }
            }
        }
    }
}

/// Whether the phone has a connection right now.
final class NetworkWatch: ObservableObject {
    static let shared = NetworkWatch()
    @Published private(set) var online = true
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            DispatchQueue.main.async { if self?.online != up { self?.online = up } }
        }
        monitor.start(queue: DispatchQueue(label: "hush.network"))
    }
}
