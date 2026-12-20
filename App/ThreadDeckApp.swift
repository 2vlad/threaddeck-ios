import SwiftUI

@main
struct ThreadDeckApp: App {
    @StateObject private var manager = ThreadDeckManager()

    var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.arguments.contains("--screenshot-mode") {
                ScreenshotLabView()
                    .preferredColorScheme(.dark)
            } else {
                DashboardView(manager: manager)
                    .preferredColorScheme(.dark)
                    .onAppear {
                        manager.startIfNeeded()
                        if ProcessInfo.processInfo.arguments.contains("--demo-dashboard") {
                            Task { await manager.startLocalDemo() }
                        } else if ProcessInfo.processInfo.arguments.contains("--pair-sheet") {
                            manager.showPairSheet = true
                        }
                    }
                    .onOpenURL { url in
                        manager.handleIncomingURL(url)
                    }
            }
        }
    }
}
