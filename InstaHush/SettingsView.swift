import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    var onReload: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Hide Reels", isOn: $store.settings.hideReels)
                    if store.settings.hideReels {
                        Toggle("Still play a reel someone sends me", isOn: $store.settings.allowSingleReels)
                    }
                    Toggle("Hide Explore", isOn: $store.settings.hideExplore)
                    Toggle("Hide suggested posts and accounts", isOn: $store.settings.hideSuggested)
                    Toggle("Hide Stories", isOn: $store.settings.hideStories)
                } footer: {
                    Text("The Reels tab, the profile Reels tab and the endless Reels feed never open. A reel sent to you in DMs plays on its own, with no swiping to the next one.")
                }
                Section {
                    Toggle("Open on Following (newest first)", isOn: $store.settings.followingFeed)
                    Toggle("Stop the endless feed", isOn: $store.settings.limitFeed)
                    if store.settings.limitFeed {
                        Stepper("Show \(store.settings.feedLimit) posts", value: $store.settings.feedLimit, in: 5...100, step: 5)
                    }
                }
                Section {
                    Button("Reload Instagram") { onReload(); dismiss() }
                } footer: {
                    Text("Free, no account, no tracking. You log in on instagram.com itself and nothing leaves your phone. Web Instagram has no push notifications and limited posting.")
                }
            }
            .navigationTitle("InstaHush")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
