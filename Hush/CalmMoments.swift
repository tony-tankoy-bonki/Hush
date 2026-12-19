import StoreKit
import SwiftUI
import UIKit

extension Notification.Name {
    /// hush.js saw Instagram's "new follower / like" pill (which it hides): the
    /// Hush bar's heart shows a quiet dot until Activity is opened.
    static let hushActivityNew = Notification.Name("hushActivityNew")
}

// MARK: Review prompt

/// Asks for an App Store rating with Apple's own prompt, only:
/// - at a calm moment, never while scrolling: when Settings is closed, or once
///   the "Posted" moment has played (tony, 19 Dec, after the caught-up screen
///   that used to ask was removed),
/// - after at least a week with Hush,
/// - at most once per version and once every 120 days.
/// iOS also limits the prompt to 3 times a year and may not show it at all.
enum ReviewPrompt {
    static let minDaysUsed = 7
    static let minGap: TimeInterval = 120 * 24 * 3600
    static let lastAskedKey = "hush.review.lastAsked"
    static let lastVersionKey = "hush.review.lastVersion"

    static func shouldAsk(daysUsed: Int, version: String, now: Date, defaults: UserDefaults = .standard) -> Bool {
        guard daysUsed >= minDaysUsed else { return false }
        if defaults.string(forKey: lastVersionKey) == version { return false }
        if let last = defaults.object(forKey: lastAskedKey) as? Date, now.timeIntervalSince(last) < minGap { return false }
        return true
    }

    static func markAsked(version: String, now: Date, defaults: UserDefaults = .standard) {
        defaults.set(now, forKey: lastAskedKey)
        defaults.set(version, forKey: lastVersionKey)
    }

    /// `after`: seconds to wait first, so whatever just closed or played has settled.
    static func maybeAsk(after delay: TimeInterval = 1.5) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        guard shouldAsk(daysUsed: UsageTracker.shared.daysUsed, version: version, now: Date()) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard UIApplication.shared.applicationState == .active,
                  let scene = UIApplication.shared.connectedScenes
                    .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
            markAsked(version: version, now: Date())
            AppStore.requestReview(in: scene)
        }
    }
}

// MARK: What's new

/// One calm card after an update, once per version, only for versions that
/// have something worth saying. Never on a fresh install (the welcome covers that).
enum WhatsNew {
    struct Item: Hashable {
        let icon: String
        let title: String
        let text: String
    }

    static let seenKey = "hush.whatsNew.seenVersion"

    /// Newest first. Keep each version to three items at most.
    static let notes: [String: [Item]] = [
        "1.0.0": [
            Item(icon: "square.grid.2x2", title: "This week, on your Home Screen",
                 text: "Add the Hush widget to see your time this week at a glance."),
            Item(icon: "textformat.size", title: "Bigger text, everywhere",
                 text: "If you use Larger Text, Instagram’s pages in Hush now grow with it."),
            Item(icon: "heart", title: "Hush Supporter",
                 text: "Hush stays free. If you’d like to support it, there’s now a one-time option in Settings."),
        ],
    ]

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// First launch: nothing is new yet.
    static func markCurrentSeen(version: String = currentVersion, defaults: UserDefaults = .standard) {
        defaults.set(version, forKey: seenKey)
    }

    static func itemsToShow(version: String = currentVersion, defaults: UserDefaults = .standard) -> [Item]? {
        guard defaults.string(forKey: seenKey) != version, let items = notes[version], !items.isEmpty else { return nil }
        return items
    }
}

struct WhatsNewView: View {
    let items: [WhatsNew.Item]
    var onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(Color.hush)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 36)
                        .accessibilityHidden(true)
                    Text("New in Hush")
                        .font(.title2.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                        .padding(.bottom, 28)
                        .accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(items, id: \.self) { item in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: item.icon)
                                    .font(.title3)
                                    .foregroundStyle(Color.hush)
                                    .frame(width: 32)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.headline)
                                    Text(item.text)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .padding(.horizontal, 24)
            }
            Button(action: onDone) {
                Text("Continue")
                    .font(.headline)
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .tint(Color.hushButton)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
    }
}
