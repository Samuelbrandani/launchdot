import CoreGraphics

public enum MoonYAxis: Sendable {
    case up
    case down
}

public enum MoonGeometry {
    public static let haloReach: CGFloat = 1.42
    private static let minimumSemiAxisRatio: CGFloat = 0.0001
    private static let sheetRadius: CGFloat = 34
    private static let sheetRimWidth: CGFloat = 2

    public static func rimWidth(radius: CGFloat) -> CGFloat {
        max(1, radius * sheetRimWidth / sheetRadius)
    }

    public static func litPath(illumination: Double, radius: CGFloat, center: CGPoint, on edge: ScreenEdge = .left) -> CGPath {
        let fraction = min(max(illumination, 0), 1)
        let mirror = transform(on: edge, center: center)
        let path = CGMutablePath()
        path.addArc(center: center, radius: radius, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true, transform: mirror)
        let ratio = max(CGFloat(abs(1 - 2 * fraction)), minimumSemiAxisRatio)
        let terminator = CGAffineTransform(translationX: center.x, y: center.y)
            .scaledBy(x: ratio, y: 1)
            .concatenating(mirror)
        path.addArc(center: .zero, radius: radius, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: fraction > 0.5, transform: terminator)
        path.closeSubpath()
        return path
    }

    public static func craterPath(
        _ craters: MoonCraters,
        radius: CGFloat,
        center: CGPoint,
        on edge: ScreenEdge = .left,
        yAxis: MoonYAxis = .up
    ) -> CGPath {
        let mirror = transform(on: edge, center: center)
        let ySign: CGFloat = yAxis == .up ? -1 : 1
        let path = CGMutablePath()
        for spot in craters.spots {
            let spotRadius = CGFloat(spot.radius) * radius
            let spotCenter = CGPoint(x: center.x + CGFloat(spot.dx) * radius, y: center.y + ySign * CGFloat(spot.dy) * radius)
            let rect = CGRect(x: spotCenter.x - spotRadius, y: spotCenter.y - spotRadius, width: spotRadius * 2, height: spotRadius * 2)
            path.addEllipse(in: rect, transform: mirror)
        }
        return path
    }

    static func transform(on edge: ScreenEdge, center: CGPoint) -> CGAffineTransform {
        edge == .right ? CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: center.x * 2, ty: 0) : .identity
    }
}
