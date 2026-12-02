import CoreGraphics
import Foundation

public enum MoonGlow {
    public static let restingOpacity: Float = 0.55
    public static let peakOpacity: Float = 0.85
    public static let peakAlpha: CGFloat = 0.18
    public static let plateau: Float = 0.57

    public static func tint(for tone: MoonTone) -> HexColor {
        switch tone {
        case .wax: return Palette.wax
        case .moonlight: return MoonPalette.halo
        case .eclipse: return Palette.eclipse
        }
    }

    static func colors(for tone: MoonTone) -> [CGColor] {
        let glow = tint(for: tone)
        return [glow.cgColor(alpha: peakAlpha), glow.cgColor(alpha: peakAlpha), glow.cgColor(alpha: 0)]
    }

    static let locations: [NSNumber] = [0, NSNumber(value: plateau), 1]
}

public enum MoonPulse {
    public static let peakScale = 1.12
    public static let peakTime: NSNumber = 0.35
}
