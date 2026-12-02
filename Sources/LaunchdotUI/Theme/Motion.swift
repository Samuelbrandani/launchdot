import QuartzCore
import SwiftUI

public enum MotionBudget {
    public static let hoverExpansion: TimeInterval = 0.15
}

public struct CurvePoints: Equatable, Sendable {
    public let x1: Float
    public let y1: Float
    public let x2: Float
    public let y2: Float
}

public enum MotionCurve: Equatable, Sendable {
    case standard
    case emphasized
    case glow

    public var points: CurvePoints {
        switch self {
        case .standard: return CurvePoints(x1: 0.2, y1: 0, x2: 0, y2: 1)
        case .emphasized: return CurvePoints(x1: 0.3, y1: 0, x2: 0.1, y2: 1)
        case .glow: return CurvePoints(x1: 0.42, y1: 0, x2: 0.58, y2: 1)
        }
    }

    public var timingFunction: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: points.x1, points.y1, points.x2, points.y2)
    }
}

public enum MotionDuration: CaseIterable, Sendable {
    case press
    case crossfade
    case glowFade
    case craterFade
    case progressStep
    case phaseMorph
    case failurePulse
    case glowCycle

    public var seconds: TimeInterval {
        switch self {
        case .press: return 0.08
        case .crossfade: return 0.14
        case .glowFade: return 0.3
        case .craterFade: return 0.28
        case .progressStep: return 0.32
        case .phaseMorph: return 0.48
        case .failurePulse: return 0.64
        case .glowCycle: return 4
        }
    }
}

public struct SpringToken: Equatable, Sendable {
    public let duration: TimeInterval
    public let bounce: Double

    public var spring: Spring {
        Spring(duration: duration, bounce: bounce)
    }

    public var settlingDuration: TimeInterval {
        spring.settlingDuration
    }

    public var animation: Animation {
        .spring(spring)
    }
}

public enum MotionSpring: CaseIterable, Sendable {
    case expand
    case collapse
    case panelOpen
    case panelClose
    case row

    public var token: SpringToken {
        switch self {
        case .expand: return SpringToken(duration: 0.06, bounce: 0)
        case .collapse: return SpringToken(duration: 0.1, bounce: 0)
        case .panelOpen: return SpringToken(duration: 0.26, bounce: 0.14)
        case .panelClose: return SpringToken(duration: 0.16, bounce: 0)
        case .row: return SpringToken(duration: 0.24, bounce: 0.1)
        }
    }
}
