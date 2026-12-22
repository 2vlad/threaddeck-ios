import SwiftUI

struct DashboardView: View {
    @ObservedObject var manager: ThreadDeckManager
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var filter: ThreadFilter = .all
    @State private var showSettings = false

    private var selectedThread: RelayThreadDetail? {
        guard let id = manager.selectedThreadId else { return nil }
        return manager.threads.first { $0.id == id }
    }

    private var filteredThreads: [RelayThreadDetail] {
        manager.threads.filter { filter.matches($0.tone) }
    }

    private var showHostInRows: Bool {
        manager.channels.count >= 2
    }

    private var isUnpairedEmpty: Bool {
        manager.channels.isEmpty && manager.threads.isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DeckTheme.canvas
                    .ignoresSafeArea()

                GeometryReader { geo in
                    let layout = DeckLayout.resolve(
                        width: geo.size.width,
                        horizontalSizeClass: horizontalSizeClass,
                        dynamicTypeSize: dynamicTypeSize
                    )

                    if isUnpairedEmpty {
                        ScrollView {
                            VStack {
                                Spacer(minLength: 32)
                                EmptyDeckCard(manager: manager)
                                Spacer(minLength: 32)
                            }
                            .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - 32))
                            .padding(.horizontal, DeckTheme.pagePadding)
                        }
                        .refreshable {
                            await manager.refreshBoard(silent: false)
                        }
                    } else {
                        switch layout {
                        case .single:
                            singleColumnBody
                        case .stacked:
                            stackedBody
                        case .sideBySide:
                            sideBySideBody
                        }
                    }
                }
            }
            .navigationTitle("ThreadDeck")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        Task { await manager.refreshBoard(silent: false) }
                    }
                    .disabled(manager.isBusy)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") {
                        showSettings = true
                    }
                    Button("Pair Machine", systemImage: "plus") {
                        manager.showPairSheet = true
                    }
                }
            }
            .onChange(of: manager.threads) { _, newThreads in
                if filter != .all && filter.count(in: newThreads) == 0 {
                    filter = .all
                }
            }
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--settings-sheet") {
                    showSettings = true
                }
            }
            .sheet(isPresented: $manager.showPairSheet) {
                PairSheetView(manager: manager)
                    .presentationSizing(.form)
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheet(manager: manager)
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
        }
        .overlay(alignment: .bottom) {
            if let toast = manager.toast {
                FloatingToastView(toast: toast) {
                    manager.dismissToast()
                }
                .frame(maxWidth: 420)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var singleColumnBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DeckTheme.sectionSpacing) {
                if !manager.threads.isEmpty {
                    FilterBar(threads: manager.threads, selection: $filter)
                }

                LiveActivityPanel(manager: manager)

                ThreadsPanel(
                    threads: filteredThreads,
                    totalCount: manager.threads.count,
                    showHost: showHostInRows,
                    onSelect: openThread
                )

                if !manager.channels.isEmpty {
                    MachinesPanel(channels: manager.channels) { channelId in
                        Task { await manager.unlinkChannel(channelId) }
                    }
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(DeckTheme.pagePadding)
        }
        .refreshable {
            await manager.refreshBoard(silent: false)
        }
    }

    private var stackedBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DeckTheme.sectionSpacing) {
                if !manager.threads.isEmpty {
                    FilterBar(threads: manager.threads, selection: $filter)
                }

                HStack(alignment: .top, spacing: DeckTheme.sectionSpacing) {
                    LiveActivityPanel(manager: manager)
                        .frame(width: DeckTheme.livePanelWidth)

                    if !manager.channels.isEmpty {
                        MachinesPanel(channels: manager.channels) { channelId in
                            Task { await manager.unlinkChannel(channelId) }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    } else {
                        Spacer(minLength: 0)
                    }
                }

                ThreadsPanel(
                    threads: filteredThreads,
                    totalCount: manager.threads.count,
                    showHost: showHostInRows,
                    onSelect: openThread
                )
            }
            .padding(DeckTheme.pagePadding)
        }
        .refreshable {
            await manager.refreshBoard(silent: false)
        }
    }

    private var sideBySideBody: some View {
        HStack(alignment: .top, spacing: DeckTheme.sectionSpacing) {
            ScrollView {
                VStack(alignment: .leading, spacing: DeckTheme.sectionSpacing) {
                    LiveActivityPanel(manager: manager)

                    if !manager.channels.isEmpty {
                        MachinesPanel(channels: manager.channels) { channelId in
                            Task { await manager.unlinkChannel(channelId) }
                        }
                    }
                }
                .padding(.bottom, DeckTheme.pagePadding)
            }
            .frame(width: DeckTheme.livePanelWidth)

            VStack(alignment: .leading, spacing: 10) {
                if !manager.threads.isEmpty {
                    FilterBar(threads: manager.threads, selection: $filter)
                }

                ScrollView {
                    ThreadsPanel(
                        threads: filteredThreads,
                        totalCount: manager.threads.count,
                        showHost: showHostInRows,
                        onSelect: openThread
                    )
                    .padding(.bottom, DeckTheme.pagePadding)
                }
                .refreshable {
                    await manager.refreshBoard(silent: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, DeckTheme.pagePadding)
        .padding(.top, 8)
    }

    private func openThread(_ thread: RelayThreadDetail) {
        if let url = thread.externalURL {
            openURL(url)
        } else {
            manager.selectedThreadId = thread.id
        }
    }
}

struct FloatingToastView: View {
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
        case .info: return DeckTheme.accent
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
        .presentationSizing(.form)
        .presentationDetents([.medium])
    }
}
