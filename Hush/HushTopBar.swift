import SwiftUI

/// Hush's own bar above Instagram: logo and name on the left; search (people
/// only), new post (+), activity (heart) and Hush settings on the right. The + opens a native iOS
/// menu (Post, Story); Hush then runs Instagram's own item for it.
/// Instagram's own header row is hidden, so this is the only header.
/// Signed out (the "Log In or Sign Up" page, the login form) it shows only the
/// moon and "Hush", in the same place.
struct HushTopBar: View {
    var background: Color = Color(.systemBackground)
    /// +, heart and settings only show once you're signed in.
    var showActions: Bool = false
    /// Something new in Activity: a small indigo dot on the heart.
    var activityDot: Bool = false
    var onSearch: () -> Void = {}
    var onCreatePost: () -> Void = {}
    var onCreateStory: () -> Void = {}
    var onActivity: () -> Void = {}
    var onSettings: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HushIcon(name: "AppIconPreview", size: 36)
                .accessibilityHidden(true)
            Text("Hush")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if showActions {
                    Group {
                        barButton("magnifyingglass", label: "Search people", tint: .primary, action: onSearch)
                        createMenu(label: "New post")
                        barButton("heart", label: "Activity", tint: .primary,
                                  value: activityDot ? "New" : nil, dot: activityDot, action: onActivity)
                        barButton("slider.horizontal.3", label: "Hush settings", tint: Color.hush, action: onSettings)
                    }
                    .transition(.opacity)
                }
            }
            // Signing in or out: the buttons fade in or out, never pop.
            .animation(.easeOut(duration: 0.2), value: showActions)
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

    /// The +: looks and lines up exactly like barButton (same glyph size,
    /// weight, colour and 44pt tap target), but opens a native menu.
    private func createMenu(label: String) -> some View {
        Menu {
            Button(action: onCreatePost) { Label("Post", systemImage: "square.grid.3x3") }
            Button(action: onCreateStory) { Label("Story", systemImage: "plus.circle.dashed") }
        } label: {
            barGlyph("plus.app", tint: .primary)
        }
        .menuIndicator(.hidden)
        .menuOrder(.fixed) // Post first, as written, wherever the menu opens
        .tint(.primary) // not the app's accent colour
        // A light tap as the menu opens, like the other buttons.
        .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
        .accessibilityLabel(label)
        // At the largest text sizes, touch and hold shows the button enlarged,
        // like iOS's own bars.
        .accessibilityShowsLargeContentViewer {
            Image(systemName: "plus.app")
            Text(label)
        }
    }

    private func barGlyph(_ symbol: String, tint: Color, dot: Bool = false) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 22, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 44, height: 44) // full-size tap target
            // The new-activity dot: 8pt, top right of the glyph, with a ring
            // of the bar's own colour so it sits cleanly on the heart's edge.
            .overlay(alignment: .center) {
                if dot {
                    Circle()
                        .fill(Color.hush)
                        .frame(width: 8, height: 8)
                        .padding(2)
                        .background(Circle().fill(background))
                        .offset(x: 10, y: -9)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
    }

    private func barButton(_ symbol: String, label: String, tint: Color,
                           value: String? = nil, dot: Bool = false,
                           action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            barGlyph(symbol, tint: tint, dot: dot)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "")
        .accessibilityShowsLargeContentViewer {
            Image(systemName: symbol)
            Text(label)
        }
    }
}

extension View {
    /// Fades in or out over 0.2s as `shown` changes (opacity only, so it's
    /// the same with Reduce Motion). Used for the tab bar at sign-in:
    /// ContentView itself stays free of animations (tab switches are instant).
    func signInFade(_ shown: Bool) -> some View {
        opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: shown)
    }
}
