import SwiftUI

@main
struct PersonalFinanceOSApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environmentObject(appState)
        }
        .windowResizability(.contentSize)
    }
}
