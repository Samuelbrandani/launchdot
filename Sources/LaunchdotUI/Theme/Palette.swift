import AppKit
import SwiftUI

public struct HexColor: Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    public var hex: UInt32 {
        let r = UInt32((red * 255).rounded())
        let g = UInt32((green * 255).rounded())
        let b = UInt32((blue * 255).rounded())
        return (r << 16) | (g << 8) | b
    }

    public var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    public var cgColor: CGColor {
        nsColor.cgColor
    }

    public var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}

public enum Palette {
    public static let night = HexColor(hex: 0x08090D)
    public static let moonlight = HexColor(hex: 0xECEAE4)
    public static let wax = HexColor(hex: 0xF2B544)
    public static let eclipse = HexColor(hex: 0xB8322F)
    public static let muted = HexColor(hex: 0x8B8E98)
}
