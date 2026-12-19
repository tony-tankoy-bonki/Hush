import StoreKit
import SwiftUI

// Hush Supporter: one optional payment, no subscription. Hush itself stays free;
// Supporter only adds small extras (two app icons, a longer look back at your
// time). Offered once, quietly, after a week of use. Never at first launch,
// never while scrolling, never again after "Not now".

/// The App Store purchase. Create it in App Store Connect as a Non-Consumable
/// with this exact product ID, with Family Sharing on.
@MainActor
final class SupporterStore: ObservableObject {
    static let shared = SupporterStore()
    static let productID = "com.tankoybonki.hush.supporter"
    /// Remembered so extras unlock instantly at launch; the App Store result wins.
    static let cacheKey = "hush.supporter.v1"

    enum State: Equatable { case idle, loading, purchasing, failed(String) }

    @Published private(set) var isSupporter: Bool
    @Published private(set) var product: Product?
    @Published private(set) var state: State = .idle
    /// Bumped after a Supporter-only app icon was set back to Classic (a
    /// refund), so Settings can show the icon iOS now uses.
    @Published private(set) var iconResets = 0

    private let defaults: UserDefaults
    private var updates: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isSupporter = defaults.bool(forKey: Self.cacheKey)
    }

    /// Called once at launch: picks up purchases made elsewhere (Family Sharing,
    /// Ask to Buy approved later, refunds) and checks what this Apple ID owns.
    /// The product itself (its price) is only loaded when the Supporter page
    /// opens or a purchase starts, so launch never waits on the App Store.
    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                await self?.handle(result)
            }
        }
        Task { await refresh() }
    }

    func refresh() async {
        var owned = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil {
                owned = true
            }
        }
        let wasSupporter = isSupporter
        setSupporter(owned)
        // No longer owned (refunded while Hush was closed): back to Classic.
        if wasSupporter && !owned { resetSupporterIcon() }
    }

    func loadProduct() async {
        state = .loading
        do {
            product = try await Product.products(for: [Self.productID]).first
            state = .idle
        } catch {
            state = .failed("The App Store isn’t available right now.")
        }
    }

    func purchase() async {
        if product == nil { await loadProduct() }
        guard let product else {
            state = .failed("The App Store isn’t available right now.")
            return
        }
        state = .purchasing
        do {
            switch try await product.purchase() {
            case .success(let result):
                if await handle(result) {
                    state = .idle
                } else {
                    state = .failed("The App Store couldn’t confirm this purchase. Please try Restore Purchases later.")
                }
            case .pending:
                // Ask to Buy: StoreKit.Transaction.updates delivers it once approved.
                state = .idle
            case .userCancelled:
                state = .idle
            @unknown default:
                state = .idle
            }
        } catch {
            state = .failed("The purchase didn’t go through. You haven’t been charged.")
        }
    }

    /// Restore Purchases: asks the App Store to sync this Apple ID's purchases.
    func restore() async {
        state = .loading
        do {
            try await AppStore.sync()
            await refresh()
            state = isSupporter ? .idle : .failed("No Supporter purchase was found for this Apple ID.")
        } catch {
            state = .failed("Couldn’t reach the App Store. Please try again.")
        }
    }

    /// Returns false for a transaction the App Store couldn't verify. Those are
    /// finished too (so StoreKit doesn't hand them over again) but unlock nothing.
    @discardableResult
    private func handle(_ result: VerificationResult<StoreKit.Transaction>) async -> Bool {
        switch result {
        case .unverified(let t, _):
            await t.finish()
            return false
        case .verified(let t):
            if t.productID == Self.productID {
                let revoked = t.revocationDate != nil
                setSupporter(!revoked)
                if revoked { resetSupporterIcon() }
            }
            await t.finish()
            return true
        }
    }

    /// Indigo and Night are Supporter extras: after a refund, Hush goes back
    /// to the Classic icon.
    private func resetSupporterIcon() {
        guard UIApplication.shared.supportsAlternateIcons,
              UIApplication.shared.alternateIconName != nil else { return }
        UIApplication.shared.setAlternateIconName(nil) { [weak self] _ in
            Task { @MainActor in self?.iconResets += 1 }
        }
    }

    private func setSupporter(_ value: Bool) {
        if isSupporter != value { isSupporter = value }
        defaults.set(value, forKey: Self.cacheKey)
    }
}

/// When to offer Supporter: once, after real use, never to supporters.
enum SupporterOffer {
    static let seenKey = "hush.supporter.offered.v1"
    /// Days with at least a minute in Hush before the one offer.
    static let daysBeforeOffer = 7

    static func shouldOffer(daysUsed: Int, isSupporter: Bool, defaults: UserDefaults = .standard) -> Bool {
        !isSupporter && daysUsed >= daysBeforeOffer && !defaults.bool(forKey: seenKey)
    }

    static func markOffered(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: seenKey)
    }
}

/// What Supporter adds. Kept short on purpose: Hush's calm is never for sale.
enum SupporterExtras {
    static let items: [(icon: String, title: String)] = [
        ("app.badge", "Indigo and Night app icons"),
        ("calendar", "Your last four weeks in Hush"),
        ("heart", "Helps keep Hush independent and ad-free"),
    ]
}

private let brandIndigo = Color(red: 0x58 / 255, green: 0x56 / 255, blue: 0xD6 / 255)

/// The Supporter page: from Settings, a locked icon, or the one-time offer.
struct SupporterView: View {
    @ObservedObject var store: SupporterStore = .shared
    /// The one-time offer shows "Not now" instead of a toolbar.
    var isOffer = false
    var onClose: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color.hush)
                    .padding(.top, 32)
                    .accessibilityHidden(true)
                Text(store.isSupporter ? "Thank you" : "Hush Supporter")
                    .font(.title2.weight(.bold))
                    .padding(.top, 14)
                    .accessibilityAddTraits(.isHeader)
                Text(store.isSupporter
                     ? "You’re a Hush Supporter. Your extras are on, and you’re helping keep Hush calm and independent."
                     : "Hush is free and always will be. If it gives you time back, you can support it with one payment. No subscription.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .padding(.horizontal, 8)

                VStack(alignment: .leading, spacing: 14) {
                    ForEach(SupporterExtras.items, id: \.title) { item in
                        Label {
                            Text(item.title)
                        } icon: {
                            Image(systemName: item.icon)
                                .foregroundStyle(Color.hush)
                                .frame(width: 26)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(Color(UIColor.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.top, 24)

                HStack(spacing: 10) {
                    MakerAvatar(size: 32)
                    Text("\(MakerNote.supporterLine) – \(MakerNote.name)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .padding(.top, 16)
                .accessibilityElement(children: .combine)

                if !store.isSupporter {
                    buyButton.padding(.top, 20)
                    Text("Shared with your family through Family Sharing.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 10)
                }
                if case .failed(let message) = store.state {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 10)
                }
                if isOffer && !store.isSupporter {
                    Button("Not now") { onClose() }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.top, 4)
                }
                if !store.isSupporter {
                    Button("Restore Purchases") { Task { await store.restore() } }
                        .font(.footnote)
                        .frame(minHeight: 44)
                        .padding(.top, isOffer ? 0 : 8)
                        .disabled(store.state == .loading || store.state == .purchasing)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Color(UIColor.systemGroupedBackground))
        .task { if store.product == nil { await store.loadProduct() } }
        .onChange(of: store.isSupporter) { now in
            if now { Haptics.success() }
        }
    }

    private var buyButton: some View {
        Button {
            Task { await store.purchase() }
        } label: {
            Group {
                if store.state == .purchasing || (store.state == .loading && store.product == nil) {
                    ProgressView().tint(.white)
                } else if let product = store.product {
                    Text("Support Hush · \(product.displayPrice)")
                } else {
                    Text("Support Hush")
                }
            }
            .font(.headline)
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .tint(brandIndigo)
        .disabled(store.state == .purchasing)
    }
}

/// Shows the Supporter page once, a moment after Hush opens, after a week of use.
private struct SupporterOfferModifier: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var store = SupporterStore.shared
    @State private var showing = false
    /// Only offer when nothing else (welcome, alerts prompt) is on screen.
    var isClear: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: phase) { p in
                guard p == .active else { return }
                // Let Hush settle first; never interrupt the very first moments.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { check() }
            }
            .sheet(isPresented: $showing) {
                SupporterView(isOffer: true) { showing = false }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .tint(Color.hush)
            }
    }

    private func check() {
        guard isClear, !showing, phase == .active,
              SupporterOffer.shouldOffer(daysUsed: UsageTracker.shared.daysUsed, isSupporter: store.isSupporter)
        else { return }
        // Counts as offered as soon as it shows, even if swiped away.
        SupporterOffer.markOffered()
        showing = true
    }
}

extension View {
    /// Offers Hush Supporter once, after a week of use.
    func hushSupporterOffer(isClear: Bool) -> some View { modifier(SupporterOfferModifier(isClear: isClear)) }
}
