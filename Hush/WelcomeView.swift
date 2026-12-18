import SwiftUI

/// A calm welcome, shown once on first launch, before the Instagram sign-in page.
/// Presented over ContentView by HushApp.
struct WelcomeView: View {
    static let shownKey = "welcomeShown"
    /// Brand indigo #5856D6 in light and dark mode, so white text on the button
    /// keeps a 5.6:1 contrast (as in AlertsPromptView).
    private static let indigo = Color(red: 0x58 / 255, green: 0x56 / 255, blue: 0xD6 / 255)
    /// The moon symbol gradient, #6C6AE6 to #504ACC.
    private static let moonGradient = LinearGradient(
        colors: [Color(red: 0x6C / 255, green: 0x6A / 255, blue: 0xE6 / 255),
                 Color(red: 0x50 / 255, green: 0x4A / 255, blue: 0xCC / 255)],
        startPoint: .top, endPoint: .bottom)

    var onGetStarted: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var moonSize: CGFloat = 72
    @State private var moonShown = false

    /// Show it once. Debug screenshot launches skip it, unless --show-welcome is passed.
    static func shouldShow(defaults: UserDefaults = .standard,
                           arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        if arguments.contains("--show-welcome") { return true }
        let previews = ["--show-settings", "--show-alerts-prompt", "--preview-tabs",
                        "--offline-preview", "--preview-suggestions"]
        if arguments.contains(where: { previews.contains($0) }) { return false }
        return !defaults.bool(forKey: shownKey)
    }

    static func markShown(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: shownKey)
    }

    var body: some View {
        // Scrolls at the largest text sizes; fills the screen otherwise.
        GeometryReader { geo in
            ScrollView {
                content
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .onAppear {
            if reduceMotion {
                moonShown = true
            } else {
                withAnimation(.easeOut(duration: 0.6)) { moonShown = true }
            }
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 32)

            Image(systemName: "moon.fill")
                .font(.system(size: min(moonSize, 120), weight: .regular))
                .foregroundStyle(Self.moonGradient)
                .opacity(moonShown ? 1 : 0)
                .scaleEffect(moonShown || reduceMotion ? 1 : 0.92)
                .accessibilityHidden(true)

            VStack(spacing: 10) {
                Text("Welcome to Hush")
                    .font(.largeTitle.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Social, without the scroll.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 28)
            .padding(.horizontal, 32)

            VStack(alignment: .leading, spacing: 20) {
                point("play.slash", "No Reels or Explore")
                point("person.2", "Just the people you follow")
                point("checkmark.circle", "Done when you’ve caught up")
            }
            .padding(.top, 40)
            .padding(.horizontal, 36)
            .frame(maxWidth: 440)

            Spacer(minLength: 32)

            VStack(spacing: 16) {
                Label {
                    Text("A few app-only extras stay in Instagram’s app.")
                } icon: {
                    Image(systemName: "info.circle")
                }
                .labelStyle(.titleAndIcon)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                Button {
                    Self.markShown()
                    if reduceMotion {
                        onGetStarted()
                    } else {
                        withAnimation(.easeInOut(duration: 0.35)) { onGetStarted() }
                    }
                } label: {
                    Text("Continue")
                        .font(.headline)
                        .foregroundStyle(Color.white)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .tint(Self.indigo)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: symbol)
                .font(.title3.weight(.medium))
                .foregroundStyle(Color.hush)
                // One column width for every icon, so the text lines up.
                .frame(width: 30)
                .accessibilityHidden(true)
            Text(text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
