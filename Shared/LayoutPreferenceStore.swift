import Foundation
import Security

/// Visual presentation mode for the ThreadDeck Live Activity (Lock Screen + Expanded Dynamic Island).
public enum BoardLayoutStyle: String, Codable, CaseIterable, Hashable, Sendable {
    case tiles
    case list

    public init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = BoardLayoutStyle(rawValue: raw) ?? .tiles
    }

    public var localizedTitle: String {
        switch self {
        case .tiles:
            return NSLocalizedString("layout.tiles", comment: "")
        case .list:
            return NSLocalizedString("layout.list", comment: "")
        }
    }

    public var sfSymbol: String {
        switch self {
        case .tiles:
            return "square.grid.2x2"
        case .list:
            return "list.bullet"
        }
    }
}

/// Persists the user's preferred Live Activity layout (`tiles` vs `list`) across BOTH the main app
/// and `ThreadDeckWidgetExtension` using the shared Keychain access group
/// (`<TEAM_ID>.uk.vladisdoing.threaddeck.shared`, covered by the App Store profile wildcard `<TEAM_ID>.*`),
/// with automatic fallback to `UserDefaults.standard` in unsigned Simulator builds.
public enum LayoutPreferenceStore {
    private static let defaultsKey = "threaddeck.layoutStyle"
    private static let keychainService = "uk.vladisdoing.threaddeck.preferences"
    private static let keychainAccount = "layoutStyle"
    private static let sharedGroupSuffix = "uk.vladisdoing.threaddeck.shared"

    /// Resolves `<APP_ID_PREFIX>.uk.vladisdoing.threaddeck.shared` from `Info.plist`.
    /// Prefers `ThreadDeckAccessGroup` (`$(AppIdentifierPrefix)...` matching entitlements exactly)
    /// and falls back to `ThreadDeckTeamID` (`$(DEVELOPMENT_TEAM)`).
    private static var sharedAccessGroup: String? {
        if let explicit = Bundle.main.object(forInfoDictionaryKey: "ThreadDeckAccessGroup") as? String {
            let trimmed = explicit.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.contains("$"), trimmed.hasSuffix(sharedGroupSuffix) {
                return trimmed
            }
        }
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "ThreadDeckTeamID") as? String else {
            return nil
        }
        let team = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !team.isEmpty, !team.contains("$") else { return nil }
        return "\(team).\(sharedGroupSuffix)"
    }

    public static func load() -> BoardLayoutStyle {
        if let raw = loadFromSharedKeychain(), let parsed = BoardLayoutStyle(rawValue: raw) {
            return parsed
        }
        if let raw = UserDefaults.standard.string(forKey: defaultsKey),
           let parsed = BoardLayoutStyle(rawValue: raw) {
            return parsed
        }
        return .tiles
    }

    public static func save(_ style: BoardLayoutStyle) {
        UserDefaults.standard.set(style.rawValue, forKey: defaultsKey)
        saveToSharedKeychain(style.rawValue)
    }

    private static func loadFromSharedKeychain() -> String? {
        guard let group = sharedAccessGroup else { return nil }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrAccessGroup as String: group,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func saveToSharedKeychain(_ value: String) {
        guard let group = sharedAccessGroup else { return }
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrAccessGroup as String: group,
        ]
        SecItemDelete(query as CFDictionary)

        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}
