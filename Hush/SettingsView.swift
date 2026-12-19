import SwiftUI
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var currentIcon = UIApplication.shared.alternateIconName
    @ObservedObject private var supporter = SupporterStore.shared
    @State private var showSupporter = false
    /// iOS has notifications off for Hush, so the alerts switch was turned off.
    @State private var alertsBlocked = false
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
                            Text("A calmer way to use social media")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    // No row padding below the slogan, so "What Hush does for
                    // you" follows at the usual section spacing (tony, 18 Dec).
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                Section {
                    fact("Short video feed hidden", "play.slash")
                    fact("Explore hidden", "safari")
                    fact("Suggested posts hidden", "person.crop.circle.badge.xmark")
                    fact("Home shows people you follow", "person.2")
                    fact("Messages, Stories and profiles work as usual", "bubble.left.and.bubble.right")
                    fact("Videos friends send you play once", "paperplane")
                    NavigationLink {
                        HowHushWorksView()
                    } label: {
                        Label("How Hush works", systemImage: "info.circle")
                    }
                } header: {
                    Text("What Hush does for you")
                }

                Section {
                    UsageCard()
                }

                Section("App icon") {
                    IconPicker(current: $currentIcon, isSupporter: supporter.isSupporter) {
                        showSupporter = true
                    }
                }

                Section {
                    Toggle(isOn: $store.settings.messageAlerts) {
                        Label("Tell me about new messages", systemImage: "bell.badge")
                    }
                    .onChange(of: store.settings.messageAlerts) { on in
                        if on {
                            Task {
                                await MessageAlerts.shared.requestPermission()
                                await syncAlertPermission()
                            }
                        }
                    }
                    .task { await syncAlertPermission() }
                    .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                        Task { await syncAlertPermission() }
                    }
                } header: {
                    Text("Message alerts")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if alertsBlocked {
                            Text("Notifications are off for Hush in iPhone Settings.")
                            Button("Open iPhone Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .font(.footnote.weight(.semibold))
                        }
                        Text("Message alerts can be delayed. iOS decides when Hush can check your inbox in the background.")
                    }
                }

                Section {
                    NavigationLink {
                        MakerNoteView()
                    } label: {
                        Label("Why I made Hush", systemImage: "lightbulb")
                    }
                    NavigationLink {
                        SupporterView()
                            .navigationTitle("")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        HStack {
                            // Once they've paid, "Become" no longer fits.
                            Label(supporter.isSupporter ? "Hush Supporter" : "Become a Hush Supporter",
                                  systemImage: "heart")
                            Spacer()
                            if supporter.isSupporter {
                                Text("Thank you")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } footer: {
                    if !supporter.isSupporter {
                        Text("Hush is free. Supporter is one optional payment that adds a few extras.")
                    }
                }

                Section {
                    NavigationLink {
                        BugReportView()
                    } label: {
                        Label("Report a bug", systemImage: "ladybug")
                    }
                    Link(destination: URL(string: "https://tony-tankoy-bonki.github.io/Hush/privacy/")!) {
                        Label("Privacy policy", systemImage: "hand.raised")
                    }
                    Button {
                        onReload()
                        dismiss()
                    } label: {
                        Label("Reload page", systemImage: "arrow.clockwise")
                    }
                } footer: {
                    VStack(spacing: 6) {
                        Text("Sign in directly with Instagram. Hush doesn’t require a separate account. Instagram receives your requests, including inbox checks when message alerts are enabled.")
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(BugReport.DeviceInfo.current.versionLabel)
                            .padding(.top, 14)
                        Text("© 2026 Hush. All rights reserved.")
                    }
                    .multilineTextAlignment(.center)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            // A refund set the app icon back to Classic (SupporterStore).
            .onChange(of: supporter.iconResets) { _ in
                currentIcon = UIApplication.shared.alternateIconName
            }
            .navigationDestination(isPresented: $showSupporter) {
                SupporterView()
                    .navigationTitle("")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    /// If iOS has notifications off for Hush, the alerts switch goes off and
    /// a note says where to turn them on. Turned back on in iPhone Settings,
    /// the note goes away.
    @MainActor private func syncAlertPermission() async {
        let status = await MessageAlerts.shared.permissionStatus()
        if MessageAlerts.shouldSwitchOff(enabled: store.settings.messageAlerts, status: status) {
            store.settings.messageAlerts = false
            alertsBlocked = true
        } else if status != .denied {
            alertsBlocked = false
        }
    }

    /// A plain statement (not a switch) of what Hush does.
    private func fact(_ title: String, _ icon: String) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(Color.hush)
        }
    }
}

/// Lets you switch between the three app icons.
struct IconPicker: View {
    private struct Choice: Identifiable {
        let name: String?   // nil = the main icon
        let preview: String
        let label: String
        /// Indigo and Night are a Supporter extra; Classic is everyone's.
        var needsSupporter: Bool { name != nil }
        var id: String { preview }
    }
    private let icons = [
        Choice(name: nil, preview: "AppIconPreview", label: "Classic"),
        Choice(name: "AppIconIndigo", preview: "AppIconIndigoPreview", label: "Indigo"),
        Choice(name: "AppIconNight", preview: "AppIconNightPreview", label: "Night"),
    ]
    @Binding var current: String?
    var isSupporter = false
    /// Tapping a locked icon opens the Supporter page.
    var onLocked: () -> Void = {}
    @State private var changing = false
    @State private var showError = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(icons) { icon in
                let locked = icon.needsSupporter && !isSupporter && current != icon.name
                Button {
                    if locked { onLocked(); return }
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
                            .overlay(alignment: .bottomTrailing) {
                                if locked {
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Color.white)
                                        .frame(width: 20, height: 20)
                                        .background(Color.hush, in: Circle())
                                        .overlay(Circle().strokeBorder(Color(UIColor.systemBackground), lineWidth: 2))
                                        .offset(x: 5, y: 5)
                                }
                            }
                        Text(icon.label)
                            .font(.footnote)
                            .foregroundStyle(current == icon.name ? .primary : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(locked ? "\(icon.label) icon, Supporter extra" : "\(icon.label) icon")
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
