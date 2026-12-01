import CoreGraphics

public enum MoonGeometry {
    private static let minimumSemiAxisRatio: CGFloat = 0.0001

    public static func litPath(illumination: Double, radius: CGFloat, center: CGPoint) -> CGPath {
        let fraction = min(max(illumination, 0), 1)
        let path = CGMutablePath()
        guard fraction > 0 else { return path }
        if fraction >= 1 {
            path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            return path
        }
        path.addArc(center: center, radius: radius, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
        let ratio = max(CGFloat(abs(1 - 2 * fraction)), minimumSemiAxisRatio)
        let transform = CGAffineTransform(translationX: center.x, y: center.y).scaledBy(x: ratio, y: 1)
        let isCrescent = fraction <= 0.5
        path.addArc(
            center: .zero,
            radius: radius,
            startAngle: -.pi / 2,
            endAngle: .pi / 2,
            clockwise: !isCrescent,
            transform: transform
        )
        path.closeSubpath()
        return path
    }
}
