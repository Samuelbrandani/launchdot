import SwiftUI

public enum MotionIntent: CaseIterable, Sendable {
    case expand
    case collapse
    case panelOpen
    case panelClose
    case press
    case rowChange
    case valueChange
    case phaseMorph
    case progressStep
    case craterFade
    case failurePulse
    case glowFade
    case glowLoop

    public static func presentationChange(from old: DotPresentation, to new: DotPresentation) -> MotionIntent {
        if new == .panel { return .panelOpen }
        if old == .panel { return .panelClose }
        return DotLayout.isExpansion(from: old, to: new) ? .expand : .collapse
    }
}

public enum MotionTreatment: Equatable, Sendable {
    case spring(MotionSpring)
    case curve(MotionDuration, MotionCurve)
    case crossfade
    case instant

    public var animation: Animation? {
        switch self {
        case .spring(let spring):
            return spring.token.animation
        case .curve(let duration, let curve):
            let points = curve.points
            return .timingCurve(Double(points.x1), Double(points.y1), Double(points.x2), Double(points.y2), duration: duration.seconds)
        case .crossfade:
            return .easeInOut(duration: MotionDuration.crossfade.seconds)
        case .instant:
            return nil
        }
    }
}

public enum MotionPolicy {
    public static func treatment(for intent: MotionIntent, reduceMotion: Bool) -> MotionTreatment {
        reduceMotion ? reduced(intent) : full(intent)
    }

    private static func full(_ intent: MotionIntent) -> MotionTreatment {
        switch intent {
        case .expand: return .spring(.expand)
        case .collapse: return .spring(.collapse)
        case .panelOpen: return .spring(.panelOpen)
        case .panelClose: return .spring(.panelClose)
        case .rowChange: return .spring(.row)
        case .press: return .curve(.press, .standard)
        case .valueChange: return .curve(.progressStep, .standard)
        case .phaseMorph: return .curve(.phaseMorph, .emphasized)
        case .progressStep: return .curve(.progressStep, .standard)
        case .craterFade: return .curve(.craterFade, .standard)
        case .failurePulse: return .curve(.failurePulse, .emphasized)
        case .glowFade: return .curve(.glowFade, .standard)
        case .glowLoop: return .curve(.glowCycle, .glow)
        }
    }

    private static func reduced(_ intent: MotionIntent) -> MotionTreatment {
        switch intent {
        case .press, .failurePulse, .glowLoop:
            return .instant
        case .expand, .collapse, .panelOpen, .panelClose, .rowChange, .valueChange, .phaseMorph, .progressStep, .craterFade, .glowFade:
            return .crossfade
        }
    }
}
