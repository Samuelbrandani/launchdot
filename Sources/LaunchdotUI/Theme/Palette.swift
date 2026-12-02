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
        nsColor(alpha: 1)
    }

    public var cgColor: CGColor {
        nsColor.cgColor
    }

    public var color: Color {
        color(opacity: 1)
    }

    public func nsColor(alpha: CGFloat) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    public func cgColor(alpha: CGFloat) -> CGColor {
        nsColor(alpha: alpha).cgColor
    }

    public func color(opacity: Double) -> Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

public enum Palette {
    public static let night = HexColor(hex: 0x08090D)
    public static let moonlight = HexColor(hex: 0xECEAE4)
    public static let wax = HexColor(hex: 0xF2B544)
    public static let eclipse = HexColor(hex: 0xB8322F)
    public static let muted = HexColor(hex: 0x8B8E98)
    public static let faint = HexColor(hex: 0x5A5E6A)
    public static let line = HexColor(hex: 0x2A2E3A)
    public static let shadow = HexColor(hex: 0x000000)
}

public enum MoonPalette {
    public static let newMoonFill = HexColor(hex: 0x141722)
    public static let newMoonRim = HexColor(hex: 0x3A3F4D)
    public static let crater = HexColor(hex: 0xCFC9BC)
    public static let halo = HexColor(hex: 0xE9E4D8)
    public static let litHighlight = HexColor(hex: 0xFBF9F4)
    public static let litMid = HexColor(hex: 0xE4DFD3)
    public static let litShade = HexColor(hex: 0xBDB7AA)
    public static let bloodRim = HexColor(hex: 0xE5484D)
    public static let bloodCrater = HexColor(hex: 0x8E2523)
}

public enum SurfacePalette {
    public static let chrome = HexColor(hex: 0x161A1F)
    public static let chromeBorder = HexColor(hex: 0x2E343C)
    public static let control = HexColor(hex: 0x262C34)
    public static let controlBorder = HexColor(hex: 0x333A43)
    public static let row = HexColor(hex: 0x1F242B)
}

public enum SurfaceOpacity {
    public static let pill = 0.96
    public static let panel = 0.97
    public static let activeRowStroke = 0.16
    public static let logErrorBackground: CGFloat = 0.28
}
