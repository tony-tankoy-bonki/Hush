import SwiftUI

@main
struct InstaHushApp: App {
    @StateObject private var store = SettingsStore()
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(store) }
    }
}
