import CoreGraphics
import Foundation

public enum DotLayout {
    public static let dotDiameter: CGFloat = 22
    public static let restSize = CGSize(width: 18, height: 34)
    public static let pillSize = CGSize(width: 264, height: 44)
    public static let panelSize = CGSize(width: 380, height: 520)
    public static let contentAnimationDuration: TimeInterval = 0.15
    public static let shrinkDelay: TimeInterval = 0.16

    public static func size(for presentation: DotPresentation) -> CGSize {
        switch presentation {
        case .rest: return restSize
        case .pill: return pillSize
        case .panel: return panelSize
        }
    }

    public static func isExpansion(from old: DotPresentation, to new: DotPresentation) -> Bool {
        rank(new) > rank(old)
    }

    public static func frame(presentation: DotPresentation, position: DotPosition, visibleFrame: CGRect) -> CGRect {
        let wanted = size(for: presentation)
        let size = CGSize(
            width: min(wanted.width, visibleFrame.width),
            height: min(wanted.height, visibleFrame.height)
        )
        let x = position.edge == .right ? visibleFrame.maxX - size.width : visibleFrame.minX
        let centerY = visibleFrame.maxY - CGFloat(position.verticalFraction) * visibleFrame.height
        let y = min(max(centerY - size.height / 2, visibleFrame.minY), visibleFrame.maxY - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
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
