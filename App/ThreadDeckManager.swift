import ActivityKit
import Foundation
import SwiftUI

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
    @Published private(set) var statusBanner: String? = nil
    @Published private(set) var errorMessage: String? = nil
    @Published var selectedThreadId: String? = nil
    @Published var showPairSheet: Bool = false

    private let client = RelayClient()
    private var deviceSecret: String? = nil
    private var activityTokens: [String: (token: String, startedAt: Int)] = [:]
    private var observedActivityIds = Set<String>()
    private var tokenSeq: Int = 0
    private var started = false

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
        self.tokenSeq = UserDefaults.standard.integer(forKey: Self.tokenSeqKey)
        self.deviceSecret = KeychainStore.load(account: Self.keychainSecretAccount)
        self.deviceId = KeychainStore.load(account: Self.keychainDeviceIdAccount) ?? ""
        self.isRegistered = (self.deviceSecret?.isEmpty == false)
        refreshAuthorizationState()
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        refreshAuthorizationState()

        // 1. Synchronous read of pushToStartToken on launch (in case the async sequence already emitted).
        if let syncData = Activity<AgentBoardAttributes>.pushToStartToken {
            self.pushToStartToken = Self.hexString(syncData)
        }

        // 2. Clean up duplicate activities and observe existing ones.
        Task {
            await deduplicateAndObserveActivities()
            await ensureRegistered()
            await pushTokenSnapshotToRelay()
            await refreshBoard()
        }

        // 3. Observe future pushToStartToken rotations.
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

        // 4. Observe newly started Live Activities (both remote Push-to-Start and local).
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
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "threaddeck" else { return }
        let host = url.host?.lowercased() ?? ""

        if host == "pair" {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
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

        if host == "thread" {
            let tid = url.pathComponents.dropFirst().first ?? ""
            if !tid.isEmpty {
                selectedThreadId = tid
                Task { await refreshBoard() }
            }
            return
        }

        if host == "board" {
            Task { await refreshBoard() }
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

    func refreshBoard() async {
        refreshAuthorizationState()
        await ensureRegistered()
        guard let secret = deviceSecret else { return }

        isBusy = true
        defer { isBusy = false }
        do {
            let board = try await client.fetchBoard(baseURL: relayBaseURL, deviceSecret: secret)
            self.channels = board.channels
            self.errorMessage = nil
            if !board.channels.isEmpty {
                self.isLocalDemoRunning = false
                self.threads = board.threads
                self.contentState = board.contentState
            } else if !self.isLocalDemoRunning {
                self.threads = board.threads
                self.contentState = board.contentState
            }
        } catch RelayClientError.httpError(let status, _) where status == 401 {
            // Stored deviceSecret was wiped on relay — re-register cleanly.
            clearLocalCredentials()
            await ensureRegistered()
            await pushTokenSnapshotToRelay()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func claimPairing(pairSecret: String?, pairCode: String?) async {
        await ensureRegistered()
        guard let secret = deviceSecret else { return }

        isBusy = true
        defer { isBusy = false }
        do {
            let res = try await client.claimPair(
                baseURL: relayBaseURL,
                deviceSecret: secret,
                pairSecret: pairSecret,
                pairCode: pairCode
            )
            statusBanner = "Connected: \(res.hostLabel)"
            errorMessage = nil
            isLocalDemoRunning = false
            await pushTokenSnapshotToRelay()
            await refreshBoard()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func parseAndClaimInput(_ raw: String) async {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let url = URL(string: trimmed), url.scheme?.lowercased() == "threaddeck" {
            handleIncomingURL(url)
            return
        }
        let digits = trimmed.filter(\.isNumber)
        if digits.count == 6 && digits.count == trimmed.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "").count {
            await claimPairing(pairSecret: nil, pairCode: digits)
            return
        }
        await claimPairing(pairSecret: trimmed, pairCode: nil)
    }

    func unlinkChannel(_ channelId: String) async {
        guard let secret = deviceSecret else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await client.unlinkChannel(baseURL: relayBaseURL, deviceSecret: secret, channelId: channelId)
            statusBanner = "Host disconnected"
            errorMessage = nil
            await refreshBoard()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func resetDevice() async {
        isBusy = true
        defer { isBusy = false }
        if let secret = deviceSecret {
            try? await client.deleteDevice(baseURL: relayBaseURL, deviceSecret: secret)
        }
        await endAllLiveActivities()
        clearLocalCredentials()
        channels = []
        threads = []
        contentState = nil
        isLocalDemoRunning = false
        statusBanner = "Device reset"
        await ensureRegistered()
        await pushTokenSnapshotToRelay()
    }

    /// 1-tap offline Local Demo Mode (works without Relay or APNs, including Apple Review & iPad).
    func startLocalDemo() async {
        refreshAuthorizationState()
        let demoState = AgentBoardAttributes.ContentState.demoSample()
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
            statusBanner = "Demo loaded (Live Activities off in Settings)"
            return
        }

        await endAllLiveActivities()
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
            statusBanner = "Local Demo Live Activity started — lock screen to view"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Optional second demo step: verifies real APNs Push-to-Start on an unpaired device.
    func triggerRemoteDemoPush() async {
        await ensureRegistered()
        await pushTokenSnapshotToRelay()
        guard let secret = deviceSecret else { return }

        isBusy = true
        defer { isBusy = false }
        do {
            let res = try await client.triggerDemoPush(baseURL: relayBaseURL, deviceSecret: secret)
            statusBanner = res.ok ? "Remote demo push sent (\(res.mode ?? "apns"))" : (res.reason ?? "Demo push failed")
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func endAllLiveActivities() async {
        for act in Activity<AgentBoardAttributes>.activities {
            await act.end(nil, dismissalPolicy: .immediate)
        }
        activityTokens.removeAll()
        activeActivityId = nil
        activePushToken = nil
        isLocalDemoRunning = false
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
            // Keep the last activity (most recently created), end older duplicates immediately.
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

        // Avoid sending sandbox tokens when running against a production-only relay unless configured.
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
            seq: tokenSeq
        )
        do {
            try await client.uploadTokens(baseURL: relayBaseURL, deviceSecret: secret, payload: payload)
        } catch {
            // Do not overwrite user-facing banners on background token sync; surface only if relevant.
        }
    }

    private static func hexString(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
