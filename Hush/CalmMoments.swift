import StoreKit
import SwiftUI
import UIKit

extension Notification.Name {
    /// hush.js showed "You're all caught up" in a tab's feed.
    static let hushCaughtUp = Notification.Name("hushCaughtUp")
    /// hush.js saw Instagram's "new follower / like" pill (which it hides): the
    /// Hush bar's heart shows a quiet dot until Activity is opened.
    static let hushActivityNew = Notification.Name("hushActivityNew")
}

// MARK: Caught up

/// The end of the feed is Hush's best moment: a soft tap, and (rarely) the one
/// good time to ask for a rating, because the person has finished, not stopped mid-scroll.
enum CaughtUp {
    /// Not more than once a minute, so a refresh doesn't tap again.
    static let hapticGap: TimeInterval = 60
    private static var lastHaptic: Date?

    static func didShow(now: Date = Date()) {
        if let last = lastHaptic, now.timeIntervalSince(last) < hapticGap { return }
        lastHaptic = now
        let soft = UIImpactFeedbackGenerator(style: .soft)
        soft.impactOccurred(intensity: 0.7)
        ReviewPrompt.maybeAsk()
    }
}

// MARK: Review prompt

/// Asks for an App Store rating with Apple's own prompt, only:
/// - when someone has just reached "You're all caught up" (never while scrolling),
/// - after at least 5 days with Hush,
/// - at most once per version and once every 120 days.
/// iOS also limits the prompt to 3 times a year and may not show it at all.
enum ReviewPrompt {
    static let minDaysUsed = 5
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

    static func maybeAsk() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        guard shouldAsk(daysUsed: UsageTracker.shared.daysUsed, version: version, now: Date()) else { return }
        // Let the caught-up screen settle first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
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
                 text: "If you use Larger Text, Instagram's pages in Hush now grow with it."),
            Item(icon: "heart", title: "Hush Supporter",
                 text: "Hush stays free. If you'd like to support it, there's now a one-time option in Settings."),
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
            .tint(Color(red: 0x58 / 255, green: 0x56 / 255, blue: 0xD6 / 255))
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
    }
}
