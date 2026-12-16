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
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(.primary.opacity(0.08)))
                        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
                }
                .padding(.leading, 12)
                .padding(.bottom, 64)
                .accessibilityLabel("InstaHush settings")
            }
            .onAppear {
                // Used by CI to screenshot the settings screen.
                if ProcessInfo.processInfo.arguments.contains("--show-settings") { showSettings = true }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(onReload: { web.reload() })
                    .environmentObject(store)
                    .presentationDetents([.medium, .large])
            }
    }
}
