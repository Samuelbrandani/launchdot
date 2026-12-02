import SwiftUI

public enum ChromeScale {
    public static let rest: CGFloat = 0.8
    public static let pill: CGFloat = 0.94
    public static let panel: CGFloat = 0.96
    public static let row: CGFloat = 0.98
}

public enum ChromeTransitionKind: Equatable, Sendable {
    case scaleAndFade(CGFloat)
    case fade
}

public enum ChromeTransition {
    public static func kind(for presentation: DotPresentation, reduceMotion: Bool) -> ChromeTransitionKind {
        guard !reduceMotion else { return .fade }
        switch presentation {
        case .rest: return .scaleAndFade(ChromeScale.rest)
        case .pill: return .scaleAndFade(ChromeScale.pill)
        case .panel: return .scaleAndFade(ChromeScale.panel)
        }
    }

    public static func rowKind(reduceMotion: Bool) -> ChromeTransitionKind {
        reduceMotion ? .fade : .scaleAndFade(ChromeScale.row)
    }

    public static func hiddenPanelScale(reduceMotion: Bool) -> CGFloat {
        reduceMotion ? 1 : ChromeScale.panel
    }
}

extension AnyTransition {
    static func chrome(_ kind: ChromeTransitionKind, anchor: UnitPoint) -> AnyTransition {
        switch kind {
        case .fade:
            return .opacity
        case .scaleAndFade(let scale):
            return .opacity.combined(with: .scale(scale: scale, anchor: anchor))
        }
    }
}
