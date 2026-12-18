import SwiftUI

extension Notification.Name {
    /// Ask for a one-time "Good to know" card. userInfo: ["id": limits.json entry id].
    static let hushGoodToKnow = Notification.Name("hushGoodToKnow")
}

enum GoodToKnow {
    static func seenKey(_ id: String) -> String { "goodToKnow.seen.\(id)" }

    static func hasSeen(_ id: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: seenKey(id))
    }

    static func markSeen(_ id: String, defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: seenKey(id))
    }

    /// The entry to show for a request: confirmed, known, and not shown before.
    static func entryToShow(id: String, store: LimitsStore = .shared,
                            defaults: UserDefaults = .standard) -> HushLimit? {
        guard !hasSeen(id, defaults: defaults), let entry = store.limit(id: id) else { return nil }
        return entry
    }

    static func post(id: String) {
        NotificationCenter.default.post(name: .hushGoodToKnow, object: nil, userInfo: ["id": id])
    }
}

/// A small bottom card for a moment when someone tries something Instagram's
/// website can't do. The wording comes from limits.json, by entry id.
struct GoodToKnowCard: View {
    let entry: HushLimit
    var onDismiss: () -> Void

    init?(entryId: String, store: LimitsStore = .shared, onDismiss: @escaping () -> Void) {
        guard let entry = store.limit(id: entryId) else { return nil }
        self.entry = entry
        self.onDismiss = onDismiss
    }

    init(entry: HushLimit, onDismiss: @escaping () -> Void) {
        self.entry = entry
        self.onDismiss = onDismiss
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(entry.text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            switch entry.instead {
            case .instagram where HushHandoff.instagramAppInstalled:
                handoff("Open Instagram") { HushHandoff.openInstagram() }
            case .instagram, .safari:
                handoff("Open in Safari") { HushHandoff.openSafari() }
            case .none:
                EmptyView()
            }
            Button(entry.instead == .none ? "Got it" : "Not now") { onDismiss() }
                .font(.body)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func handoff(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            onDismiss()
        } label: {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        // Brand indigo #5856D6 in both modes keeps white text readable (as in WelcomeView).
        .tint(Color(red: 0x58 / 255, green: 0x56 / 255, blue: 0xD6 / 255))
    }
}

/// Listens for `.hushGoodToKnow` and shows the card once per entry id.
private struct GoodToKnowModifier: ViewModifier {
    @State private var entry: HushLimit?

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .hushGoodToKnow)) { note in
                guard entry == nil, let id = note.userInfo?["id"] as? String,
                      let found = GoodToKnow.entryToShow(id: id) else { return }
                // Counts as seen as soon as it shows, even if swiped away.
                GoodToKnow.markSeen(id)
                entry = found
            }
            .sheet(item: $entry) { item in
                GoodToKnowCard(entry: item) { entry = nil }
                    .presentationDetents([.height(260), .large])
                    .presentationDragIndicator(.visible)
                    .tint(Color.hush)
            }
    }
}

extension View {
    /// Shows `GoodToKnowCard` when a `.hushGoodToKnow` notification arrives.
    func hushGoodToKnow() -> some View { modifier(GoodToKnowModifier()) }
}
