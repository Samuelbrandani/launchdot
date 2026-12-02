public enum MoonTone: Equatable, Sendable {
    case wax
    case moonlight
    case eclipse

    public var color: HexColor {
        switch self {
        case .wax: return Palette.wax
        case .moonlight: return Palette.moonlight
        case .eclipse: return Palette.eclipse
        }
    }
}

public struct CraterSpot: Equatable, Sendable {
    public let dx: Double
    public let dy: Double
    public let radius: Double
}

public enum MoonCraters: Equatable, Sendable {
    case none
    case moonlight
    case eclipse

    private static let sheetRadius = 34.0

    public var spots: [CraterSpot] {
        switch self {
        case .none:
            return []
        case .moonlight:
            return [
                CraterSpot(dx: -10 / Self.sheetRadius, dy: -10 / Self.sheetRadius, radius: 6 / Self.sheetRadius),
                CraterSpot(dx: 8 / Self.sheetRadius, dy: 12 / Self.sheetRadius, radius: 4 / Self.sheetRadius)
            ]
        case .eclipse:
            return [CraterSpot(dx: -10 / Self.sheetRadius, dy: -10 / Self.sheetRadius, radius: 6 / Self.sheetRadius)]
        }
    }

    public var color: HexColor {
        switch self {
        case .none, .moonlight: return MoonPalette.crater
        case .eclipse: return MoonPalette.bloodCrater
        }
    }

    public var opacity: Float {
        switch self {
        case .none: return 0
        case .moonlight: return 0.6
        case .eclipse: return 0.7
        }
    }
}

public struct MoonDisk: Equatable, Sendable {
    public let fill: HexColor
    public let rim: HexColor?
}

public struct MoonStyle: Equatable, Sendable {
    public static let sheetCrescentInnerRatio = 18.0 / 34.0
    public static let indeterminateIllumination = (1 - sheetCrescentInnerRatio) / 2
    public static let minimumWaxing = 0.08
    public static let maximumWaxing = 0.92

    public let illumination: Double
    public let tone: MoonTone
    public let disk: MoonDisk
    public let craters: MoonCraters
    public let glowsWhileActive: Bool

    public static func resolve(_ phase: MoonPhase) -> MoonStyle {
        switch phase {
        case .new:
            return MoonStyle(
                illumination: 0,
                tone: .moonlight,
                disk: MoonDisk(fill: MoonPalette.newMoonFill, rim: MoonPalette.newMoonRim),
                craters: .none,
                glowsWhileActive: false
            )
        case .waxing(let progress):
            let illumination = progress.map { min(max($0, minimumWaxing), maximumWaxing) } ?? indeterminateIllumination
            return MoonStyle(
                illumination: illumination,
                tone: .wax,
                disk: MoonDisk(fill: MoonPalette.newMoonFill, rim: nil),
                craters: .none,
                glowsWhileActive: true
            )
        case .full:
            return MoonStyle(
                illumination: 1,
                tone: .moonlight,
                disk: MoonDisk(fill: MoonPalette.newMoonFill, rim: nil),
                craters: .moonlight,
                glowsWhileActive: false
            )
        case .blood:
            return MoonStyle(
                illumination: 1,
                tone: .eclipse,
                disk: MoonDisk(fill: MoonPalette.newMoonFill, rim: MoonPalette.bloodRim),
                craters: .eclipse,
                glowsWhileActive: false
            )
        }
    }
}
