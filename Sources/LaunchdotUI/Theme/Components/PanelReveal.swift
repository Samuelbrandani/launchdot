import SwiftUI

public enum PanelReveal {
    public static let originSize = CGSize(width: DotLayout.pillSize.height, height: DotLayout.pillSize.height)

    public static let surfaceFadeIn: TimeInterval = 0.06
    public static let surfaceFadeOut: TimeInterval = 0.08

    static func surfaceOpacityAnimation(isOpen: Bool, reduceMotion: Bool) -> Animation {
        if reduceMotion { return .easeInOut(duration: MotionDuration.crossfade.seconds) }
        if isOpen { return .easeOut(duration: surfaceFadeIn) }
        return .easeIn(duration: surfaceFadeOut).delay(MotionSpring.panelClose.token.duration - surfaceFadeOut)
    }

    public static func progress(isOpen: Bool, reduceMotion: Bool) -> CGFloat {
        isOpen || reduceMotion ? 1 : 0
    }

    public static func frame(progress: CGFloat, in rect: CGRect, edge: ScreenEdge) -> CGRect {
        let width = max(interpolate(originSize.width, rect.width, progress), 0)
        let height = max(interpolate(originSize.height, rect.height, progress), 0)
        let gap = DotLayout.panelEdgeGap
        let originX: CGFloat
        switch edge {
        case .right:
            originX = interpolate(rect.maxX + gap, rect.maxX, progress) - width
        case .left:
            originX = interpolate(rect.minX - gap, rect.minX, progress)
        }
        return CGRect(x: originX, y: rect.midY - height / 2, width: width, height: height)
    }

    public static func cornerRadius(progress: CGFloat) -> CGFloat {
        max(interpolate(originSize.height / 2, Radius.panel, min(max(progress, 0), 1)), 0)
    }

    private static func interpolate(_ from: CGFloat, _ to: CGFloat, _ progress: CGFloat) -> CGFloat {
        from + (to - from) * progress
    }
}

public struct PanelRevealShape: Shape {
    public var progress: CGFloat
    public let edge: ScreenEdge

    public init(progress: CGFloat, edge: ScreenEdge) {
        self.progress = progress
        self.edge = edge
    }

    public var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    public func path(in rect: CGRect) -> Path {
        Path(
            roundedRect: PanelReveal.frame(progress: progress, in: rect, edge: edge),
            cornerRadius: PanelReveal.cornerRadius(progress: progress),
            style: .continuous
        )
    }
}

public enum PanelStagger {
    public static let firstDelay: TimeInterval = 0.12
    public static let step: TimeInterval = 0.035
    public static let entryOffset: CGFloat = 6
    public static let exitDuration: TimeInterval = 0.08

    public static func delay(forSectionAt index: Int, isOpen: Bool, reduceMotion: Bool) -> TimeInterval {
        guard isOpen, !reduceMotion else { return 0 }
        return firstDelay + Double(index) * step
    }

    public static func offset(isOpen: Bool, reduceMotion: Bool) -> CGFloat {
        isOpen || reduceMotion ? 0 : entryOffset
    }

    static func animation(forSectionAt index: Int, isOpen: Bool, reduceMotion: Bool) -> Animation {
        guard isOpen else { return .easeIn(duration: exitDuration) }
        guard !reduceMotion else { return .easeInOut(duration: MotionDuration.crossfade.seconds) }
        return MotionSpring.row.token.animation.delay(delay(forSectionAt: index, isOpen: isOpen, reduceMotion: reduceMotion))
    }
}

struct PanelSectionReveal: ViewModifier {
    let index: Int
    let isOpen: Bool
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isOpen ? 1 : 0)
            .offset(y: PanelStagger.offset(isOpen: isOpen, reduceMotion: reduceMotion))
            .animation(PanelStagger.animation(forSectionAt: index, isOpen: isOpen, reduceMotion: reduceMotion), value: isOpen)
    }
}

extension View {
    func panelSectionReveal(index: Int, isOpen: Bool, reduceMotion: Bool) -> some View {
        modifier(PanelSectionReveal(index: index, isOpen: isOpen, reduceMotion: reduceMotion))
    }
}
