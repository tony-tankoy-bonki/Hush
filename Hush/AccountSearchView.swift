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

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { content }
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
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search people", text: $model.query)
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { model.searchNow() }
                    .font(.system(size: 17))
                    .accessibilityLabel("Search people")
                if !model.query.isEmpty {
                    Button {
                        model.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                            .frame(width: 44, height: 38)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, model.query.isEmpty ? 10 : 0)
            .frame(height: 38)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            Button("Cancel") {
                Haptics.tap()
                focused = false
                onClose()
            }
            .font(.system(size: 17))
            .foregroundStyle(Color.hush)
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 0.5)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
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
            if model.results.isEmpty {
                MoonLoader(size: 28)
                    .frame(width: 44, height: 44)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Searching")
                    .padding(.top, 48)
            } else {
                // Typing more of the same name: keep the list, gently dimmed.
                results.opacity(0.5)
            }
        case .results:
            results
        case .nothingFound:
            quietNote("No one found by that name.")
        case .signedOut:
            quietNote("Log in to Instagram in Home, then search again.")
        case .unavailable:
            VStack(spacing: 12) {
                quietNote("Search isn't answering right now.")
                Button("Try again") { model.retry() }
                    .font(.system(size: 16, weight: .semibold))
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
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let action {
                Button(action.0, action: action.1)
                    .font(.system(size: 15))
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
                                .font(.system(size: 16, weight: .semibold))
                                .lineLimit(1)
                            if account.isVerified {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color.hush)
                                    .accessibilityLabel("Verified")
                            }
                        }
                        if !account.fullName.isEmpty {
                            Text(account.fullName)
                                .font(.system(size: 15))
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
                        .font(.system(size: 14, weight: .medium))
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
        .frame(height: 64)
    }

    private func quietNote(_ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "moon.fill")
                .font(.system(size: 20))
                .foregroundStyle(Color.hush)
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .padding(.horizontal, 32)
    }
}

/// A round profile picture, with the first letter while it loads or if it can't.
private struct Avatar: View {
    let url: URL?
    let name: String

    var body: some View {
        ZStack {
            Circle().fill(Color.hush.opacity(0.14))
            Text(name.prefix(1).uppercased())
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.hush)
            if let url {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}
