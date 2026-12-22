import ActivityKit
import Foundation
import SwiftUI

/// Frozen Protocol v2 contract with ThreadDeck Relay (`https://relay.vladisdoing.uk`).
/// Struct name `AgentBoardAttributes` MUST match `aps["attributes-type"]` in Push-to-Start payloads.
/// Static `attributes` is intentionally empty (`{}`).
public struct AgentBoardAttributes: ActivityAttributes, Sendable {
    public init() {}

    public struct ContentState: Codable, Hashable, Sendable {
        public var v: Int
        public var counts: Counts
        public var topTone: Tone
        public var topCode: StatusCode
        public var topCount: Int
        public var total: Int
        public var frozenAt: TimeInterval?
        public var boardUrl: String?
        public var items: [BoardItem]
        /// Optional client-local layout override (`tiles` or `list`). Omitted by Relay APNs payloads
        /// so `ThreadDeckActivityWidget` falls back to `LayoutPreferenceStore.load()`.
        public var layout: BoardLayoutStyle?

        public init(
            v: Int = 1,
            counts: Counts = Counts(),
            topTone: Tone = .working,
            topCode: StatusCode = .working,
            topCount: Int = 0,
            total: Int = 0,
            frozenAt: TimeInterval? = nil,
            boardUrl: String? = nil,
            items: [BoardItem] = [],
            layout: BoardLayoutStyle? = nil
        ) {
            self.v = v
            self.counts = counts
            self.topTone = topTone
            self.topCode = topCode
            self.topCount = topCount
            self.total = total
            self.frozenAt = frozenAt
            self.boardUrl = boardUrl
            self.items = items
            self.layout = layout
        }

        private enum CodingKeys: String, CodingKey {
            case v, counts, topTone, topCode, topCount, total, frozenAt, boardUrl, items, layout
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.v = (try? c.decodeIfPresent(Int.self, forKey: .v)) ?? 1
            self.counts = (try? c.decodeIfPresent(Counts.self, forKey: .counts)) ?? Counts()
            self.topTone = (try? c.decodeIfPresent(Tone.self, forKey: .topTone)) ?? .unknown
            self.topCode = (try? c.decodeIfPresent(StatusCode.self, forKey: .topCode)) ?? .unknown("unknown")
            self.topCount = (try? c.decodeIfPresent(Int.self, forKey: .topCount)) ?? 0
            self.total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0
            self.frozenAt = try? c.decodeIfPresent(TimeInterval.self, forKey: .frozenAt)
            self.boardUrl = try? c.decodeIfPresent(String.self, forKey: .boardUrl)
            self.layout = try? c.decodeIfPresent(BoardLayoutStyle.self, forKey: .layout)

            // Soft array decode: one malformed future element never breaks the board.
            var decodedItems: [BoardItem] = []
            if var unkeyed = try? c.nestedUnkeyedContainer(forKey: .items) {
                while !unkeyed.isAtEnd {
                    if let item = try? unkeyed.decode(BoardItem.self) {
                        decodedItems.append(item)
                    } else {
                        _ = try? unkeyed.decode(IgnoredCodable.self)
                    }
                }
            }
            self.items = decodedItems
        }

        public var isFrozen: Bool {
            frozenAt != nil
        }

        public var fallbackBoardURL: URL {
            if let raw = boardUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty,
               let parsed = URL(string: raw),
               let scheme = parsed.scheme?.lowercased(),
               scheme == "https" || scheme == "http" {
                return parsed
            }
            return URL(string: "threaddeck://board")!
        }

        public var localizedSummary: String {
            let isRussian = Locale.current.language.languageCode?.identifier == "ru"
            var parts: [String] = []
            if counts.alert > 0 {
                parts.append(isRussian
                    ? Self.ruPlural(counts.alert, one: "сбой", few: "сбоя", many: "сбоев")
                    : (counts.alert == 1 ? "1 alert" : "\(counts.alert) alerts"))
            }
            if counts.waiting > 0 {
                parts.append(isRussian
                    ? (counts.waiting % 10 == 1 && counts.waiting % 100 != 11 ? "\(counts.waiting) ждёт" : "\(counts.waiting) ждут")
                    : "\(counts.waiting) waiting")
            }
            if counts.working > 0 {
                parts.append(isRussian
                    ? "\(counts.working) в работе"
                    : "\(counts.working) running")
            }
            if counts.done > 0 && parts.count < 2 {
                parts.append(isRussian
                    ? (counts.done % 10 == 1 && counts.done % 100 != 11 ? "\(counts.done) готов" : "\(counts.done) готовы")
                    : "\(counts.done) done")
            }
            if parts.isEmpty {
                return NSLocalizedString("board.empty", comment: "")
            }
            return parts.prefix(2).joined(separator: " · ")
        }

        private static func ruPlural(_ n: Int, one: String, few: String, many: String) -> String {
            let m100 = abs(n) % 100
            let m10 = abs(n) % 10
            if m100 >= 11 && m100 <= 14 { return "\(n) \(many)" }
            if m10 == 1 { return "\(n) \(one)" }
            if m10 >= 2 && m10 <= 4 { return "\(n) \(few)" }
            return "\(n) \(many)"
        }
    }

    public struct Counts: Codable, Hashable, Sendable {
        public var alert: Int
        public var waiting: Int
        public var done: Int
        public var working: Int

        public init(alert: Int = 0, waiting: Int = 0, done: Int = 0, working: Int = 0) {
            self.alert = alert
            self.waiting = waiting
            self.done = done
            self.working = working
        }

        private enum CodingKeys: String, CodingKey {
            case alert, waiting, done, working
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.alert = (try? c.decodeIfPresent(Int.self, forKey: .alert)) ?? 0
            self.waiting = (try? c.decodeIfPresent(Int.self, forKey: .waiting)) ?? 0
            self.done = (try? c.decodeIfPresent(Int.self, forKey: .done)) ?? 0
            self.working = (try? c.decodeIfPresent(Int.self, forKey: .working)) ?? 0
        }
    }

    public enum Tone: String, Codable, Hashable, Sendable {
        case alert
        case waiting
        case done
        case working
        case unknown

        public init(from decoder: Decoder) throws {
            let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
            self = Tone(rawValue: raw) ?? .unknown
        }

        public var color: Color {
            switch self {
            case .alert: return Color(tdHex: 0xFF5A5F)    // coral
            case .waiting: return Color(tdHex: 0xFFB340)  // amber
            case .done: return Color(tdHex: 0x3ECF8E)     // emerald
            case .working: return Color(tdHex: 0xA0A9B8)  // steel
            case .unknown: return Color(tdHex: 0xA0A9B8)
            }
        }

        public var tileTint: Color {
            switch self {
            case .alert: return Color(tdHex: 0xFF5A5F, opacity: 0.17)
            case .waiting: return Color(tdHex: 0xFFB340, opacity: 0.15)
            case .done: return Color(tdHex: 0x3ECF8E, opacity: 0.14)
            case .working, .unknown: return Color.white.opacity(0.07)
            }
        }

        public var keylineOpacity: Double {
            switch self {
            case .alert: return 0.72
            case .waiting: return 0.66
            case .done: return 0.58
            case .working, .unknown: return 0.28
            }
        }
    }

    public enum StatusCode: Codable, Hashable, Sendable {
        case ciFailed
        case deployPending
        case blocked
        case runFailed
        case approval
        case choice
        case question
        case review
        case done
        case working
        case unknown(String)

        public var rawCode: String {
            switch self {
            case .ciFailed: return "ci_failed"
            case .deployPending: return "deploy_pending"
            case .blocked: return "blocked"
            case .runFailed: return "run_failed"
            case .approval: return "approval"
            case .choice: return "choice"
            case .question: return "question"
            case .review: return "review"
            case .done: return "done"
            case .working: return "working"
            case .unknown(let s): return s
            }
        }

        public init(rawCode: String) {
            switch rawCode {
            case "ci_failed": self = .ciFailed
            case "deploy_pending": self = .deployPending
            case "blocked": self = .blocked
            case "run_failed": self = .runFailed
            case "approval": self = .approval
            case "choice": self = .choice
            case "question": self = .question
            case "review": self = .review
            case "done": self = .done
            case "working": self = .working
            default: self = .unknown(rawCode)
            }
        }

        public init(from decoder: Decoder) throws {
            let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? "unknown"
            self.init(rawCode: raw)
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawCode)
        }

        public var sfSymbol: String {
            switch self {
            case .ciFailed: return "xmark.shield.fill"
            case .deployPending: return "icloud.slash.fill"
            case .blocked: return "lock.fill"
            case .runFailed: return "xmark.octagon.fill"
            case .approval: return "hand.raised.fill"
            case .choice: return "checklist"
            case .question: return "questionmark.bubble.fill"
            case .review: return "eye.fill"
            case .done: return "checkmark.circle.fill"
            case .working: return "arrow.trianglehead.2.clockwise"
            case .unknown: return "sparkle"
            }
        }

        public var localizedWord: String {
            switch self {
            case .ciFailed: return NSLocalizedString("status.ci_failed", comment: "")
            case .deployPending: return NSLocalizedString("status.deploy_pending", comment: "")
            case .blocked: return NSLocalizedString("status.blocked", comment: "")
            case .runFailed: return NSLocalizedString("status.run_failed", comment: "")
            case .approval: return NSLocalizedString("status.approval", comment: "")
            case .choice: return NSLocalizedString("status.choice", comment: "")
            case .question: return NSLocalizedString("status.question", comment: "")
            case .review: return NSLocalizedString("status.review", comment: "")
            case .done: return NSLocalizedString("status.done", comment: "")
            case .working: return NSLocalizedString("status.working", comment: "")
            case .unknown: return NSLocalizedString("status.working", comment: "")
            }
        }
    }

    public struct BoardItem: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var tone: Tone
        public var code: StatusCode
        public var since: TimeInterval
        public var url: String?

        public init(
            id: String,
            title: String,
            tone: Tone,
            code: StatusCode,
            since: TimeInterval,
            url: String? = nil
        ) {
            self.id = id
            self.title = title
            self.tone = tone
            self.code = code
            self.since = since
            self.url = url
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, tone, code, since, url
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let id = try? c.decode(String.self, forKey: .id), !id.isEmpty else {
                throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "Missing id")
            }
            self.id = id
            self.title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "Thread"
            self.tone = (try? c.decodeIfPresent(Tone.self, forKey: .tone)) ?? .unknown
            self.code = (try? c.decodeIfPresent(StatusCode.self, forKey: .code)) ?? .unknown("unknown")
            self.since = (try? c.decodeIfPresent(TimeInterval.self, forKey: .since)) ?? Date().timeIntervalSince1970
            self.url = try? c.decodeIfPresent(String.self, forKey: .url)
        }

        public var sinceDate: Date {
            let clamped = min(since, Date().timeIntervalSince1970)
            return Date(timeIntervalSince1970: clamped)
        }

        public var destinationURL: URL {
            if let raw = url?.trimmingCharacters(in: .whitespacesAndNewlines),
               !raw.isEmpty,
               let parsed = URL(string: raw),
               let scheme = parsed.scheme?.lowercased(),
               scheme == "https" || scheme == "http" {
                return parsed
            }
            let encoded = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
            return URL(string: "threaddeck://thread/\(encoded)") ?? URL(string: "threaddeck://board")!
        }
    }
}

private struct IgnoredCodable: Decodable {}

public extension Color {
    init(tdHex: UInt32, opacity: Double = 1.0) {
        let r = Double((tdHex >> 16) & 0xFF) / 255.0
        let g = Double((tdHex >> 8) & 0xFF) / 255.0
        let b = Double(tdHex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

public extension AgentBoardAttributes.ContentState {
    static func demoSample(
        now: TimeInterval = Date().timeIntervalSince1970,
        layout: BoardLayoutStyle? = nil
    ) -> Self {
        Self(
            v: 1,
            counts: .init(alert: 1, waiting: 1, done: 1, working: 3),
            topTone: .alert,
            topCode: .deployPending,
            topCount: 1,
            total: 6,
            frozenAt: nil,
            boardUrl: nil,
            items: [
                .init(
                    id: "demo_deploy",
                    title: "prod deploy",
                    tone: .alert,
                    code: .deployPending,
                    since: now - 5 * 60,
                    url: nil
                ),
                .init(
                    id: "demo_review",
                    title: "auth migration",
                    tone: .waiting,
                    code: .approval,
                    since: now - 14 * 60,
                    url: nil
                ),
                .init(
                    id: "demo_api",
                    title: "relay api",
                    tone: .done,
                    code: .done,
                    since: now - 2 * 60,
                    url: nil
                ),
                .init(
                    id: "demo_tests",
                    title: "e2e suite",
                    tone: .working,
                    code: .working,
                    since: now - 38 * 60,
                    url: nil
                ),
            ],
            layout: layout
        )
    }
}
