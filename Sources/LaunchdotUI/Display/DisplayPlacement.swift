public enum DisplayPlacement: Codable, Hashable, Sendable {
    case specific(displayUUID: String)
    case main
    case mouse
    case focusedWindow
}

public enum DisplayPlacementMode: String, CaseIterable, Sendable {
    case specific
    case main
    case mouse
    case focusedWindow

    public var title: String {
        switch self {
        case .specific: return "Specific display"
        case .main: return "Main display"
        case .mouse: return "Display with the mouse"
        case .focusedWindow: return "Display with the focused window"
        }
    }
}

extension DisplayPlacement {
    public var mode: DisplayPlacementMode {
        switch self {
        case .specific: return .specific
        case .main: return .main
        case .mouse: return .mouse
        case .focusedWindow: return .focusedWindow
        }
    }

    public var specificUUID: String? {
        if case .specific(let uuid) = self { return uuid }
        return nil
    }

    public init(mode: DisplayPlacementMode, specificUUID: String) {
        switch mode {
        case .specific: self = .specific(displayUUID: specificUUID)
        case .main: self = .main
        case .mouse: self = .mouse
        case .focusedWindow: self = .focusedWindow
        }
    }
}
