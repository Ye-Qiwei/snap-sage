import SwiftUI

@main
struct ComposeCoachApp: App {
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(settings)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
        }
    }
}
