import Foundation

enum RelayClientError: LocalizedError {
    case invalidURL
    case httpError(status: Int, message: String)
    case decodingError

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid relay URL"
        case .httpError(let status, let message):
            return "HTTP \(status): \(message)"
        case .decodingError:
            return "Unexpected relay response"
        }
    }
}

struct RegisterDeviceResponse: Decodable {
    let ok: Bool
    let deviceId: String
    let deviceSecret: String
}

struct ClaimPairResponse: Decodable {
    let ok: Bool
    let channelId: String
    let hostLabel: String
}

struct PairedChannelSummary: Decodable, Identifiable, Hashable {
    let channelId: String
    let hostLabel: String
    let masked: Bool
    let boardUrl: String?
    let lastHeartbeatAt: TimeInterval
    let offline: Bool
    let threadCount: Int

    var id: String { channelId }
}

struct RelayThreadDetail: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let tone: AgentBoardAttributes.Tone
    let code: AgentBoardAttributes.StatusCode
    let since: TimeInterval
    let url: String?
    let detail: String?
    let channelId: String
    let hostLabel: String

    var sinceDate: Date {
        Date(timeIntervalSince1970: min(since, Date().timeIntervalSince1970))
    }

    var externalURL: URL? {
        guard let raw = url?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let parsed = URL(string: raw),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            return nil
        }
        return parsed
    }
}

struct DeviceBoardResponse: Decodable {
    let ok: Bool
    let deviceId: String
    let channels: [PairedChannelSummary]
    let contentState: AgentBoardAttributes.ContentState?
    let threads: [RelayThreadDetail]
}

struct ActivityTokenPayload: Encodable {
    let id: String
    let pushToken: String
    let startedAt: Int
}

struct TokenSnapshotPayload: Encodable {
    let env: String
    let pushToStartToken: String?
    let activities: [ActivityTokenPayload]
    let seq: Int
    let layout: BoardLayoutStyle?
}

struct DemoPushResponse: Decodable {
    let ok: Bool
    let mode: String?
    let reason: String?
    let error: String?
}

struct RelayClient {
    static let defaultBaseURL = "https://relay.vladisdoing.uk"

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    private func makeRequest(
        baseURL: String,
        path: String,
        method: String,
        token: String? = nil,
        body: Data? = nil
    ) throws -> URLRequest {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmed)\(path)"),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            throw RelayClientError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        return req
    }

    private func send<T: Decodable>(_ req: URLRequest, as type: T.Type) async throws -> T {
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status) {
            let errText = Self.extractError(data) ?? "Request failed"
            throw RelayClientError.httpError(status: status, message: errText)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw RelayClientError.decodingError
        }
    }

    private static func extractError(_ data: Data) -> String? {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let e = obj["error"] as? String { return e }
            if let r = obj["reason"] as? String { return r }
        }
        return String(data: data, encoding: .utf8)?.prefix(160).description
    }

    func registerDevice(baseURL: String) async throws -> RegisterDeviceResponse {
        let req = try makeRequest(baseURL: baseURL, path: "/v1/devices/register", method: "POST", body: Data("{}".utf8))
        return try await send(req, as: RegisterDeviceResponse.self)
    }

    func uploadTokens(baseURL: String, deviceSecret: String, payload: TokenSnapshotPayload) async throws {
        let body = try JSONEncoder().encode(payload)
        let req = try makeRequest(baseURL: baseURL, path: "/v1/devices/me/tokens", method: "PUT", token: deviceSecret, body: body)
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status) {
            throw RelayClientError.httpError(status: status, message: Self.extractError(data) ?? "Token sync failed")
        }
    }

    func claimPair(baseURL: String, deviceSecret: String, pairSecret: String?, pairCode: String?) async throws -> ClaimPairResponse {
        var payload: [String: String] = [:]
        if let s = pairSecret?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            payload["pairSecret"] = s
        } else if let c = pairCode?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty {
            payload["pairCode"] = c
        }
        let body = try JSONEncoder().encode(payload)
        let req = try makeRequest(baseURL: baseURL, path: "/v1/pair/claim", method: "POST", token: deviceSecret, body: body)
        return try await send(req, as: ClaimPairResponse.self)
    }

    func fetchBoard(baseURL: String, deviceSecret: String) async throws -> DeviceBoardResponse {
        let req = try makeRequest(baseURL: baseURL, path: "/v1/devices/me/board", method: "GET", token: deviceSecret)
        return try await send(req, as: DeviceBoardResponse.self)
    }

    func unlinkChannel(baseURL: String, deviceSecret: String, channelId: String) async throws {
        let encoded = channelId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? channelId
        let req = try makeRequest(baseURL: baseURL, path: "/v1/devices/me/channels/\(encoded)", method: "DELETE", token: deviceSecret)
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status) {
            throw RelayClientError.httpError(status: status, message: Self.extractError(data) ?? "Disconnect failed")
        }
    }

    func deleteDevice(baseURL: String, deviceSecret: String) async throws {
        let req = try makeRequest(baseURL: baseURL, path: "/v1/devices/me", method: "DELETE", token: deviceSecret)
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status) {
            throw RelayClientError.httpError(status: status, message: Self.extractError(data) ?? "Reset failed")
        }
    }

    func triggerDemoPush(baseURL: String, deviceSecret: String) async throws -> DemoPushResponse {
        let req = try makeRequest(baseURL: baseURL, path: "/v1/demo/push", method: "POST", token: deviceSecret, body: Data("{}".utf8))
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if let decoded = try? JSONDecoder().decode(DemoPushResponse.self, from: data) {
            if !(200..<300).contains(status) && !decoded.ok {
                throw RelayClientError.httpError(status: status, message: decoded.reason ?? decoded.error ?? "Demo push failed")
            }
            return decoded
        }
        throw RelayClientError.httpError(status: status, message: Self.extractError(data) ?? "Demo push failed")
    }
}
