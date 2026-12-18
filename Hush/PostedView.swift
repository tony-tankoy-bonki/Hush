import SwiftUI
import UIKit

/// What hush.js says was shared ({ posted: "story" | "post" }, see
/// checkPosted in hush.js).
enum PostedKind: String, Equatable {
    case story, post

    /// The `posted` key of a page message; nil for anything else.
    init?(message body: [String: Any]) {
        guard let raw = body["posted"] as? String, let kind = PostedKind(rawValue: raw) else { return nil }
        self = kind
    }

    var title: String {
        switch self {
        case .story: return "Shared to your story"
        case .post: return "Posted"
        }
    }

    static let subtitle = "Back to your feed…"
}

/// The "Posted" moment, as pure state: it shows, holds a moment (`hold`),
/// then the caller loads Home's feed, and it goes once the feed says it is
/// ready, or after `maxWait` at most. Timer callbacks carry the generation
/// they were started for, so an old timer never ends a newer moment.
struct PostedFlow: Equatable {
    /// How long the moment shows before going back to the feed.
    static let hold: TimeInterval = 1.3
    /// After the feed starts loading, go anyway after this long.
    static let maxWait: TimeInterval = 2.5
    /// The fade in and out.
    static let fade: TimeInterval = 0.3

    enum Phase: Equatable {
        case hidden
        /// On screen, holding.
        case showing
        /// On screen while Home's feed loads under it.
        case navigating
    }

    private(set) var phase: Phase = .hidden
    private(set) var kind: PostedKind = .post
    private(set) var generation = 0

    var isVisible: Bool { phase != .hidden }

    /// A `posted` message. True when the caller should start the moment
    /// (haptic, switch to Home) and call `holdElapsed` after `hold`. While
    /// one is already on screen, another is ignored.
    mutating func show(_ kind: PostedKind) -> Bool {
        guard phase == .hidden else { return false }
        self.kind = kind
        phase = .showing
        generation += 1
        return true
    }

    /// True when the caller should load Home's feed now and call
    /// `timedOut` after `maxWait`.
    mutating func holdElapsed(generation gen: Int) -> Bool {
        guard gen == generation, phase == .showing else { return false }
        phase = .navigating
        return true
    }

    /// Home's feed has real content (hush.js's `ready`). Before the feed was
    /// asked for, a `ready` is from some other page and doesn't count.
    mutating func feedReady() {
        if phase == .navigating { phase = .hidden }
    }

    /// `maxWait` after the feed was asked for: go anyway.
    mutating func timedOut(generation gen: Int) {
        if gen == generation, phase != .hidden { phase = .hidden }
    }
}

/// The calm "Posted" screen over the web area (the Hush bar and the tab bar
/// stay): the Hush moon scales in gently with a small check, then the title
/// and "Back to your feed…". With Reduce Motion it only fades in.
struct PostedView: View {
    let kind: PostedKind
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var badge = false

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
            VStack(spacing: 18) {
                ZStack(alignment: .bottomTrailing) {
                    if let moon = MoonLoaderView.moonImage(pointSize: 56, dark: scheme == .dark) {
                        Image(uiImage: moon)
                    }
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(Color.hush)
                        .background(Circle().fill(Color(uiColor: .systemBackground)).padding(-3))
                        .offset(x: 6, y: 4)
                        .scaleEffect(badge || reduceMotion ? 1 : 0.4)
                        .opacity(badge ? 1 : 0)
                }
                .scaleEffect(shown || reduceMotion ? 1 : 0.82)
                .opacity(shown ? 1 : 0)
                .accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text(kind.title)
                        .font(.title3.weight(.semibold))
                    Text(PostedKind.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .opacity(shown ? 1 : 0)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .accessibilityElement(children: .combine)
        }
        .onAppear {
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.25)) { shown = true; badge = true }
                return
            }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { shown = true }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6).delay(0.25)) { badge = true }
        }
    }
}

/// The slot for the "Posted" moment over the web area: it fades in and out
/// (only this layer animates; tabs and pages never do). While it shows it
/// takes the touches meant for the page under it.
struct PostedLayer: View {
    let flow: PostedFlow

    var body: some View {
        ZStack {
            if flow.isVisible {
                PostedView(kind: flow.kind)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: PostedFlow.fade), value: flow.isVisible)
    }
}
