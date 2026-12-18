import SwiftUI

/// Small, calm notes Hush shows over the top of the page.
enum NoticeKind: String, Equatable, Identifiable {
    /// You were signed in before and the page now shows the login form.
    case signedOut
    /// The page no longer looks the way hush.js expects. Not shown yet: the
    /// page state has no signal for it; call TabsModel.show(.layoutChanged)
    /// once it does.
    case layoutChanged

    var id: String { rawValue }

    var title: String {
        switch self {
        case .signedOut: return "You're signed out"
        case .layoutChanged: return "Something changed"
        }
    }

    var message: String {
        switch self {
        case .signedOut: return "Sign in to Instagram below to pick up where you left off."
        case .layoutChanged: return "Instagram changed something. Hush may miss a spot until it's updated."
        }
    }
}

/// Decides when the signed-out note appears: once per sign-out, and only for
/// someone who was signed in before (a first launch has nothing to pick up).
struct SignOutNoticeRule {
    static let wasSignedInKey = "noticeWasSignedIn"
    static let shownKey = "noticeSignedOutShown"
    var defaults: UserDefaults = .standard

    /// Called with each page state; true when the note should appear now.
    func shouldShow(after state: PageState) -> Bool {
        if state.loggedIn {
            defaults.set(true, forKey: Self.wasSignedInKey)
            defaults.set(false, forKey: Self.shownKey)
            return false
        }
        guard state.loggedOut, defaults.bool(forKey: Self.wasSignedInKey),
              !defaults.bool(forKey: Self.shownKey) else { return false }
        defaults.set(true, forKey: Self.shownKey)
        return true
    }
}

/// A small card at the top of the page. It never covers the login form below
/// it, and the close button puts it away.
struct NoticeCard: View {
    let kind: NoticeKind
    let onClose: () -> Void

    private static let gradient = LinearGradient(
        colors: [Color(red: 0x6C / 255, green: 0x6A / 255, blue: 0xE6 / 255),
                 Color(red: 0x50 / 255, green: 0x4A / 255, blue: 0xCC / 255)],
        startPoint: .top, endPoint: .bottom)

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "moon.fill")
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(Self.gradient)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                    .font(.subheadline.weight(.semibold))
                Text(kind.message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // A 44pt tap target that lays out as 24pt, level with the moon.
            .padding(-10)
            .accessibilityLabel("Close")
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(Color(uiColor: .secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

/// The notice slot over the top of the page: the card slides in from under
/// the Hush bar (only the card moves; tabs and pages never animate).
struct NoticeLayer: View {
    let notice: NoticeKind?
    var onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let notice {
                NoticeCard(kind: notice, onClose: onClose)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .clipped() // slides in from under the top bar, not over it
        .animation(.easeOut(duration: 0.25), value: notice)
    }
}
