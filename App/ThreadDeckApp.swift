import SwiftUI

@main
struct ThreadDeckApp: App {
    @StateObject private var manager = ThreadDeckManager()

    private var launchArgs: [String] {
        ProcessInfo.processInfo.arguments
    }

    var body: some Scene {
        WindowGroup {
            if launchArgs.contains("--screenshot-mode") {
                ScreenshotLabView()
                    .preferredColorScheme(.dark)
            } else {
                DashboardView(manager: manager)
                    .preferredColorScheme(.dark)
                    .onAppear {
                        #if DEBUG
                        if launchArgs.contains("--fixture=1host") {
                            manager.loadFixture(hosts: 1)
                            if launchArgs.contains("--pair-sheet") {
                                manager.showPairSheet = true
                            }
                            return
                        }
                        if launchArgs.contains("--fixture=2hosts") {
                            manager.loadFixture(hosts: 2)
                            if launchArgs.contains("--pair-sheet") {
                                manager.showPairSheet = true
                            }
                            return
                        }
                        #endif

                        manager.startIfNeeded()
                        if launchArgs.contains("--demo-dashboard") {
                            Task { await manager.startLocalDemo() }
                        } else if launchArgs.contains("--pair-sheet") {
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
