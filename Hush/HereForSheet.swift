import SwiftUI

/// "What are you here for?" (tony picked mockup B, 19 Dec): a short sheet over
/// the feed with Messages and Feed, so opening Hush for a message doesn't drift
/// into scrolling. Kept light on purpose ("not too tedious"):
/// - at most once a day (the first ordinary open of each calendar day),
/// - never on the day Hush is first used (the welcome and alerts come first),
/// - never when Hush was opened onto another tab (a message alert, a shortcut,
///   a remembered chat): that open already knows where it is going,
/// - one tap, and a swipe down just leaves you on the feed.
enum HereFor {
    static let lastDayKey = "hush.hereFor.lastDay"

    /// The local calendar day, e.g. "2026-12-19".
    static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// True on the first ordinary open of a new day. The very first time Hush
    /// asks (install day), it only records today and says no.
    static func shouldShow(now: Date = Date(), calendar: Calendar = .current,
                           defaults: UserDefaults = .standard) -> Bool {
        let today = dayString(now, calendar: calendar)
        guard let last = defaults.string(forKey: lastDayKey) else {
            defaults.set(today, forKey: lastDayKey)
            return false
        }
        return last != today
    }

    static func markShown(now: Date = Date(), calendar: Calendar = .current,
                          defaults: UserDefaults = .standard) {
        defaults.set(dayString(now, calendar: calendar), forKey: lastDayKey)
    }
}

struct HereForSheet: View {
    let onMessages: () -> Void
    let onFeed: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            Text("What are you here for?")
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
                .padding(.top, 28)
            HStack(spacing: 12) {
                choice("Messages", icon: "paperplane.fill", primary: true, action: onMessages)
                choice("Feed", icon: "house.fill", primary: false, action: onFeed)
            }
            .padding(.top, 20)
            Text("Swipe down to skip")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 14)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        // Short over the feed; taller with very large text so nothing is cut.
        .presentationDetents([typeSize.isAccessibilitySize ? .medium : .height(260)])
    }

    private func choice(_ title: String, icon: String, primary: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(primary ? Color.white : Color.hush)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(primary ? Color.white : Color.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 104)
            .padding(.vertical, 8)
            .background(primary ? Color.hush : Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(primary ? "Opens your messages" : "Stays on your feed")
    }
}
