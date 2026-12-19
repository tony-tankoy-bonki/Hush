import SwiftUI

/// Hush's calm search: a box and the people you look up. No Explore grid,
/// no suggested posts, no hashtags or places. Tapping someone opens their
/// profile in Home.
struct AccountSearchView: View {
    @StateObject private var model = AccountSearchModel.live()
    @FocusState private var focused: Bool
    /// The keyboard is on screen (from iOS's keyboard notifications).
    @State private var keyboardShown = false
    var onOpen: (URL) -> Void
    var onClose: () -> Void
    /// Grow with Larger Text; the default size is unchanged.
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 64
    @ScaledMetric(relativeTo: .body) private var fieldHeight: CGFloat = 38
    @ScaledMetric(relativeTo: .subheadline) private var removeGlyph: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                // Each screen (recents, moon, people, a note) fades into the next.
                // Opacity only, so it's calm with Reduce Motion too.
                ZStack(alignment: .top) {
                    LazyVStack(alignment: .leading, spacing: 0) { content }
                        // Typing more of the same name: keep the list, gently dimmed.
                        .overlay {
                            Color(.systemBackground)
                                .opacity(dimmed ? 0.5 : 0)
                                .allowsHitTesting(false)
                                .animation(.easeOut(duration: 0.2), value: dimmed)
                        }
                        .id(contentKey)
                        .transition(.opacity)
                }
                .animation(.easeOut(duration: 0.2), value: contentKey)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        // Instagram's search page, loading out of sight behind the screen.
        .background { if let page = model.page { WebSearchPageHost(page: page).frame(width: 1, height: 1) } }
        .onDisappear { model.page?.stop() }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardShown = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardShown = false
        }
        // If anything else takes the keyboard while it stays up (the hidden
        // search page must never, see KeyboardlessWebView), typing comes back
        // to this field. Swiping the keyboard away hides it, so that's left alone.
        .onChange(of: focused) { isFocused in
            guard !isFocused else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                if keyboardShown && !focused { focused = true }
            }
        }
        .onAppear {
            // A beat after the slide starts, so the keyboard rises with it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
        }
    }

    /// Same height and edges as HushTopBar, so nothing jumps as it slides up.
    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search people", text: $model.query)
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { model.searchNow() }
                    .font(.body)
                    .accessibilityLabel("Search people")
                if !model.query.isEmpty {
                    Button {
                        model.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                            .frame(width: 44, height: fieldHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, model.query.isEmpty ? 10 : 0)
            .frame(height: fieldHeight)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            Button("Cancel") {
                Haptics.tap()
                focused = false
                onClose()
            }
            .font(.body)
            .foregroundStyle(Color.hush)
        }
        .padding(.horizontal, 16)
        .frame(height: fieldHeight + 16)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
        }
    }

    /// Which screen the list shows. Typing more of the same name keeps the
    /// people list (only dimmed), so it doesn't fade into itself.
    private var contentKey: AccountSearchModel.Phase {
        model.phase == .searching && !model.results.isEmpty ? .results : model.phase
    }

    private var dimmed: Bool { model.phase == .searching && !model.results.isEmpty }

    @ViewBuilder private var content: some View {
        switch contentKey {
        case .idle:
            if model.recents.isEmpty {
                quietNote("Look up someone you know.")
            } else {
                sectionHeader("Recent", action: ("Clear", { model.clearRecents() }))
                ForEach(model.recents) { account in
                    row(account, removable: true)
                }
                quietNote("Only people. Nothing to scroll.")
            }
        case .searching:
            MoonLoader(size: 28)
                .frame(width: 44, height: 44)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Searching")
                .padding(.top, 48)
        case .results:
            results
        case .nothingFound:
            quietNote("No one found by that name.")
        case .signedOut:
            quietNote("Log in to Instagram in Home, then search again.")
        case .unavailable:
            VStack(spacing: 12) {
                quietNote("Search isn’t answering right now.")
                Button("Try again") { model.retry() }
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.hush)
            }
        }
    }

    @ViewBuilder private var results: some View {
        sectionHeader("People", action: nil)
        ForEach(model.results) { account in
            row(account, removable: false)
        }
    }

    private func sectionHeader(_ title: String, action: (String, () -> Void)?) -> some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let action {
                Button(action.0, action: action.1)
                    .font(.subheadline)
                    .foregroundStyle(Color.hush)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }

    private func row(_ account: SearchAccount, removable: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                Haptics.tap()
                focused = false
                onOpen(model.open(account))
            } label: {
                HStack(spacing: 12) {
                    Avatar(url: account.pictureURL, name: account.username)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(account.username)
                                .font(.callout.weight(.semibold))
                                .lineLimit(1)
                            if account.isVerified {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.caption)
                                    .foregroundStyle(Color.hush)
                                    .accessibilityLabel("Verified")
                            }
                        }
                        if !account.fullName.isEmpty {
                            Text(account.fullName)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if removable {
                Button {
                    model.removeRecent(account)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: removeGlyph, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -14) // glyph lines up with the 16pt edge
                .accessibilityLabel("Remove \(account.username)")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: rowHeight)
    }

    private func quietNote(_ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "moon.fill")
                .font(.title3)
                .foregroundStyle(Color.hush)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .padding(.horizontal, 32)
    }
}

/// A round profile picture, with the first letter while it loads or if it can't.
/// Pictures come from AvatarImages, so they show at once when seen before.
private struct Avatar: View {
    let url: URL?
    let name: String
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 48
    @State private var image: UIImage?

    init(url: URL?, name: String) {
        self.url = url
        self.name = name
        _image = State(initialValue: url.flatMap(AvatarImages.cached))
    }

    var body: some View {
        ZStack {
            Circle().fill(Color.hush.opacity(0.14))
            Text(name.prefix(1).uppercased())
                .font(.system(size: size * 0.375, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.hush)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        .accessibilityHidden(true)
        .task(id: url) {
            guard let url else { image = nil; return }
            if let hit = AvatarImages.cached(url) { image = hit; return }
            image = nil
            if let loaded = await AvatarImages.load(url), !Task.isCancelled { image = loaded }
        }
    }
}

/// Search's profile pictures, kept in memory while Hush runs, so scrolling
/// back or searching again never downloads or redraws them twice.
enum AvatarImages {
    private static let cache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.countLimit = 200
        return c
    }()

    /// Public picture servers: no cookies sent or kept.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 10
        return URLSession(configuration: config)
    }()

    static func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    /// Downloads the picture and decodes it off the main thread.
    static func load(_ url: URL) async -> UIImage? {
        guard AccountSearchParser.isInstagramPicture(url),
              let result = try? await session.data(from: url),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let full = UIImage(data: result.0) else { return nil }
        let image = await full.byPreparingForDisplay() ?? full
        cache.setObject(image, forKey: url as NSURL)
        return image
    }
}
