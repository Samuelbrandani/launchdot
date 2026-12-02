import Foundation

public enum HotkeyIssue: Equatable, Sendable {
    case invalid
    case duplicate(of: ShortcutAction)
    case registrationFailed(status: Int32)

    public static let hotKeyExistsStatus: Int32 = -9878

    public var message: String {
        switch self {
        case .invalid:
            "Use at least one of ⌘, ⌥ or ⌃, or a function key."
        case .duplicate(let other):
            "Already used by “\(other.title)”."
        case .registrationFailed(let status):
            status == Self.hotKeyExistsStatus
                ? "Already in use by another app or the system."
                : "Could not register (error \(status))."
        }
    }
}

@MainActor
public protocol HotkeyRegistrar: AnyObject {
    func register(id: UInt32, shortcut: Shortcut) -> Int32
    func unregister(id: UInt32)
}

@MainActor
public final class HotkeyRegistry {
    private let registrar: any HotkeyRegistrar
    private var registeredIDs: [UInt32] = []

    public init(registrar: any HotkeyRegistrar) {
        self.registrar = registrar
    }

    public func apply(_ bindings: [ShortcutAction: Shortcut]) -> [ShortcutAction: HotkeyIssue] {
        for id in registeredIDs {
            registrar.unregister(id: id)
        }
        registeredIDs.removeAll()

        var issues: [ShortcutAction: HotkeyIssue] = [:]
        var owners: [Shortcut: ShortcutAction] = [:]

        for action in ShortcutAction.allCases {
            guard let shortcut = bindings[action] else { continue }
            guard shortcut.isValidGlobalBinding else {
                issues[action] = .invalid
                continue
            }
            if let owner = owners[shortcut] {
                issues[action] = .duplicate(of: owner)
                continue
            }
            let status = registrar.register(id: action.hotkeyID, shortcut: shortcut)
            guard status == 0 else {
                issues[action] = .registrationFailed(status: status)
                continue
            }
            owners[shortcut] = action
            registeredIDs.append(action.hotkeyID)
        }
        return issues
    }
}
