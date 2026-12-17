import SwiftUI

@main
struct ApexDriftApp: App {
    var body: some Scene {
        WindowGroup {
            GameRootView()
                .preferredColorScheme(.dark)
        }
        #if os(macOS)
        .defaultSize(width: 1280, height: 720)
        .windowStyle(.hiddenTitleBar)
        #endif
    }
}
