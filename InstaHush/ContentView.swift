import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: SettingsStore
    @State private var showSettings = false
    @StateObject private var web = WebController()

    var body: some View {
        InstagramWebView(controller: web, settings: store.settings)
            .ignoresSafeArea(.container, edges: .bottom)
            .overlay(alignment: .bottomLeading) {
                // GUESS: a small floating button sitting just above Instagram's tab bar.
                Button { showSettings = true } label: {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .padding(.leading, 12)
                .padding(.bottom, 64)
                .accessibilityLabel("InstaHush settings")
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(onReload: { web.reload() })
                    .environmentObject(store)
                    .presentationDetents([.medium, .large])
            }
    }
}
