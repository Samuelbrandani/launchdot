import CoreGraphics
import Foundation

public struct ChromeInsets: Equatable, Sendable {
    public static let zero = ChromeInsets(screenSide: 0, innerSide: 0, vertical: 0)

    public let screenSide: CGFloat
    public let innerSide: CGFloat
    public let vertical: CGFloat

    public var horizontal: CGFloat {
        screenSide + innerSide
    }
}

public enum DotLayout {
    public static let dotDiameter: CGFloat = 30
    public static let restHitMargin: CGFloat = 7
    public static let restVerticalMargin: CGFloat = 6
    public static let restSize = CGSize(width: dotDiameter / 2 + restHitMargin, height: dotDiameter + restVerticalMargin * 2)
    public static let pillSize = CGSize(width: 372, height: 52)
    public static let panelSize = CGSize(width: 360, height: 520)
    public static let panelEdgeGap: CGFloat = 24
    public static let contentAnimationDuration: TimeInterval = 0.15
    public static let frameSlack: TimeInterval = 1.0 / 60
    public static let shrinkDelay: TimeInterval = max(
        MotionSpring.collapse.token.settlingDuration,
        MotionSpring.panelClose.token.settlingDuration
    ) + frameSlack

    public static func contentSize(for presentation: DotPresentation) -> CGSize {
        switch presentation {
        case .rest: return restSize
        case .pill: return pillSize
        case .panel: return panelSize
        }
    }

    public static func insets(for presentation: DotPresentation) -> ChromeInsets {
        switch presentation {
        case .rest:
            return .zero
        case .pill:
            return ChromeInsets(screenSide: 0, innerSide: ShadowToken.pill.blur, vertical: ShadowToken.pill.verticalReach)
        case .panel:
            return ChromeInsets(screenSide: panelEdgeGap, innerSide: ShadowToken.panel.blur, vertical: ShadowToken.panel.verticalReach)
        }
    }

    public static func size(for presentation: DotPresentation) -> CGSize {
        let content = contentSize(for: presentation)
        let insets = insets(for: presentation)
        return CGSize(width: content.width + insets.horizontal, height: content.height + insets.vertical * 2)
    }

    public static func isExpansion(from old: DotPresentation, to new: DotPresentation) -> Bool {
        rank(new) > rank(old)
    }

    public static func contentFrame(presentation: DotPresentation, position: DotPosition, visibleFrame: CGRect) -> CGRect {
        let wanted = contentSize(for: presentation)
        let gap = insets(for: presentation).screenSide
        let size = CGSize(
            width: min(wanted.width, visibleFrame.width - gap),
            height: min(wanted.height, visibleFrame.height)
        )
        let x = position.edge == .right ? visibleFrame.maxX - gap - size.width : visibleFrame.minX + gap
        let centerY = visibleFrame.maxY - CGFloat(position.verticalFraction) * visibleFrame.height
        let y = min(max(centerY - size.height / 2, visibleFrame.minY), visibleFrame.maxY - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    public static func frame(presentation: DotPresentation, position: DotPosition, visibleFrame: CGRect) -> CGRect {
        let content = contentFrame(presentation: presentation, position: position, visibleFrame: visibleFrame)
        let insets = insets(for: presentation)
        let leading = position.edge == .right ? insets.innerSide : insets.screenSide
        return CGRect(
            x: content.minX - leading,
            y: content.minY - insets.vertical,
            width: content.width + insets.horizontal,
            height: content.height + insets.vertical * 2
        )
    }

    public static func contentRect(presentation: DotPresentation, edge: ScreenEdge, windowSize: CGSize) -> CGRect {
        let insets = insets(for: presentation)
        let leading = edge == .right ? insets.innerSide : insets.screenSide
        return CGRect(
            x: leading,
            y: insets.vertical,
            width: max(windowSize.width - insets.horizontal, 0),
            height: max(windowSize.height - insets.vertical * 2, 0)
        )
    }

    public static func isInShadowRoom(_ point: CGPoint, presentation: DotPresentation, edge: ScreenEdge, windowSize: CGSize) -> Bool {
        let window = CGRect(origin: .zero, size: windowSize)
        let content = contentRect(presentation: presentation, edge: edge, windowSize: windowSize)
        return window.contains(point) && !content.contains(point)
    }

    public static func position(forPointer pointer: CGPoint, in visibleFrame: CGRect) -> DotPosition {
        let edge: ScreenEdge = pointer.x < visibleFrame.midX ? .left : .right
        let halfHeight = restSize.height / 2
        let y = min(max(pointer.y, visibleFrame.minY + halfHeight), visibleFrame.maxY - halfHeight)
        let fraction = Double((visibleFrame.maxY - y) / visibleFrame.height)
        return DotPosition(edge: edge, verticalFraction: fraction)
    }

    private static func rank(_ presentation: DotPresentation) -> Int {
        switch presentation {
        case .rest: return 0
        case .pill: return 1
        case .panel: return 2
        }
    }
}
