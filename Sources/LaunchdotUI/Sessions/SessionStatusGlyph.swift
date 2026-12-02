import LaunchdotCore
import SwiftUI

enum SessionPalette {
    static let moonlight = color(0xECEAE4)
    static let wax = color(0xF2B544)
    static let eclipse = color(0xB8322F)
    static let muted = color(0x8B8E98)
    static let selection = color(0xECEAE4).opacity(0.08)

    private static func color(_ hex: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

struct SessionStatusGlyph: View {
    private static let waxingBaseThickness = 0.3
    private static let waxingProgressSpan = 0.5

    let phase: MoonPhase
    let label: String
    var size: CGFloat = 14

    var body: some View {
        Canvas { context, canvasSize in
            let rect = CGRect(origin: .zero, size: canvasSize).insetBy(dx: 1, dy: 1)
            let disc = Path(ellipseIn: rect)
            switch phase {
            case .new:
                context.stroke(disc, with: .color(SessionPalette.muted), lineWidth: 1.2)
            case .full:
                context.fill(disc, with: .color(SessionPalette.moonlight))
            case .blood:
                context.fill(disc, with: .color(SessionPalette.eclipse))
            case .waxing(let progress):
                context.stroke(disc, with: .color(SessionPalette.muted), lineWidth: 1)
                let clamped = min(max(progress ?? 0, 0), 1)
                let thickness = Self.waxingBaseThickness + Self.waxingProgressSpan * clamped
                let cutter = Path(ellipseIn: rect.offsetBy(dx: -rect.width * thickness, dy: 0))
                context.fill(disc.subtracting(cutter), with: .color(SessionPalette.wax))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(label)
    }
}
