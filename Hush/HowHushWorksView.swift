import SwiftUI

/// Opens Instagram's website in Safari, or Instagram's app when it is installed.
/// Hush never depends on the app being there (App Store rule 4.2.3).
enum HushHandoff {
    static let safariURL = URL(string: "https://www.instagram.com")!
    static let instagramAppURL = URL(string: "instagram://app")!

    /// True only when LSApplicationQueriesSchemes lists `instagram` and the app is installed.
    static var instagramAppInstalled: Bool {
        UIApplication.shared.canOpenURL(instagramAppURL)
    }

    static func openSafari() {
        UIApplication.shared.open(safariURL)
    }

    /// Opens Instagram's app, and Safari when the app isn't there.
    static func openInstagram() {
        guard instagramAppInstalled else { return openSafari() }
        UIApplication.shared.open(instagramAppURL) { opened in
            if !opened { openSafari() }
        }
    }
}

/// Settings > "How Hush works": a read-only grouped list. What works
/// differently comes from limits.json (confirmed entries only), see LimitsStore.
struct HowHushWorksView: View {
    @ObservedObject private var limits = LimitsStore.shared

    var body: some View {
        List {
            Section("What Hush gives you") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Hush gives you time back.")
                        .font(.headline)
                    Text("No Reels, no Explore, no suggested posts. Just the people you follow and your messages. When you’ve caught up, you’re done.")
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 4)
            }

            let items = limits.groupedConfirmed.flatMap(\.items)
            if !items.isEmpty {
                Section("A few things work differently") {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                            Text(item.text)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 2)
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Section {
                Text("Do that one thing in Instagram’s app or in Safari, then come back.")
                Button {
                    HushHandoff.openSafari()
                } label: {
                    Label("Open in Safari", systemImage: "safari")
                }
                if HushHandoff.instagramAppInstalled {
                    Button {
                        HushHandoff.openInstagram()
                    } label: {
                        Label("Open Instagram", systemImage: "arrow.up.forward.app")
                    }
                }
            } header: {
                Text("When you need one of these")
            } footer: {
                Text("Hush is independent and isn’t affiliated with Instagram or Meta.")
                    .padding(.top, 8)
            }
        }
        .navigationTitle("How Hush works")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { limits.refreshIfStale() }
    }
}
