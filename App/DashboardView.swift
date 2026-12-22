import SwiftUI

struct DashboardView: View {
    @ObservedObject var manager: ThreadDeckManager
    @Environment(\.openURL) private var openURL
    @State private var showResetConfirm = false
    @State private var showSettings = false

    private var selectedThread: RelayThreadDetail? {
        guard let id = manager.selectedThreadId else { return nil }
        return manager.threads.first { $0.id == id }
    }

    var body: some View {
        NavigationStack {
            List {
                if let state = manager.contentState, !state.items.isEmpty {
                    Section {
                        ThreadDeckLockScreenCard(state: state, isStale: false, layout: manager.layoutStyle)
                            .background(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(Color(tdHex: 0x161619))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                            )
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)

                        Picker(NSLocalizedString("layout.style", comment: ""), selection: $manager.layoutStyle) {
                            ForEach(BoardLayoutStyle.allCases, id: \.self) { style in
                                Text(style.localizedTitle).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 6, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } header: {
                        Text(manager.isLocalDemoRunning ? "Lock Screen Preview (Demo)" : "Lock Screen Preview")
                    }
                }

                if manager.threads.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 11) {
                                ThreadDeckMark(size: 26)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(manager.channels.isEmpty ? "No machines paired yet" : "All threads idle")
                                        .font(.headline)
                                    Text(
                                        manager.channels.isEmpty
                                            ? "Connect via 1-tap link, 6-digit code, or QR — or start Demo Mode to preview Lock Screen and Dynamic Island."
                                            : "Active coding threads will appear automatically here and on your Lock Screen."
                                    )
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                }
                            }

                            HStack(spacing: 10) {
                                PillActionButton(
                                    title: "Pair",
                                    systemImage: "link.badge.plus",
                                    style: .primary,
                                    isLoading: manager.pendingAction == .pair
                                ) {
                                    manager.showPairSheet = true
                                }

                                PillActionButton(
                                    title: "Demo",
                                    systemImage: "sparkles",
                                    style: .secondary,
                                    isLoading: manager.pendingAction == .localDemo
                                ) {
                                    Task { await manager.startLocalDemo() }
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    }
                } else {
                    Section {
                        ForEach(manager.threads) { thread in
                            Button {
                                if let url = thread.externalURL {
                                    openURL(url)
                                } else {
                                    manager.selectedThreadId = thread.id
                                }
                            } label: {
                                ThreadRowView(thread: thread)
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text("Active Threads (\(manager.threads.count))")
                    }
                }

                if !manager.channels.isEmpty {
                    Section {
                        ForEach(manager.channels) { ch in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(ch.offline ? Color.gray : AgentBoardAttributes.Tone.done.color)
                                            .frame(width: 7, height: 7)
                                        Text(ch.hostLabel)
                                            .font(.subheadline.weight(.semibold))
                                        if ch.masked {
                                            Text("masked")
                                                .font(.caption2)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(Capsule().fill(Color.white.opacity(0.12)))
                                        }
                                    }
                                    Text(ch.offline ? "Host offline" : "\(ch.threadCount) active threads")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    Task { await manager.unlinkChannel(ch.channelId) }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    } header: {
                        Text("Connected Machines")
                    }
                }

                Section {
                    if manager.contentState?.items.isEmpty ?? true {
                        HStack {
                            Text(NSLocalizedString("layout.style", comment: ""))
                            Spacer()
                            Picker(NSLocalizedString("layout.style", comment: ""), selection: $manager.layoutStyle) {
                                ForEach(BoardLayoutStyle.allCases, id: \.self) { style in
                                    Text(style.localizedTitle).tag(style)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 180)
                        }
                    }

                    if !manager.channels.isEmpty {
                        Button {
                            Task { await manager.startOrRefreshPairedLiveActivity(forceRestart: true) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Color(tdHex: 0x0A84FF))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Start / Refresh Live Activity")
                                        .foregroundStyle(Color(tdHex: 0x0A84FF))
                                    Text(manager.activePushToken != nil ? "APNs live updates connected" : "Starts Lock Screen & Dynamic Island")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if manager.pendingAction == .startLive {
                                    ProgressView()
                                } else if manager.activeActivityId != nil && !manager.isLocalDemoRunning {
                                    Text(manager.activePushToken != nil ? "Live" : "Active")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AgentBoardAttributes.Tone.done.color)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(AgentBoardAttributes.Tone.done.color.opacity(0.16)))
                                }
                            }
                        }
                        .disabled(manager.isBusy)
                    } else {
                        Button {
                            Task { await manager.startLocalDemo() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Color(tdHex: 0x0A84FF))
                                Text("Start Local Demo Live Activity")
                                    .foregroundStyle(Color(tdHex: 0x0A84FF))
                                Spacer()
                                if manager.pendingAction == .localDemo {
                                    ProgressView()
                                } else if manager.isLocalDemoRunning && manager.activeActivityId != nil {
                                    Text("Active")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AgentBoardAttributes.Tone.done.color)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(AgentBoardAttributes.Tone.done.color.opacity(0.16)))
                                }
                            }
                        }

                        Button {
                            Task { await manager.triggerRemoteDemoPush() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "paperplane.circle")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Color(tdHex: 0x0A84FF))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Test Remote Push (APNs)")
                                        .foregroundStyle(Color(tdHex: 0x0A84FF))
                                    Text(manager.pushToStartToken != nil ? "Push-to-Start token ready" : "Waiting for iOS push token")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if manager.pendingAction == .remotePush {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(manager.isBusy)
                    }

                    if manager.activeActivityId != nil || manager.isLocalDemoRunning {
                        Button(role: .destructive) {
                            Task { await manager.endAllLiveActivities() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "xmark.circle")
                                    .font(.system(size: 18))
                                    .foregroundStyle(AgentBoardAttributes.Tone.alert.color)
                                Text("Dismiss Live Activity")
                                    .foregroundStyle(AgentBoardAttributes.Tone.alert.color)
                                Spacer()
                                if manager.pendingAction == .dismiss {
                                    ProgressView()
                                }
                            }
                        }
                    }
                } header: {
                    Text(manager.channels.isEmpty ? "Live Activity & Demo" : "Live Activity")
                }

                Section {
                    DisclosureGroup("Status & Settings", isExpanded: $showSettings) {
                        LabeledContent("Live Activities", value: manager.areActivitiesEnabled ? "On" : "Off")
                        LabeledContent("Frequent Updates", value: manager.frequentPushesEnabled ? "On" : "Off")
                        LabeledContent("APNs Environment", value: manager.apnsEnvironment)
                        LabeledContent("Push-to-Start Token", value: tokenTail(manager.pushToStartToken))
                        LabeledContent("Activity Push Token", value: tokenTail(manager.activePushToken))

                        TextField("Relay URL", text: $manager.relayBaseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .font(.footnote.monospaced())

                        Button("Sync Tokens Now") {
                            Task {
                                await manager.pushTokenSnapshotToRelay()
                                manager.showToast(.info, title: "Tokens synced to relay")
                            }
                        }

                        Button("Reset Device & Disconnect All", role: .destructive) {
                            showResetConfirm = true
                        }
                    }
                }
            }
            .navigationTitle("ThreadDeck")
            .refreshable {
                await manager.refreshBoard(silent: false)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await manager.refreshBoard(silent: false) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(manager.isBusy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        manager.showPairSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $manager.showPairSheet) {
                PairSheetView(manager: manager)
            }
            .sheet(
                isPresented: Binding(
                    get: { selectedThread != nil },
                    set: { if !$0 { manager.selectedThreadId = nil } }
                )
            ) {
                if let thread = selectedThread {
                    ThreadDetailSheet(thread: thread)
                }
            }
            .confirmationDialog(
                "Disconnect all paired machines and wipe this device from the relay?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Reset Device", role: .destructive) {
                    Task { await manager.resetDevice() }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = manager.toast {
                FloatingToastView(toast: toast) {
                    manager.dismissToast()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func tokenTail(_ token: String?) -> String {
        guard let token, !token.isEmpty else { return "pending" }
        return "…\(token.suffix(8))"
    }
}

private struct PillActionButton: View {
    enum Style {
        case primary
        case secondary
    }

    let title: String
    let systemImage: String
    let style: Style
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if isLoading {
                    ProgressView()
                        .tint(style == .primary ? .white : Color.white.opacity(0.9))
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(style == .primary ? Color.white : Color.white.opacity(0.94))
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(style == .primary ? Color(tdHex: 0x0A84FF) : Color.white.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(
                        style == .primary ? Color.clear : Color.white.opacity(0.12),
                        lineWidth: 0.5
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

private struct FloatingToastView: View {
    let toast: ToastNotice
    let onDismiss: () -> Void

    private var iconName: String {
        switch toast.kind {
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private var tintColor: Color {
        switch toast.kind {
        case .success: return AgentBoardAttributes.Tone.done.color
        case .error: return AgentBoardAttributes.Tone.alert.color
        case .info: return Color(tdHex: 0x0A84FF)
        }
    }

    var body: some View {
        Button(action: onDismiss) {
            HStack(spacing: 11) {
                Image(systemName: iconName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tintColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(toast.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let sub = toast.subtitle, !sub.isEmpty {
                        Text(sub)
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.76))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(tdHex: 0x1E212B, opacity: 0.96))
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(tintColor.opacity(0.45), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct ThreadRowView: View {
    let thread: RelayThreadDetail

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(thread.tone.color)
                .frame(width: 4, height: 36)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(thread.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Text(thread.hostLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Image(systemName: thread.code.sfSymbol)
                        .font(.caption.weight(.semibold))
                    Text(thread.code.localizedWord)
                        .font(.caption.weight(.medium))
                    if let detail = thread.detail, !detail.isEmpty {
                        Text("· \(detail)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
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
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .foregroundStyle(thread.tone.color)
            }

            if thread.externalURL != nil {
                Image(systemName: "arrow.up.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct ThreadDetailSheet: View {
    let thread: RelayThreadDetail
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Title", value: thread.title)
                    LabeledContent("Status", value: thread.code.localizedWord)
                    LabeledContent("Machine", value: thread.hostLabel)
                    if let detail = thread.detail, !detail.isEmpty {
                        LabeledContent("Detail", value: detail)
                    }
                }
                if let url = thread.externalURL {
                    Section {
                        Button {
                            openURL(url)
                        } label: {
                            Label("Open Thread in Browser", systemImage: "safari")
                        }
                    }
                }
            }
            .navigationTitle("Thread Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
