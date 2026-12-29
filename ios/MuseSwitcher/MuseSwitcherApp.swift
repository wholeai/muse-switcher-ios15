import SwiftUI

@main
struct MuseSwitcherApp: App {
    @StateObject private var store = AccountStore()
    @AppStorage("appLanguage") private var appLanguage = "en"
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: appLanguage == "id" ? "id" : "en"))
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .background {
                        // Refresh the accounts.json cookie mirror before
                        // suspension. On iOS 15/16 this also snapshots the
                        // active cookie jar. The background task gives
                        // WebKit time to finish its asynchronous read.
                        WebViewManager.shared.saveAllCookies(into: store)
                    }
                }
        }
    }
}
