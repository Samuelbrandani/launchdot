import Foundation

public struct ShortcutModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let command = ShortcutModifiers(rawValue: 1 << 8)
    public static let shift = ShortcutModifiers(rawValue: 1 << 9)
    public static let option = ShortcutModifiers(rawValue: 1 << 11)
    public static let control = ShortcutModifiers(rawValue: 1 << 12)
}

public enum KeyCode {
    public static let l: UInt32 = 37
    public static let delete: UInt32 = 51
    public static let escape: UInt32 = 53
    public static let forwardDelete: UInt32 = 117
}

public struct Shortcut: Codable, Hashable, Sendable {
    public let keyCode: UInt32
    public let modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public init(keyCode: UInt32, modifiers: ShortcutModifiers) {
        self.init(keyCode: keyCode, modifiers: modifiers.rawValue)
    }

    public var modifierSet: ShortcutModifiers {
        ShortcutModifiers(rawValue: modifiers)
    }

    public static let defaultOpenPanel = Shortcut(keyCode: KeyCode.l, modifiers: [.command, .option])
}

public enum ShortcutAction: String, Codable, CaseIterable, Sendable {
    case openPanel
    case reloadActive
    case restartActive
    case runLast

    public var hotkeyID: UInt32 {
        switch self {
        case .openPanel: 1
        case .reloadActive: 2
        case .restartActive: 3
        case .runLast: 4
        }
    }

    public init?(hotkeyID: UInt32) {
        guard let match = Self.allCases.first(where: { $0.hotkeyID == hotkeyID }) else { return nil }
        self = match
    }

    public var title: String {
        switch self {
        case .openPanel: "Open panel"
        case .reloadActive: "Hot reload active session"
        case .restartActive: "Hot restart active session"
        case .runLast: "Run last"
        }
    }
}

private enum ShortcutPreferenceName: String {
    case bindings = "shortcuts.bindings"
}

public enum ShortcutPreferences {
    public static let bindings = PreferenceKey<[ShortcutAction: Shortcut]>(
        name: ShortcutPreferenceName.bindings.rawValue,
        defaultValue: [.openPanel: .defaultOpenPanel]
    )
}
