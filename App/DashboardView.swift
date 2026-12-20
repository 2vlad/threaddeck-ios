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
                if let banner = manager.statusBanner {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(AgentBoardAttributes.Tone.done.color)
                            Text(banner)
                                .font(.subheadline)
                        }
                    }
                }

                if let err = manager.errorMessage {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(AgentBoardAttributes.Tone.alert.color)
                            Text(err)
                                .font(.subheadline)
                                .foregroundStyle(AgentBoardAttributes.Tone.alert.color)
                        }
                    }
                }

                if let state = manager.contentState, !state.items.isEmpty {
                    Section {
                        ThreadDeckLockScreenCard(state: state, isStale: false)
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
                    } header: {
                        Text(manager.isLocalDemoRunning ? "Lock Screen Preview (Demo)" : "Lock Screen Preview")
                    }
                }

                if manager.threads.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                ThreadDeckMark(size: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(manager.channels.isEmpty ? "No machines paired yet" : "All threads idle")
                                        .font(.headline)
                                    Text(
                                        manager.channels.isEmpty
                                            ? "Pair a workstation or start Local Demo Mode to preview Lock Screen and Dynamic Island Live Activities."
                                            : "Active coding threads will appear automatically here and on your Lock Screen."
                                    )
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                }
                            }

                            HStack(spacing: 10) {
                                Button {
                                    manager.showPairSheet = true
                                } label: {
                                    Label("Pair Machine", systemImage: "qrcode.viewfinder")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)

                                Button {
                                    Task { await manager.startLocalDemo() }
                                } label: {
                                    Label("Demo Mode", systemImage: "sparkles")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.top, 4)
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
                    Button {
                        Task { await manager.startLocalDemo() }
                    } label: {
                        Label("Start Local Demo Live Activity", systemImage: "play.circle.fill")
                    }

                    if manager.channels.isEmpty {
                        Button {
                            Task { await manager.triggerRemoteDemoPush() }
                        } label: {
                            Label("Test Remote Push (APNs)", systemImage: "paperplane.circle")
                        }
                        .disabled(manager.isBusy || manager.pushToStartToken == nil)
                    }

                    if manager.activeActivityId != nil || manager.isLocalDemoRunning {
                        Button(role: .destructive) {
                            Task { await manager.endAllLiveActivities() }
                        } label: {
                            Label("Dismiss Live Activity", systemImage: "xmark.circle")
                        }
                    }
                } header: {
                    Text("Live Activity & Demo")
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
                            Task { await manager.pushTokenSnapshotToRelay() }
                        }

                        Button("Reset Device & Disconnect All", role: .destructive) {
                            showResetConfirm = true
                        }
                    }
                }
            }
            .navigationTitle("ThreadDeck")
            .refreshable {
                await manager.refreshBoard()
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await manager.refreshBoard() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(manager.isBusy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        manager.showPairSheet = true
                    } label: {
                        Image(systemName: "qrcode.viewfinder")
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
    }

    private func tokenTail(_ token: String?) -> String {
        guard let token, !token.isEmpty else { return "pending" }
        return "…\(token.suffix(8))"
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
