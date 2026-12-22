import SwiftUI

enum DeckTheme {
    static let canvas = Color(tdHex: 0x0B0C10)
    static let panel = Color(tdHex: 0x161619)
    static let panelStroke = Color.white.opacity(0.10)
    static let divider = Color.white.opacity(0.08)
    static let accent = Color(tdHex: 0x0A84FF)
    static let textPrimary = Color.white.opacity(0.96)
    static let textSecondary = Color.white.opacity(0.62)
    static let textTertiary = Color.white.opacity(0.50)
    static let panelRadius: CGFloat = 20
    static let livePanelWidth: CGFloat = 350
    static let pagePadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 16
}

enum DeckLayout: Equatable {
    case single
    case stacked
    case sideBySide

    static func resolve(
        width: CGFloat,
        horizontalSizeClass: UserInterfaceSizeClass?,
        dynamicTypeSize: DynamicTypeSize
    ) -> Self {
        guard horizontalSizeClass == .regular,
              width >= 600,
              !dynamicTypeSize.isAccessibilitySize else {
            return .single
        }
        return width >= 800 ? .sideBySide : .stacked
    }
}

enum ThreadFilter: String, CaseIterable, Identifiable {
    case all
    case alert
    case waiting
    case working
    case done

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .all: return NSLocalizedString("filter.all", comment: "")
        case .alert: return NSLocalizedString("filter.alert", comment: "")
        case .waiting: return NSLocalizedString("filter.waiting", comment: "")
        case .working: return NSLocalizedString("filter.working", comment: "")
        case .done: return NSLocalizedString("filter.done", comment: "")
        }
    }

    var dotColor: Color? {
        switch self {
        case .all: return nil
        case .alert: return AgentBoardAttributes.Tone.alert.color
        case .waiting: return AgentBoardAttributes.Tone.waiting.color
        case .working: return AgentBoardAttributes.Tone.working.color
        case .done: return AgentBoardAttributes.Tone.done.color
        }
    }

    func matches(_ tone: AgentBoardAttributes.Tone) -> Bool {
        switch self {
        case .all: return true
        case .alert: return tone == .alert
        case .waiting: return tone == .waiting
        case .working: return tone == .working || tone == .unknown
        case .done: return tone == .done
        }
    }

    func count(in threads: [RelayThreadDetail]) -> Int {
        switch self {
        case .all: return threads.count
        default: return threads.reduce(0) { $0 + (matches($1.tone) ? 1 : 0) }
        }
    }
}
