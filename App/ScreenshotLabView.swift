import ActivityKit
import SwiftUI

/// Headless simulator mode (`--screenshot-mode`) for automated App Store 6.9" and Lock Screen verification.
struct ScreenshotLabView: View {
    private let now = Date().timeIntervalSince1970

    private var demoState: AgentBoardAttributes.ContentState {
        AgentBoardAttributes.ContentState.demoSample(now: now)
    }

    private var offlineState: AgentBoardAttributes.ContentState {
        var s = AgentBoardAttributes.ContentState.demoSample(now: now)
        s.frozenAt = now - 360
        return s
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(tdHex: 0x151822), Color(tdHex: 0x0A0C10)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 20) {
                HStack(spacing: 8) {
                    ThreadDeckMark(size: 20)
                    Text("ThreadDeck · \(Locale.current.identifier)")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.9))
                }
                .padding(.top, 14)

                cardBox(title: "Tiles · 2x2 Grid", width: 361) {
                    ThreadDeckLockScreenCard(state: demoState, isStale: false, layout: .tiles)
                }

                cardBox(title: "List · Compact Rows", width: 361) {
                    ThreadDeckLockScreenCard(state: demoState, isStale: false, layout: .list)
                }

                cardBox(title: "Host Offline / Frozen", width: 361) {
                    ThreadDeckLockScreenCard(state: offlineState, isStale: false, layout: .list)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
        }
        .task {
            await startDemoActivity()
        }
    }

    @ViewBuilder
    private func cardBox<Content: View>(title: String, width: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.55))

            content()
                .frame(width: width)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color(tdHex: 0x161619, opacity: 0.82))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                )
        }
    }

    private func startDemoActivity() async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for existing in Activity<AgentBoardAttributes>.activities {
            await existing.end(nil, dismissalPolicy: .immediate)
        }
        let content = ActivityContent(state: demoState, staleDate: Date().addingTimeInterval(3600))
        _ = try? Activity<AgentBoardAttributes>.request(
            attributes: AgentBoardAttributes(),
            content: content,
            pushType: nil
        )
    }
}
