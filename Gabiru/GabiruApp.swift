import SwiftUI

@main
struct GabiruApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var studio = Studio()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(studio)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1200, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
