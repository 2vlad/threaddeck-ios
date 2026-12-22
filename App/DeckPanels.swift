import SwiftUI

struct FilterBar: View {
    let threads: [RelayThreadDetail]
    @Binding var selection: ThreadFilter

    private var visibleFilters: [ThreadFilter] {
        ThreadFilter.allCases.filter { filter in
            filter == .all || filter.count(in: threads) > 0
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(visibleFilters) { filter in
                    let count = filter.count(in: threads)
                    let isSelected = selection == filter
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            selection = filter
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if let dot = filter.dotColor {
                                Circle()
                                    .fill(dot)
                                    .frame(width: 7, height: 7)
                            }
                            Text(filter.localizedTitle)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DeckTheme.textPrimary)
                                .lineLimit(1)
                            Text("\(count)")
                                .font(.system(size: 13, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? DeckTheme.textPrimary : DeckTheme.textSecondary)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(
                            Capsule(style: .continuous)
                                .fill(chipFill(for: filter, selected: isSelected))
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(chipStroke(for: filter, selected: isSelected), lineWidth: 0.5)
                        )
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func chipFill(for filter: ThreadFilter, selected: Bool) -> Color {
        guard selected else { return Color.white.opacity(0.06) }
        if let dot = filter.dotColor {
            return dot.opacity(0.22)
        }
        return Color.white.opacity(0.16)
    }

    private func chipStroke(for filter: ThreadFilter, selected: Bool) -> Color {
        guard selected else { return Color.white.opacity(0.08) }
        if let dot = filter.dotColor {
            return dot.opacity(0.55)
        }
        return Color.white.opacity(0.24)
    }
}

struct LiveActivityPanel: View {
    @ObservedObject var manager: ThreadDeckManager

    private var previewState: AgentBoardAttributes.ContentState {
        if let existing = manager.contentState {
            return existing
        }
        return AgentBoardAttributes.ContentState(layout: manager.layoutStyle)
    }

    private var hasActiveCard: Bool {
        manager.activeActivityId != nil || manager.isLocalDemoRunning
    }

    private var statusBadge: (label: String, color: Color) {
        if !manager.areActivitiesEnabled {
            return ("Disabled in iOS Settings", AgentBoardAttributes.Tone.alert.color)
        }
        if manager.activePushToken != nil && !manager.isLocalDemoRunning {
            return ("Live", AgentBoardAttributes.Tone.done.color)
        }
        if manager.isLocalDemoRunning && manager.activeActivityId != nil {
            return ("Demo", AgentBoardAttributes.Tone.waiting.color)
        }
        if manager.activeActivityId != nil {
            return ("Active", AgentBoardAttributes.Tone.done.color)
        }
        return ("Off", DeckTheme.textSecondary)
    }

    private var primaryButtonTitle: String {
        if manager.channels.isEmpty {
            return hasActiveCard ? "Refresh" : "Demo"
        }
        return hasActiveCard ? "Refresh" : "Start"
    }

    private var isPrimaryLoading: Bool {
        manager.pendingAction == .startLive || manager.pendingAction == .localDemo
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Lock Screen")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(DeckTheme.textSecondary)
                Spacer(minLength: 8)
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusBadge.color)
                        .frame(width: 6.5, height: 6.5)
                    Text(statusBadge.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(statusBadge.color)
                        .lineLimit(1)
                }
            }
            .frame(height: 20)

            ThreadDeckLockScreenCard(state: previewState, isStale: false, layout: manager.layoutStyle)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
                )

            HStack(spacing: 8) {
                Picker(NSLocalizedString("layout.style", comment: ""), selection: $manager.layoutStyle) {
                    ForEach(BoardLayoutStyle.allCases, id: \.self) { style in
                        Text(style.localizedTitle).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 148)

                Spacer(minLength: 4)

                Button {
                    Task {
                        if manager.channels.isEmpty {
                            await manager.startLocalDemo()
                        } else {
                            await manager.startOrRefreshPairedLiveActivity(forceRestart: true)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if isPrimaryLoading {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: hasActiveCard ? "arrow.clockwise" : "play.fill")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        Text(primaryButtonTitle)
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .frame(width: 112, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(DeckTheme.accent)
                    )
                }
                .buttonStyle(.plain)
                .disabled(manager.isBusy)

                if hasActiveCard {
                    Button(role: .destructive) {
                        Task { await manager.endAllLiveActivities() }
                    } label: {
                        Group {
                            if manager.pendingAction == .dismiss {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(AgentBoardAttributes.Tone.alert.color)
                            } else {
                                Image(systemName: "xmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(AgentBoardAttributes.Tone.alert.color)
                            }
                        }
                        .frame(width: 36, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(AgentBoardAttributes.Tone.alert.color.opacity(0.14))
                        )
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss Live Activity")
                }
            }
            .frame(height: 44)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: DeckTheme.panelRadius, style: .continuous)
                .fill(DeckTheme.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DeckTheme.panelRadius, style: .continuous)
                .strokeBorder(DeckTheme.panelStroke, lineWidth: 0.5)
        )
    }
}

struct ThreadRowView: View {
    let thread: RelayThreadDetail
    let showHost: Bool
    @ScaledMetric(relativeTo: .caption) private var timerWidth: CGFloat = 72

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(thread.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(DeckTheme.textPrimary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    Image(systemName: thread.code.sfSymbol)
                        .frame(width: 14)
                    Text(thread.code.localizedWord)
                        .lineLimit(1)
                        .layoutPriority(1)
                    if let detail = thread.detail, !detail.isEmpty {
                        Text("· \(detail)")
                            .foregroundStyle(DeckTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if showHost {
                        Text(thread.hostLabel)
                            .font(.caption2)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(DeckTheme.textSecondary)
                            .frame(maxWidth: 96, alignment: .trailing)
                    }
                    // Keep .offset timer in a bounded slot without fixedSize on iOS 26/27.
                    Text(
                        .currentDate,
                        format: .offset(
                            to: thread.sinceDate,
                            allowedFields: [.day, .hour, .minute],
                            maxFieldCount: 1,
                            sign: .never
                        )
                    )
                    .textVariant(.sizeDependent)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(DeckTheme.textSecondary)
                    .multilineTextAlignment(.trailing)
                    .frame(width: timerWidth, alignment: .trailing)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(thread.tone.color)
            }

            if thread.externalURL != nil {
                Image(systemName: "arrow.up.right")
                    .font(.caption)
                    .foregroundStyle(DeckTheme.textTertiary)
            }
        }
        .padding(.leading, 23)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(thread.tone.color)
                .frame(width: 3)
                .padding(.vertical, 12)
                .padding(.leading, 10)
        }
        .contentShape(Rectangle())
    }
}

struct ThreadsPanel: View {
    let threads: [RelayThreadDetail]
    let totalCount: Int
    let showHost: Bool
    let onSelect: (RelayThreadDetail) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Active Threads (\(totalCount))")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(DeckTheme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            if threads.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AgentBoardAttributes.Tone.done.color)
                    Text(NSLocalizedString("board.empty", comment: ""))
                        .font(.subheadline)
                        .foregroundStyle(DeckTheme.textSecondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 18)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(threads.enumerated()), id: \.element.id) { idx, thread in
                        Button {
                            onSelect(thread)
                        } label: {
                            ThreadRowView(thread: thread, showHost: showHost)
                        }
                        .buttonStyle(.plain)

                        if idx < threads.count - 1 {
                            Rectangle()
                                .fill(DeckTheme.divider)
                                .frame(height: 0.5)
                                .padding(.leading, 23)
                        }
                    }
                }
                .padding(.bottom, 4)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: DeckTheme.panelRadius, style: .continuous)
                .fill(DeckTheme.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DeckTheme.panelRadius, style: .continuous)
                .strokeBorder(DeckTheme.panelStroke, lineWidth: 0.5)
        )
    }
}

struct MachinesPanel: View {
    let channels: [PairedChannelSummary]
    let onUnlink: (String) -> Void

    @State private var pendingUnlink: PairedChannelSummary? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Connected Machines")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(DeckTheme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 6)

            ForEach(Array(channels.enumerated()), id: \.element.id) { idx, ch in
                HStack(spacing: 10) {
                    Circle()
                        .fill(ch.offline ? Color.gray : AgentBoardAttributes.Tone.done.color)
                        .frame(width: 7, height: 7)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(ch.hostLabel)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DeckTheme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if ch.masked {
                                Text("masked")
                                    .font(.caption2)
                                    .foregroundStyle(DeckTheme.textSecondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.white.opacity(0.12)))
                            }
                        }
                        Text(ch.offline ? NSLocalizedString("status.offline_short", comment: "") : "\(ch.threadCount) threads")
                            .font(.caption)
                            .foregroundStyle(DeckTheme.textSecondary)
                    }

                    Spacer(minLength: 6)

                    Button(role: .destructive) {
                        pendingUnlink = ch
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(AgentBoardAttributes.Tone.alert.color.opacity(0.88))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Disconnect \(ch.hostLabel)")
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .frame(minHeight: 44)

                if idx < channels.count - 1 {
                    Rectangle()
                        .fill(DeckTheme.divider)
                        .frame(height: 0.5)
                        .padding(.leading, 31)
                }
            }
        }
        .padding(.bottom, 6)
        .background(
            RoundedRectangle(cornerRadius: DeckTheme.panelRadius, style: .continuous)
                .fill(DeckTheme.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DeckTheme.panelRadius, style: .continuous)
                .strokeBorder(DeckTheme.panelStroke, lineWidth: 0.5)
        )
        .confirmationDialog(
            "Disconnect \(pendingUnlink?.hostLabel ?? "machine")?",
            isPresented: Binding(
                get: { pendingUnlink != nil },
                set: { if !$0 { pendingUnlink = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Disconnect", role: .destructive) {
                if let target = pendingUnlink {
                    pendingUnlink = nil
                    onUnlink(target.channelId)
                }
            }
            Button("Cancel", role: .cancel) {
                pendingUnlink = nil
            }
        }
    }
}

struct EmptyDeckCard: View {
    @ObservedObject var manager: ThreadDeckManager

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ThreadDeckMark(size: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text("No machines paired yet")
                        .font(.headline)
                        .foregroundStyle(DeckTheme.textPrimary)
                    Text("Connect via 1-tap link, 6-digit code, or QR — or start Demo Mode to preview Lock Screen and Dynamic Island.")
                        .font(.footnote)
                        .foregroundStyle(DeckTheme.textSecondary)
                }
            }

            HStack(spacing: 10) {
                DeckPillButton(
                    title: "Pair",
                    systemImage: "link.badge.plus",
                    isPrimary: true,
                    isLoading: manager.pendingAction == .pair
                ) {
                    manager.showPairSheet = true
                }

                DeckPillButton(
                    title: "Demo",
                    systemImage: "sparkles",
                    isPrimary: false,
                    isLoading: manager.pendingAction == .localDemo
                ) {
                    Task { await manager.startLocalDemo() }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: 480, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DeckTheme.panelRadius, style: .continuous)
                .fill(DeckTheme.panel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DeckTheme.panelRadius, style: .continuous)
                .strokeBorder(DeckTheme.panelStroke, lineWidth: 0.5)
        )
    }
}

private struct DeckPillButton: View {
    let title: String
    let systemImage: String
    let isPrimary: Bool
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if isLoading {
                    ProgressView()
                        .tint(isPrimary ? .white : DeckTheme.textPrimary)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(isPrimary ? Color.white : DeckTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(isPrimary ? DeckTheme.accent : Color.white.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(isPrimary ? Color.clear : Color.white.opacity(0.12), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }
}
