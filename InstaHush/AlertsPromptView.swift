import SwiftUI

/// Our own screen that explains message alerts before iOS shows its permission pop-up.
/// Shown once, after the user has logged in, so the iOS pop-up appears over this
/// clean screen instead of over Instagram's busy page.
struct AlertsPromptView: View {
    @EnvironmentObject var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    static let shownKey = "alertsPromptShown"

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            ZStack(alignment: .topTrailing) {
                Image("AppIconPreview")
                    .resizable()
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
                Image(systemName: "bell.fill")
                    .foregroundStyle(Color.white)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor, in: Circle())
                    .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 3))
                    .offset(x: 12, y: -12)
            }
            .accessibilityHidden(true)

            VStack(spacing: 10) {
                Text("Know when friends message you")
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("Hush can check for new messages in the background and let you know. Alerts can arrive a little late, and they only open the chat, never Reels.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 28)
            .padding(.horizontal, 32)

            Spacer(minLength: 24)

            VStack(spacing: 12) {
                Button {
                    Task {
                        let ok = await MessageAlerts.shared.requestPermission()
                        store.settings.messageAlerts = ok
                        dismiss()
                    }
                } label: {
                    Text("Turn on alerts")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))

                Button("Not now") { dismiss() }
                    .font(.body.weight(.medium))
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
        .background(Color(.systemBackground))
        .onAppear { UserDefaults.standard.set(true, forKey: Self.shownKey) }
    }
}
