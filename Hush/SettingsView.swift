import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var currentIcon = UIApplication.shared.alternateIconName
    var onReload: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image((currentIcon ?? "AppIcon") + "Preview")
                            .resizable()
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                            .accessibilityHidden(true)
                        VStack(spacing: 2) {
                            Text("Hush")
                                .font(.title3.weight(.semibold))
                            Text("A calmer way to use social")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                }

                Section {
                    row("Hide the Explore page", "safari", $store.settings.hideExplore)
                    row("Hide suggested posts", "person.2.badge.plus", $store.settings.hideSuggested)
                    row("Hide the Stories bar", "circle.dashed", $store.settings.hideStories)
                } header: {
                    Text("Hide")
                } footer: {
                    Text("The Reels feed is always hidden. You can still open Stories shared in messages.")
                }

                Section {
                    row("Only show people I follow", "person.2", $store.settings.followingFeed)
                } header: {
                    Text("Feed")
                } footer: {
                    Text(store.settings.followingFeed
                         ? "Home opens Instagram’s Following feed, newest first."
                         : "Home opens Instagram’s standard feed.")
                }

                Section("App icon") {
                    IconPicker(current: $currentIcon)
                }

                Section {
                    row("Tell me about new messages", "bell.badge", $store.settings.messageAlerts)
                        .onChange(of: store.settings.messageAlerts) { on in
                            if on { Task { await MessageAlerts.shared.requestPermission() } }
                        }
                    row("Play reels friends send me", "paperplane", $store.settings.allowSingleReels)
                } header: {
                    Text("Messages")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Message alerts can be delayed. iOS decides when Hush can check your inbox in the background.")
                        Text(store.settings.allowSingleReels
                             ? "Shared reels play once without opening the Reels feed."
                             : "Links to individual reels are blocked.")
                    }
                }

                Section {
                    Button {
                        onReload()
                        dismiss()
                    } label: {
                        Label("Reload page", systemImage: "arrow.clockwise")
                    }
                    Link(destination: URL(string: "https://tony-tankoy-bonki.github.io/Hush/privacy/")!) {
                        Label("Privacy policy", systemImage: "hand.raised")
                    }
                } footer: {
                    Text("Sign in directly with Instagram. Hush doesn’t require a separate account. Instagram receives your requests, including inbox checks when message alerts are enabled.\n\n© 2026 Hush. All rights reserved.")
                }
            }
            .animation(.default, value: store.settings)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func row(_ title: String, _ icon: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Label(title, systemImage: icon) }
    }
}

/// Lets you switch between the three app icons.
struct IconPicker: View {
    private struct Choice: Identifiable {
        let name: String?   // nil = the main icon
        let preview: String
        let label: String
        var id: String { preview }
    }
    private let icons = [
        Choice(name: nil, preview: "AppIconPreview", label: "Classic"),
        Choice(name: "AppIconIndigo", preview: "AppIconIndigoPreview", label: "Indigo"),
        Choice(name: "AppIconNight", preview: "AppIconNightPreview", label: "Night"),
    ]
    @Binding var current: String?
    @State private var changing = false
    @State private var showError = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(icons) { icon in
                Button {
                    guard current != icon.name, !changing else { return }
                    changing = true
                    UIApplication.shared.setAlternateIconName(icon.name) { error in
                        DispatchQueue.main.async {
                            changing = false
                            current = UIApplication.shared.alternateIconName
                            showError = error != nil
                        }
                    }
                } label: {
                    VStack(spacing: 8) {
                        Image(icon.preview)
                            .resizable()
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 13.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13.5, style: .continuous)
                                    .strokeBorder(current == icon.name ? Color.hush : Color.primary.opacity(0.1),
                                                  lineWidth: current == icon.name ? 3 : 1)
                            )
                        Text(icon.label)
                            .font(.footnote)
                            .foregroundStyle(current == icon.name ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(icon.label) icon")
                .accessibilityAddTraits(current == icon.name ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
        .alert("Couldn’t change the app icon", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try again later.")
        }
    }
}
