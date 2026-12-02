import SwiftUI

struct MoonGlyphView: View {
    let phase: MoonPhase
    let label: String
    var size: CGFloat = ChromeMetrics.rowMoonSide

    var body: some View {
        Canvas { context, canvasSize in
            let style = MoonStyle.resolve(phase)
            let outer = min(canvasSize.width, canvasSize.height) / 2
            let rimWidth = MoonGeometry.rimWidth(radius: outer)
            let radius = outer - rimWidth / 2
            let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
            let disc = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            context.fill(disc, with: .color(style.disk.fill.color))
            context.fill(
                Path(MoonGeometry.litPath(illumination: style.illumination, radius: radius, center: center)),
                with: .color(style.tone.color.color)
            )
            if style.craters != .none {
                context.fill(
                    Path(MoonGeometry.craterPath(style.craters, radius: radius, center: center, yAxis: .down)),
                    with: .color(style.craters.color.color(opacity: Double(style.craters.opacity)))
                )
            }
            if let rim = style.disk.rim {
                context.stroke(disc, with: .color(rim.color), lineWidth: rimWidth)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(label)
    }
}
