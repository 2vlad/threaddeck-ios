import SwiftUI

/// Original monochrome/colored 2x2 grid emblem for ThreadDeck (independent brand identity).
public struct ThreadDeckMark: View {
    public var size: CGFloat = 16
    public var monochromeColor: Color? = nil

    public init(size: CGFloat = 16, monochromeColor: Color? = nil) {
        self.size = size
        self.monochromeColor = monochromeColor
    }

    public var body: some View {
        let gap = max(1.5, size * 0.12)
        let corner = max(2.0, size * 0.16)
        let cell = (size - gap) / 2.0

        VStack(spacing: gap) {
            HStack(spacing: gap) {
                tile(color: monochromeColor ?? AgentBoardAttributes.Tone.waiting.color, size: cell, corner: corner)
                tile(color: monochromeColor ?? AgentBoardAttributes.Tone.alert.color, size: cell, corner: corner)
            }
            HStack(spacing: gap) {
                tile(color: monochromeColor ?? AgentBoardAttributes.Tone.done.color, size: cell, corner: corner)
                tile(color: monochromeColor ?? AgentBoardAttributes.Tone.working.color, size: cell, corner: corner)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func tile(color: Color, size: CGFloat, corner: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(color)
            .frame(width: size, height: size)
    }
}

/// Shared Lock Screen card used identically by WidgetKit and in-app previews.
/// Supports both `tiles` (Quiet Grid 2x2) and `list` (Sidebar Mirror rows).
public struct ThreadDeckLockScreenCard: View {
    public let state: AgentBoardAttributes.ContentState
    public let isStale: Bool
    public let layout: BoardLayoutStyle

    public init(
        state: AgentBoardAttributes.ContentState,
        isStale: Bool = false,
        layout: BoardLayoutStyle = .tiles
    ) {
        self.state = state
        self.isStale = isStale
        self.layout = layout
    }

    private var visibleItems: [AgentBoardAttributes.BoardItem] {
        Array(state.items.prefix(4))
    }

    private var hiddenCount: Int {
        max(0, state.total - visibleItems.count)
    }

    private var effectivelyOffline: Bool {
        state.isFrozen || isStale
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: layout == .list ? 7 : 9) {
            HStack(spacing: 7) {
                ThreadDeckMark(size: 15, monochromeColor: effectivelyOffline ? Color.white.opacity(0.45) : nil)

                if effectivelyOffline {
                    HStack(spacing: 4) {
                        Image(systemName: "wifi.slash")
                            .font(.system(size: 11, weight: .semibold))
                        Text(NSLocalizedString("status.offline", comment: ""))
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(1)
                } else {
                    Text(state.localizedSummary)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255, opacity: 0.78))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 4)

                if hiddenCount > 0 {
                    Text("+\(hiddenCount)")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255, opacity: 0.80))
                        .padding(.horizontal, 7)
                        .frame(height: 18)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.10))
                        )
                }
            }
            .frame(height: 18)

            if layout == .list {
                ThreadDeckListRows(
                    items: visibleItems,
                    rowHeight: 24,
                    offline: effectivelyOffline
                )
            } else {
                ThreadDeckTilesGrid(
                    items: visibleItems,
                    tileHeight: 45,
                    offline: effectivelyOffline
                )
            }
        }
        .padding(.top, layout == .list ? 11 : 12)
        .padding(.bottom, layout == .list ? 11 : 13)
        .padding(.horizontal, 14)
    }
}

/// Compact vertical list layout (Sidebar Mirror) for Lock Screen (rowHeight: 24, total <= 155pt)
/// and Expanded Dynamic Island (rowHeight: 22).
public struct ThreadDeckListRows: View {
    public let items: [AgentBoardAttributes.BoardItem]
    public let rowHeight: CGFloat
    public let offline: Bool

    public init(items: [AgentBoardAttributes.BoardItem], rowHeight: CGFloat = 24, offline: Bool = false) {
        self.items = items
        self.rowHeight = rowHeight
        self.offline = offline
    }

    public var body: some View {
        if items.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AgentBoardAttributes.Tone.done.color)
                Text(NSLocalizedString("board.empty", comment: ""))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.76))
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: max(32, rowHeight + 8))
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.06))
            )
        } else {
            VStack(spacing: rowHeight <= 22 ? 3.5 : 4) {
                ForEach(items) { item in
                    ThreadDeckListRowView(item: item, height: rowHeight, offline: offline)
                }
            }
        }
    }
}

public struct ThreadDeckListRowView: View {
    public let item: AgentBoardAttributes.BoardItem
    public let height: CGFloat
    public let offline: Bool

    public init(item: AgentBoardAttributes.BoardItem, height: CGFloat, offline: Bool = false) {
        self.item = item
        self.height = height
        self.offline = offline
    }

    private var accentColor: Color {
        offline ? Color(tdHex: 0x8E8E93) : item.tone.color
    }

    private var titleFontSize: CGFloat {
        height <= 22 ? 13.5 : 14.5
    }

    public var body: some View {
        Link(destination: item.destinationURL) {
            HStack(spacing: 7) {
                Image(systemName: offline ? "pause.circle.fill" : item.code.sfSymbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(accentColor)
                    .frame(width: 15, height: 15)

                Text(item.title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(offline ? 0.72 : 0.96))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // Never apply .fixedSize() to a container holding Text(.currentDate, format: .offset):
                // in iOS 26 Live Activities remote .offset text reports unbounded ideal width and overflows the row.
                trailingIndicator
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .background(rowBackground)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        (!offline && (item.tone == .alert || item.tone == .waiting))
                            ? accentColor.opacity(0.22)
                            : Color.white.opacity(0.06),
                        lineWidth: 0.5
                    )
            )
        }
    }

    @ViewBuilder
    private var rowBackground: some View {
        if offline || item.tone == .working || item.tone == .unknown {
            Color.white.opacity(0.055)
        } else {
            LinearGradient(
                stops: [
                    .init(color: item.tone.tileTint, location: 0.0),
                    .init(color: Color.white.opacity(0.045), location: 0.85),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    @ViewBuilder
    private var trailingIndicator: some View {
        if offline {
            Text(NSLocalizedString("status.offline_short", comment: ""))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(accentColor)
                .fixedSize()
        } else {
            switch item.tone {
            case .alert:
                statusBadge(text: item.code.localizedWord, tint: accentColor, fillOpacity: 0.22)
                    .fixedSize()
            case .done:
                statusBadge(text: item.code.localizedWord, tint: accentColor, fillOpacity: 0.20)
                    .fixedSize()
            case .waiting:
                HStack(spacing: 5) {
                    statusBadge(text: item.code.localizedWord, tint: accentColor, fillOpacity: 0.16)
                        .fixedSize()
                    boundedListOffsetTimer(fontSize: 12)
                }
            case .working, .unknown:
                boundedListOffsetTimer(fontSize: 12.5)
            }
        }
    }

    private func boundedListOffsetTimer(fontSize: CGFloat) -> some View {
        listOffsetTimer
            .font(.system(size: fontSize, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(accentColor)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.trailing)
            .frame(width: 52, alignment: .trailing)
    }

    private func statusBadge(text: String, tint: Color, fillOpacity: Double) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .frame(height: 17)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(fillOpacity))
            )
    }

    private var listOffsetTimer: some View {
        Text(
            .currentDate,
            format: .offset(
                to: item.sinceDate,
                allowedFields: [.day, .hour, .minute],
                maxFieldCount: 1,
                sign: .never
            )
        )
        .textVariant(.sizeDependent)
    }
}

public struct ThreadDeckTilesGrid: View {
    public let items: [AgentBoardAttributes.BoardItem]
    public let tileHeight: CGFloat
    public let offline: Bool

    public init(items: [AgentBoardAttributes.BoardItem], tileHeight: CGFloat, offline: Bool = false) {
        self.items = items
        self.tileHeight = tileHeight
        self.offline = offline
    }

    public var body: some View {
        if items.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AgentBoardAttributes.Tone.done.color)
                Text(NSLocalizedString("board.empty", comment: ""))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.76))
                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(height: tileHeight)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.white.opacity(0.06))
            )
        } else if items.count == 1 {
            ThreadDeckTileView(item: items[0], height: tileHeight, offline: offline)
        } else {
            let firstRow = Array(items.prefix(2))
            let secondRow = Array(items.dropFirst(2).prefix(2))
            VStack(spacing: 6) {
                tileRow(firstRow)
                if !secondRow.isEmpty {
                    tileRow(secondRow)
                }
            }
        }
    }

    @ViewBuilder
    private func tileRow(_ rowItems: [AgentBoardAttributes.BoardItem]) -> some View {
        HStack(spacing: 6) {
            ForEach(rowItems) { item in
                ThreadDeckTileView(item: item, height: tileHeight, offline: offline)
            }
            if rowItems.count == 1 {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: tileHeight)
            }
        }
    }
}

public struct ThreadDeckTileView: View {
    public let item: AgentBoardAttributes.BoardItem
    public let height: CGFloat
    public let offline: Bool

    public init(item: AgentBoardAttributes.BoardItem, height: CGFloat, offline: Bool = false) {
        self.item = item
        self.height = height
        self.offline = offline
    }

    private var accentColor: Color {
        offline ? Color(tdHex: 0x8E8E93) : item.tone.color
    }

    public var body: some View {
        Link(destination: item.destinationURL) {
            ZStack(alignment: .leading) {
                tileBackground

                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(accentColor)
                    .frame(width: 3)
                    .padding(.leading, 6)
                    .padding(.vertical, 8)

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(offline ? 0.72 : 0.96))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    HStack(spacing: 4) {
                        Image(systemName: offline ? "pause.circle.fill" : item.code.sfSymbol)
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 12, height: 12)

                        subtitleView
                            .font(.system(size: 13, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .foregroundStyle(accentColor)
                }
                .padding(.leading, 15)
                .padding(.trailing, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
            )
        }
    }

    @ViewBuilder
    private var tileBackground: some View {
        if offline || item.tone == .working || item.tone == .unknown {
            Color.white.opacity(0.07)
        } else {
            LinearGradient(
                stops: [
                    .init(color: item.tone.tileTint, location: 0.0),
                    .init(color: Color.white.opacity(0.05), location: 0.78),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    @ViewBuilder
    private var subtitleView: some View {
        if offline {
            Text(NSLocalizedString("status.offline", comment: ""))
        } else {
            switch item.tone {
            case .working, .unknown:
                offsetTimerView
            case .waiting:
                HStack(spacing: 3) {
                    Text("\(item.code.localizedWord) ·")
                        .fixedSize()
                    offsetTimerView
                }
            case .alert:
                Text(item.code.localizedWord)
            case .done:
                Text(item.code.localizedWord)
            }
        }
    }

    private var offsetTimerView: some View {
        Text(
            .currentDate,
            format: .offset(
                to: item.sinceDate,
                allowedFields: [.day, .hour, .minute],
                maxFieldCount: 1,
                sign: .never
            )
        )
        .textVariant(.sizeDependent)
    }
}

public struct ThreadDeckCountersPillView: View {
    public let counts: AgentBoardAttributes.Counts

    public init(counts: AgentBoardAttributes.Counts) {
        self.counts = counts
    }

    private struct CounterEntry: Identifiable {
        let id: AgentBoardAttributes.Tone
        let value: Int
    }

    private var entries: [CounterEntry] {
        [
            CounterEntry(id: .alert, value: counts.alert),
            CounterEntry(id: .waiting, value: counts.waiting),
            CounterEntry(id: .done, value: counts.done),
            CounterEntry(id: .working, value: counts.working),
        ].filter { $0.value > 0 }
    }

    public var body: some View {
        HStack(spacing: 7) {
            ForEach(entries) { entry in
                HStack(spacing: 3) {
                    Circle()
                        .fill(entry.id.color)
                        .frame(width: 6, height: 6)
                    Text("\(entry.value)")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.86))
                }
            }
        }
    }
}
