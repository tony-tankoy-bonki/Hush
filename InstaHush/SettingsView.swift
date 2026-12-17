import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    var onReload: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image("AppIconPreview")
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
                            Text("Instagram, without the endless scroll")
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
                    Text("Reels are always hidden. Stories friends send you still open.")
                }

                Section {
                    row("Only show people I follow", "person.2", $store.settings.followingFeed)
                    row("Stop the feed after a while", "hand.raised", $store.settings.limitFeed)
                    if store.settings.limitFeed {
                        Stepper(value: $store.settings.feedLimit, in: 5...100, step: 5) {
                            Label("Stop after \(store.settings.feedLimit) posts", systemImage: "number")
                        }
                    }
                } header: {
                    Text("Feed")
                } footer: {
                    Text("Your feed shows posts from people you follow, newest first.")
                }

                Section("App icon") {
                    IconPicker()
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
                    Text("Message alerts can arrive 15 minutes to a few hours late, because Instagram doesn't send instant alerts to other apps. A reel a friend sends plays once, then takes you back to the chat.")
                }

                Section {
                    Button {
                        onReload()
                        dismiss()
                    } label: {
                        Label("Reload Instagram", systemImage: "arrow.clockwise")
                    }
                } footer: {
                    Text("Free, no account, no tracking. You log in on instagram.com itself and nothing leaves your phone. Web Instagram has no push notifications and limited posting.\n\n© 2026 Hush. All rights reserved.")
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
    @State private var current: String? = UIApplication.shared.alternateIconName

    var body: some View {
        HStack(spacing: 0) {
            ForEach(icons) { icon in
                Button {
                    UIApplication.shared.setAlternateIconName(icon.name) { error in
                        if error == nil { current = icon.name }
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
    }
}
