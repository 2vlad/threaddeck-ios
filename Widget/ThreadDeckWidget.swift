import ActivityKit
import SwiftUI
import WidgetKit

struct ThreadDeckActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AgentBoardAttributes.self) { context in
            let layout = context.state.layout ?? LayoutPreferenceStore.load()
            ThreadDeckLockScreenCard(
                state: context.state,
                isStale: context.isStale,
                layout: layout
            )
            .activityBackgroundTint(Color(tdHex: 0x161619, opacity: 0.54))
            .activitySystemActionForegroundColor(Color.white.opacity(0.88))
            .widgetURL(primaryDestination(for: context))
        } dynamicIsland: { context in
            let offline = context.state.isFrozen || context.isStale
            let accent = offline ? Color(tdHex: 0x8E8E93) : context.state.topTone.color
            let layout = context.state.layout ?? LayoutPreferenceStore.load()

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        ThreadDeckMark(size: 16, monochromeColor: offline ? Color.white.opacity(0.45) : nil)
                        Text(offline ? NSLocalizedString("status.offline", comment: "") : "ThreadDeck")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.80))
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    ThreadDeckCountersPillView(counts: context.state.counts)
                        .padding(.trailing, 4)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    if layout == .list {
                        ThreadDeckListRows(
                            items: Array(context.state.items.prefix(4)),
                            rowHeight: 22,
                            offline: offline
                        )
                        .padding(.top, 2)
                    } else {
                        ThreadDeckTilesGrid(
                            items: Array(context.state.items.prefix(4)),
                            tileHeight: 43,
                            offline: offline
                        )
                        .padding(.top, 2)
                    }
                }
            } compactLeading: {
                Image(systemName: offline ? "wifi.slash" : context.state.topCode.sfSymbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
            } compactTrailing: {
                Text("\(max(0, context.state.topCount))")
                    .font(.system(size: 14, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(accent)
            } minimal: {
                ZStack(alignment: .topTrailing) {
                    ThreadDeckMark(size: 13, monochromeColor: .white)
                        .padding(2)
                    Circle()
                        .fill(accent)
                        .frame(width: 6, height: 6)
                }
            }
            .widgetURL(primaryDestination(for: context))
            .keylineTint(accent.opacity(offline ? 0.25 : context.state.topTone.keylineOpacity))
        }
    }

    private func primaryDestination(for context: ActivityViewContext<AgentBoardAttributes>) -> URL {
        if let first = context.state.items.first {
            return first.destinationURL
        }
        return context.state.fallbackBoardURL
    }
}
