enum MoonGlyph: Equatable {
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
}
