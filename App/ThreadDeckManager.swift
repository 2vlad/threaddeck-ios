import ActivityKit
import Foundation
import SwiftUI
import UIKit

struct ToastNotice: Identifiable, Equatable {
    enum Kind {
        case success
        case error
        case info
    }

    let id = UUID()
    let kind: Kind
    let title: String
    let subtitle: String?
}

enum PendingAction: Equatable {
    case startLive
    case localDemo
    case remotePush
    case dismiss
    case pair
    case refresh
}

@MainActor
final class ThreadDeckManager: ObservableObject {
    private static let relayUrlKey = "threaddeck.relayBaseURL"
    private static let tokenSeqKey = "threaddeck.tokenSeq"
    private static let keychainSecretAccount = "deviceSecret"
    private static let keychainDeviceIdAccount = "deviceId"

    @Published var relayBaseURL: String {
        didSet {
            UserDefaults.standard.set(relayBaseURL, forKey: Self.relayUrlKey)
        }
    }

    @Published var layoutStyle: BoardLayoutStyle {
        didSet {
            guard oldValue != layoutStyle else { return }
            LayoutPreferenceStore.save(layoutStyle)
            if var current = contentState {
                current.layout = layoutStyle
                contentState = current
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task {
                await applyLayoutStyleToLiveActivities()
                await pushTokenSnapshotToRelay()
            }
        }
    }

    @Published private(set) var deviceId: String = ""
    @Published private(set) var isRegistered: Bool = false
    @Published private(set) var areActivitiesEnabled: Bool = false
    @Published private(set) var frequentPushesEnabled: Bool = false
    @Published private(set) var pushToStartToken: String? = nil
    @Published private(set) var activeActivityId: String? = nil
    @Published private(set) var activePushToken: String? = nil
    @Published private(set) var channels: [PairedChannelSummary] = []
    @Published private(set) var threads: [RelayThreadDetail] = []
    @Published private(set) var contentState: AgentBoardAttributes.ContentState? = nil
    @Published private(set) var isLocalDemoRunning: Bool = false
    @Published private(set) var isBusy: Bool = false
    @Published private(set) var pendingAction: PendingAction? = nil
    @Published private(set) var toast: ToastNotice? = nil
    @Published private(set) var errorMessage: String? = nil
    @Published var selectedThreadId: String? = nil
    @Published var showPairSheet: Bool = false

    private let client = RelayClient()
    private var deviceSecret: String? = nil
    private var activityTokens: [String: (token: String, startedAt: Int)] = [:]
    private var observedActivityIds = Set<String>()
    private var tokenSeq: Int = 0
    private var started = false
    private var toastDismissTask: Task<Void, Never>? = nil

    var apnsEnvironment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    init() {
        let savedUrl = UserDefaults.standard.string(forKey: Self.relayUrlKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.relayBaseURL = (savedUrl?.isEmpty == false ? savedUrl! : RelayClient.defaultBaseURL)
        self.layoutStyle = LayoutPreferenceStore.load()
        self.tokenSeq = UserDefaults.standard.integer(forKey: Self.tokenSeqKey)
        self.deviceSecret = KeychainStore.load(account: Self.keychainSecretAccount)
        self.deviceId = KeychainStore.load(account: Self.keychainDeviceIdAccount) ?? ""
        self.isRegistered = (self.deviceSecret?.isEmpty == false)
        refreshAuthorizationState()
    }

    /// Re-renders all currently active Live Activities immediately when the user switches Tiles <-> List.
    func applyLayoutStyleToLiveActivities() async {
        let liveOnes = Activity<AgentBoardAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
        for act in liveOnes {
            var next = act.content.state
            next.layout = layoutStyle
            let staleDate = act.content.staleDate ?? Date().addingTimeInterval(3600)
            await act.update(ActivityContent(state: next, staleDate: staleDate))
        }
    }

    func showToast(_ kind: ToastNotice.Kind, title: String, subtitle: String? = nil) {
        let notice = ToastNotice(kind: kind, title: title, subtitle: subtitle)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
            self.toast = notice
        }
        let gen = UINotificationFeedbackGenerator()
        switch kind {
        case .success: gen.notificationOccurred(.success)
        case .error: gen.notificationOccurred(.error)
        case .info: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        toastDismissTask?.cancel()
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.toast?.id == notice.id {
                withAnimation(.easeOut(duration: 0.25)) {
                    self.toast = nil
                }
            }
        }
    }

    func dismissToast() {
        toastDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            self.toast = nil
        }
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        refreshAuthorizationState()

        if let syncData = Activity<AgentBoardAttributes>.pushToStartToken {
            self.pushToStartToken = Self.hexString(syncData)
        }

        Task {
            await deduplicateAndObserveActivities()
            await ensureRegistered()
            await pushTokenSnapshotToRelay()
            await refreshBoard(silent: true)
        }

        Task { [weak self] in
            for await tokenData in Activity<AgentBoardAttributes>.pushToStartTokenUpdates {
                guard let self else { break }
                let hex = Self.hexString(tokenData)
                if self.pushToStartToken != hex {
                    self.pushToStartToken = hex
                    await self.pushTokenSnapshotToRelay()
                }
            }
        }

        Task { [weak self] in
            for await activity in Activity<AgentBoardAttributes>.activityUpdates {
                guard let self else { break }
                await self.deduplicateAndObserveActivities()
                self.observeSingleActivity(activity)
            }
        }
    }

    func refreshAuthorizationState() {
        let info = ActivityAuthorizationInfo()
        areActivitiesEnabled = info.areActivitiesEnabled
        frequentPushesEnabled = info.frequentPushesEnabled
        if pushToStartToken == nil, let syncData = Activity<AgentBoardAttributes>.pushToStartToken {
            pushToStartToken = Self.hexString(syncData)
        }
    }

    func handleIncomingURL(_ url: URL) {
        let scheme = url.scheme?.lowercased() ?? ""

        // Support both `threaddeck://pair?secret=...` and `https://relay.vladisdoing.uk/pair?secret=...`
        if scheme == "threaddeck" || scheme == "https" || scheme == "http" {
            let host = url.host?.lowercased() ?? ""
            let path = url.path.lowercased()
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)

            if (scheme == "threaddeck" && host == "pair") || path == "/pair" {
                if let secret = comps?.queryItems?.first(where: { $0.name == "secret" })?.value, !secret.isEmpty {
                    Task { await claimPairing(pairSecret: secret, pairCode: nil) }
                    return
                }
                if let code = comps?.queryItems?.first(where: { $0.name == "code" })?.value, !code.isEmpty {
                    Task { await claimPairing(pairSecret: nil, pairCode: code) }
                    return
                }
                showPairSheet = true
                return
            }

            if scheme == "threaddeck" && host == "thread" {
                let tid = url.pathComponents.dropFirst().first ?? ""
                if !tid.isEmpty {
                    selectedThreadId = tid
                    Task { await refreshBoard(silent: true) }
                }
                return
            }

            if scheme == "threaddeck" && host == "board" {
                Task { await refreshBoard(silent: true) }
                return
            }

            // Forward external thread links tapped from Lock Screen / Dynamic Island tiles to iOS (Universal Link / Safari).
            if scheme == "https" || scheme == "http" {
                UIApplication.shared.open(url)
            }
        }
    }

    func ensureRegistered() async {
        if let s = deviceSecret, !s.isEmpty {
            isRegistered = true
            return
        }
        do {
            let res = try await client.registerDevice(baseURL: relayBaseURL)
            self.deviceId = res.deviceId
            self.deviceSecret = res.deviceSecret
            self.isRegistered = true
            KeychainStore.save(res.deviceId, account: Self.keychainDeviceIdAccount)
            KeychainStore.save(res.deviceSecret, account: Self.keychainSecretAccount)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshBoard(silent: Bool = false) async {
        refreshAuthorizationState()
        await ensureRegistered()
        guard let secret = deviceSecret else { return }

        if !silent {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            pendingAction = .refresh
        }
        isBusy = true
        defer {
            isBusy = false
            if pendingAction == .refresh { pendingAction = nil }
        }
        do {
            let board = try await client.fetchBoard(baseURL: relayBaseURL, deviceSecret: secret)
            self.channels = board.channels
            self.errorMessage = nil
            if !board.channels.isEmpty {
                self.isLocalDemoRunning = false
                self.threads = board.threads
                var stamped = board.contentState
                if stamped?.layout == nil {
                    stamped?.layout = layoutStyle
                }
                self.contentState = stamped
                if let state = stamped, !state.items.isEmpty {
                    await ensurePairedLiveActivity(state: state, showFeedback: false)
                }
            } else if !self.isLocalDemoRunning {
                self.threads = board.threads
                var stamped = board.contentState
                if stamped?.layout == nil {
                    stamped?.layout = layoutStyle
                }
                self.contentState = stamped
            }
            if !silent {
                showToast(.info, title: "Board synced", subtitle: board.channels.isEmpty ? "No machines paired yet" : "\(board.threads.count) active threads")
            }
        } catch RelayClientError.httpError(let status, _) where status == 401 {
            clearLocalCredentials()
            await ensureRegistered()
            await pushTokenSnapshotToRelay()
        } catch {
            errorMessage = error.localizedDescription
            if !silent {
                showToast(.error, title: "Sync failed", subtitle: error.localizedDescription)
            }
        }
    }

    @discardableResult
    func claimPairing(pairSecret: String?, pairCode: String?) async -> Bool {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        await ensureRegistered()
        guard let secret = deviceSecret else {
            showToast(.error, title: "Device not registered", subtitle: errorMessage)
            return false
        }

        isBusy = true
        pendingAction = .pair
        defer {
            isBusy = false
            if pendingAction == .pair { pendingAction = nil }
        }
        do {
            let res = try await client.claimPair(
                baseURL: relayBaseURL,
                deviceSecret: secret,
                pairSecret: pairSecret,
                pairCode: pairCode
            )
            errorMessage = nil
            isLocalDemoRunning = false
            showPairSheet = false
            showToast(.success, title: "Connected: \(res.hostLabel)", subtitle: "Live threads will appear automatically")
            await pushTokenSnapshotToRelay()
            await refreshBoard(silent: true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            showToast(.error, title: "Pairing failed", subtitle: error.localizedDescription)
            return false
        }
    }

    @discardableResult
    func parseAndClaimInput(_ raw: String) async -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast(.error, title: "Nothing to pair", subtitle: "Enter a 6-digit code or pairing link")
            return false
        }

        // Check for URLs (`threaddeck://pair?...` or `https://relay.../pair?secret=...&code=...`)
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           scheme == "threaddeck" || scheme == "https" || scheme == "http" {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            if let secret = comps?.queryItems?.first(where: { $0.name == "secret" })?.value, !secret.isEmpty {
                return await claimPairing(pairSecret: secret, pairCode: nil)
            }
            if let code = comps?.queryItems?.first(where: { $0.name == "code" })?.value, !code.isEmpty {
                return await claimPairing(pairSecret: nil, pairCode: code)
            }
        }

        // Check for 6-digit code (with optional spaces or hyphens like `123 456`)
        let compact = trimmed.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "")
        let digits = compact.filter(\.isNumber)
        if digits.count == 6 && digits.count == compact.count {
            return await claimPairing(pairSecret: nil, pairCode: digits)
        }

        // Otherwise treat as raw pairSecret token (`tdp_...`)
        return await claimPairing(pairSecret: trimmed, pairCode: nil)
    }

    func unlinkChannel(_ channelId: String) async {
        guard let secret = deviceSecret else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await client.unlinkChannel(baseURL: relayBaseURL, deviceSecret: secret, channelId: channelId)
            errorMessage = nil
            showToast(.info, title: "Machine disconnected")
            await refreshBoard(silent: true)
        } catch {
            errorMessage = error.localizedDescription
            showToast(.error, title: "Disconnect failed", subtitle: error.localizedDescription)
        }
    }

    func resetDevice() async {
        isBusy = true
        defer { isBusy = false }
        if let secret = deviceSecret {
            try? await client.deleteDevice(baseURL: relayBaseURL, deviceSecret: secret)
        }
        await endAllLiveActivities(silent: true)
        clearLocalCredentials()
        channels = []
        threads = []
        contentState = nil
        isLocalDemoRunning = false
        showToast(.info, title: "Device reset", subtitle: "All paired machines cleared")
        await ensureRegistered()
        await pushTokenSnapshotToRelay()
    }

    /// Starts or updates the real APNs-backed Live Activity (`pushType: .token`) for paired machines.
    func startOrRefreshPairedLiveActivity(forceRestart: Bool = true) async {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingAction = .startLive
        defer { if pendingAction == .startLive { pendingAction = nil } }

        await refreshBoard(silent: true)
        guard let state = contentState, !state.items.isEmpty else {
            showToast(.info, title: "No active threads right now", subtitle: "Live Activity will appear automatically as soon as a thread starts")
            return
        }
        await ensurePairedLiveActivity(state: state, forceRestart: forceRestart, showFeedback: true)
    }

    private func ensurePairedLiveActivity(
        state: AgentBoardAttributes.ContentState,
        forceRestart: Bool = false,
        showFeedback: Bool = false
    ) async {
        refreshAuthorizationState()
        guard areActivitiesEnabled else {
            if showFeedback {
                showToast(.error, title: "Live Activities disabled", subtitle: "Enable Live Activities for ThreadDeck in iOS Settings")
            }
            return
        }

        var stamped = state
        stamped.layout = layoutStyle
        let content = ActivityContent(
            state: stamped,
            staleDate: Date().addingTimeInterval(3600)
        )

        let liveOnes = Activity<AgentBoardAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }

        // Reuse an already push-enabled activity unless a fresh start was requested.
        if !forceRestart, let existing = liveOnes.last, existing.pushToken != nil {
            await existing.update(content)
            observeSingleActivity(existing)
            if showFeedback {
                showToast(.success, title: "Live Activity updated", subtitle: "Lock your iPhone or check Dynamic Island")
            }
            return
        }

        // End stale or non-push (local demo) activities before requesting a fresh push-enabled one.
        for act in liveOnes {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        activityTokens.removeAll()
        activeActivityId = nil
        activePushToken = nil

        do {
            let act = try Activity<AgentBoardAttributes>.request(
                attributes: AgentBoardAttributes(),
                content: content,
                pushType: .token
            )
            activeActivityId = act.id
            observeSingleActivity(act)
            if showFeedback {
                showToast(.success, title: "Live Activity started", subtitle: "Lock your iPhone or check Dynamic Island")
            }
        } catch {
            errorMessage = error.localizedDescription
            if showFeedback {
                showToast(.error, title: "Could not start Live Activity", subtitle: error.localizedDescription)
            }
        }
    }

    /// 1-tap offline Local Demo Mode (works without Relay or APNs, including Apple Review & iPad).
    func startLocalDemo() async {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pendingAction = .localDemo
        defer { if pendingAction == .localDemo { pendingAction = nil } }

        refreshAuthorizationState()
        let demoState = AgentBoardAttributes.ContentState.demoSample(layout: layoutStyle)

        await endAllLiveActivities(silent: true)

        self.contentState = demoState
        self.threads = demoState.items.map {
            RelayThreadDetail(
                id: $0.id,
                title: $0.title,
                tone: $0.tone,
                code: $0.code,
                since: $0.since,
                url: nil,
                detail: "Local demo sample",
                channelId: "demo",
                hostLabel: "Demo Machine"
            )
        }
        self.isLocalDemoRunning = true
        self.errorMessage = nil

        guard areActivitiesEnabled else {
            showToast(.info, title: "Demo preview loaded", subtitle: "Enable Live Activities in iOS Settings to see it on Lock Screen")
            return
        }

        do {
            let content = ActivityContent(
                state: demoState,
                staleDate: Date().addingTimeInterval(3600)
            )
            let act = try Activity<AgentBoardAttributes>.request(
                attributes: AgentBoardAttributes(),
                content: content,
                pushType: nil
            )
            activeActivityId = act.id
            showToast(.success, title: "Demo Live Activity started", subtitle: "Lock your iPhone or check Dynamic Island")
        } catch {
            errorMessage = error.localizedDescription
            showToast(.error, title: "Could not start Live Activity", subtitle: error.localizedDescription)
        }
    }

    /// Optional second demo step: verifies real APNs Push-to-Start on an unpaired device.
    func triggerRemoteDemoPush() async {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        refreshAuthorizationState()

        guard pushToStartToken != nil else {
            showToast(.error, title: "Push token not ready yet", subtitle: "Allow Live Activities in iOS Settings and wait a moment")
            return
        }

        isBusy = true
        pendingAction = .remotePush
        defer {
            isBusy = false
            if pendingAction == .remotePush { pendingAction = nil }
        }

        await ensureRegistered()
        await pushTokenSnapshotToRelay()
        guard let secret = deviceSecret else {
            showToast(.error, title: "Relay registration failed", subtitle: errorMessage)
            return
        }

        do {
            let res = try await client.triggerDemoPush(baseURL: relayBaseURL, deviceSecret: secret)
            if res.ok {
                errorMessage = nil
                showToast(.success, title: "APNs push delivered", subtitle: "Lock your iPhone or check Dynamic Island (\(res.mode ?? "start"))")
            } else {
                let reason = res.reason ?? res.error ?? "Push rejected"
                errorMessage = reason
                showToast(.error, title: "APNs push failed", subtitle: reason)
            }
        } catch {
            errorMessage = error.localizedDescription
            showToast(.error, title: "APNs push failed", subtitle: error.localizedDescription)
        }
    }

    func endAllLiveActivities(silent: Bool = false) async {
        if !silent {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            pendingAction = .dismiss
        }
        defer { if pendingAction == .dismiss { pendingAction = nil } }

        for act in Activity<AgentBoardAttributes>.activities {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        activityTokens.removeAll()
        activeActivityId = nil
        activePushToken = nil
        if isLocalDemoRunning && !silent {
            isLocalDemoRunning = false
            if channels.isEmpty {
                contentState = nil
                threads = []
            }
        }
        if !silent {
            showToast(.info, title: "Live Activity dismissed")
        }
    }

    private func clearLocalCredentials() {
        deviceSecret = nil
        deviceId = ""
        isRegistered = false
        KeychainStore.delete(account: Self.keychainSecretAccount)
        KeychainStore.delete(account: Self.keychainDeviceIdAccount)
    }

    private func deduplicateAndObserveActivities() async {
        let all = Activity<AgentBoardAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        if all.count > 1 {
            let staleOnes = all.dropLast()
            for dup in staleOnes {
                await dup.end(nil, dismissalPolicy: .immediate)
                activityTokens.removeValue(forKey: dup.id)
            }
        }
        let current = Activity<AgentBoardAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        for act in current {
            observeSingleActivity(act)
        }
        activeActivityId = current.last?.id
        activePushToken = current.last.flatMap { activityTokens[$0.id]?.token }
    }

    private func observeSingleActivity(_ activity: Activity<AgentBoardAttributes>) {
        guard !observedActivityIds.contains(activity.id) else { return }
        observedActivityIds.insert(activity.id)
        let startedAt = Int(Date().timeIntervalSince1970)

        if let syncToken = activity.pushToken {
            let hex = Self.hexString(syncToken)
            activityTokens[activity.id] = (hex, startedAt)
            activeActivityId = activity.id
            activePushToken = hex
            Task { await pushTokenSnapshotToRelay() }
        }

        Task { [weak self] in
            for await tokenData in activity.pushTokenUpdates {
                guard let self else { break }
                let hex = Self.hexString(tokenData)
                self.activityTokens[activity.id] = (hex, startedAt)
                self.activeActivityId = activity.id
                self.activePushToken = hex
                await self.pushTokenSnapshotToRelay()
            }
        }

        Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard let self else { break }
                if state == .dismissed || state == .ended {
                    self.activityTokens.removeValue(forKey: activity.id)
                    if self.activeActivityId == activity.id {
                        self.activeActivityId = nil
                        self.activePushToken = nil
                    }
                    await self.pushTokenSnapshotToRelay()
                }
            }
        }
    }

    func pushTokenSnapshotToRelay() async {
        await ensureRegistered()
        guard let secret = deviceSecret else { return }

        tokenSeq += 1
        UserDefaults.standard.set(tokenSeq, forKey: Self.tokenSeqKey)

        let liveIds = Set(
            Activity<AgentBoardAttributes>.activities
                .filter { $0.activityState == .active || $0.activityState == .stale }
                .map(\.id)
        )
        let activeEntries: [ActivityTokenPayload] = activityTokens.compactMap { id, entry in
            guard liveIds.contains(id) else { return nil }
            return ActivityTokenPayload(id: id, pushToken: entry.token, startedAt: entry.startedAt)
        }

        let payload = TokenSnapshotPayload(
            env: apnsEnvironment,
            pushToStartToken: pushToStartToken,
            activities: activeEntries,
            seq: tokenSeq,
            layout: layoutStyle
        )
        do {
            try await client.uploadTokens(baseURL: relayBaseURL, deviceSecret: secret, payload: payload)
        } catch {
            // Keep background token sync quiet; surface errors on explicit user actions.
        }
    }

    private static func hexString(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    #if DEBUG
    /// Deterministic offline fixture for automated iPhone + iPhone Duo Simulator screenshots.
    /// Does not call `startIfNeeded()` or touch the live relay.
    func loadFixture(hosts: Int) {
        let now = Date().timeIntervalSince1970
        let hostA = "workstation-alpha"
        let hostB = "build-runner-west"
        let twoHosts = hosts >= 2

        self.areActivitiesEnabled = true
        self.frequentPushesEnabled = true
        self.isLocalDemoRunning = false
        self.activeActivityId = "fixture-live-activity"
        self.activePushToken = "abcdef1234567890"
        self.pushToStartToken = "1234567890abcdef"
        self.layoutStyle = .list

        let sampleThreads: [RelayThreadDetail] = [
            RelayThreadDetail(
                id: "fix_1",
                title: "корп подписки. квоты и распределение мест команды",
                tone: .waiting,
                code: .choice,
                since: now - 3600,
                url: "https://example.com/threads/fix_1",
                detail: "ждёт выбора макета",
                channelId: "chn_alpha",
                hostLabel: hostA
            ),
            RelayThreadDetail(
                id: "fix_2",
                title: "дайджесты. синтез озвучки и подбор голосов",
                tone: .waiting,
                code: .choice,
                since: now - 5 * 3600,
                url: "https://example.com/threads/fix_2",
                detail: "ждёт выбора пути",
                channelId: twoHosts ? "chn_west" : "chn_alpha",
                hostLabel: twoHosts ? hostB : hostA
            ),
            RelayThreadDetail(
                id: "fix_3",
                title: "тестирование по. подход к регрессии и автопрогонам",
                tone: .waiting,
                code: .choice,
                since: now - 17 * 3600,
                url: "https://example.com/threads/fix_3",
                detail: "ждёт выбора пользователя",
                channelId: "chn_alpha",
                hostLabel: hostA
            ),
            RelayThreadDetail(
                id: "fix_4",
                title: "практикум. таблица расчёта нагрузки преподавателей",
                tone: .working,
                code: .working,
                since: now - 120,
                url: "https://example.com/threads/fix_4",
                detail: nil,
                channelId: twoHosts ? "chn_west" : "chn_alpha",
                hostLabel: twoHosts ? hostB : hostA
            ),
            RelayThreadDetail(
                id: "fix_5",
                title: "биллинг. миграция подписок на новую схему тарифов",
                tone: .working,
                code: .working,
                since: now - 780,
                url: "https://example.com/threads/fix_5",
                detail: nil,
                channelId: "chn_alpha",
                hostLabel: hostA
            ),
            RelayThreadDetail(
                id: "fix_6",
                title: "мобильное приложение. адаптация под складной экран",
                tone: .working,
                code: .working,
                since: now - 1440,
                url: "https://example.com/threads/fix_6",
                detail: nil,
                channelId: twoHosts ? "chn_west" : "chn_alpha",
                hostLabel: twoHosts ? hostB : hostA
            ),
            RelayThreadDetail(
                id: "fix_7",
                title: "аналитика. пересчёт когорт удержания за квартал",
                tone: .working,
                code: .working,
                since: now - 2100,
                url: "https://example.com/threads/fix_7",
                detail: nil,
                channelId: "chn_alpha",
                hostLabel: hostA
            ),
            RelayThreadDetail(
                id: "fix_8",
                title: "поиск. индексация документов и подсветка фрагментов",
                tone: .working,
                code: .working,
                since: now - 3100,
                url: "https://example.com/threads/fix_8",
                detail: nil,
                channelId: twoHosts ? "chn_west" : "chn_alpha",
                hostLabel: twoHosts ? hostB : hostA
            ),
            RelayThreadDetail(
                id: "fix_9",
                title: "инфраструктура. оптимизация кэша сборок и артефактов",
                tone: .working,
                code: .working,
                since: now - 4200,
                url: "https://example.com/threads/fix_9",
                detail: nil,
                channelId: "chn_alpha",
                hostLabel: hostA
            ),
            RelayThreadDetail(
                id: "fix_10",
                title: "экспорт отчётов. потоковая генерация pdf без задержек",
                tone: .working,
                code: .working,
                since: now - 5400,
                url: "https://example.com/threads/fix_10",
                detail: nil,
                channelId: twoHosts ? "chn_west" : "chn_alpha",
                hostLabel: twoHosts ? hostB : hostA
            ),
            RelayThreadDetail(
                id: "fix_11",
                title: "очередь уведомлений. дедупликация повторных событий",
                tone: .working,
                code: .working,
                since: now - 7200,
                url: "https://example.com/threads/fix_11",
                detail: nil,
                channelId: "chn_alpha",
                hostLabel: hostA
            ),
            RelayThreadDetail(
                id: "fix_12",
                title: "профилирование памяти воркера при пиковой нагрузке",
                tone: .working,
                code: .working,
                since: now - 9600,
                url: "https://example.com/threads/fix_12",
                detail: nil,
                channelId: twoHosts ? "chn_west" : "chn_alpha",
                hostLabel: twoHosts ? hostB : hostA
            ),
        ]

        var pairedChannels: [PairedChannelSummary] = [
            PairedChannelSummary(
                channelId: "chn_alpha",
                hostLabel: hostA,
                masked: false,
                boardUrl: "https://example.com",
                lastHeartbeatAt: now,
                offline: false,
                threadCount: twoHosts ? 7 : 12
            )
        ]
        if twoHosts {
            pairedChannels.append(
                PairedChannelSummary(
                    channelId: "chn_west",
                    hostLabel: hostB,
                    masked: false,
                    boardUrl: "https://example.com",
                    lastHeartbeatAt: now - 15,
                    offline: false,
                    threadCount: 5
                )
            )
        }

        self.channels = pairedChannels
        self.threads = sampleThreads
        self.contentState = AgentBoardAttributes.ContentState(
            v: 1,
            counts: .init(alert: 0, waiting: 3, done: 0, working: 9),
            topTone: .waiting,
            topCode: .choice,
            topCount: 3,
            total: 12,
            frozenAt: nil,
            boardUrl: "https://example.com",
            items: sampleThreads.prefix(4).map {
                AgentBoardAttributes.BoardItem(
                    id: $0.id,
                    title: $0.title,
                    tone: $0.tone,
                    code: $0.code,
                    since: $0.since,
                    url: $0.url
                )
            },
            layout: .list
        )
    }
    #endif
}
