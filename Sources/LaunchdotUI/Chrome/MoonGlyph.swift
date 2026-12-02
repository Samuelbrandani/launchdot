enum MoonGlyph: Hashable {
    case halfMoon
    case crescent
    case disc
    case alert

    init(phase: MoonPhase) {
        switch phase {
        case .new: self = .halfMoon
        case .waxing: self = .crescent
        case .full: self = .disc
        case .blood: self = .alert
        }
    }

    var isTemplate: Bool {
        self != .alert
    }

    var accessibilityLabel: String {
        switch self {
        case .halfMoon: return "Launchdot: idle"
        case .crescent: return "Launchdot: building"
        case .disc: return "Launchdot: running"
        case .alert: return "Launchdot: failed"
        }
    }
}
