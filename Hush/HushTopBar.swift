import SwiftUI

/// Hush's own bar above Instagram: logo and name on the left; Instagram's
/// new post (+) and activity (heart) buttons and Hush settings on the right.
/// Instagram's own header row is hidden, so this is the only header.
/// Signed out (the "Log In or Sign Up" page, the login form) it shows only the
/// moon and "Hush", in the same place.
struct HushTopBar: View {
    var background: Color = Color(.systemBackground)
    /// +, heart and settings only show once you're signed in.
    var showActions: Bool = false
    var onCreate: () -> Void = {}
    var onActivity: () -> Void = {}
    var onSettings: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image("AppIconPreview")
                .resizable()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .accessibilityHidden(true)
            Text("Hush")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if showActions {
                    barButton("plus.app", label: "New post", tint: .primary, action: onCreate)
                    barButton("heart", label: "Activity", tint: .primary, action: onActivity)
                    barButton("slider.horizontal.3", label: "Hush settings", tint: Color.hush, action: onSettings)
                }
            }
            // Same height with or without buttons, so the logo and wordmark
            // never move.
            .frame(height: 44)
        }
        // 16pt from each edge: the logo on the left, and the settings glyph on
        // the right (its 44pt tap target overhangs by 10pt).
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(height: 54)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .background(background.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
        }
    }

    private func barButton(_ symbol: String, label: String, tint: Color,
                           action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44) // full-size tap target
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
