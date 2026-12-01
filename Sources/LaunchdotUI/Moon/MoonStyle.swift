public enum MoonTone: Equatable, Sendable {
    case wax
    case moonlight
    case eclipse
}

public struct MoonStyle: Equatable, Sendable {
    public static let indeterminateIllumination = 0.3
    public static let minimumWaxing = 0.08
    public static let maximumWaxing = 0.92

    public let illumination: Double
    public let tone: MoonTone
    public let pulses: Bool

    public init(illumination: Double, tone: MoonTone, pulses: Bool) {
        self.illumination = illumination
        self.tone = tone
        self.pulses = pulses
    }

    public static func resolve(_ phase: MoonPhase) -> MoonStyle {
        switch phase {
        case .new:
            return MoonStyle(illumination: 0, tone: .moonlight, pulses: false)
        case .waxing(let progress):
            let illumination = progress.map { min(max($0, minimumWaxing), maximumWaxing) } ?? indeterminateIllumination
            return MoonStyle(illumination: illumination, tone: .wax, pulses: true)
        case .full:
            return MoonStyle(illumination: 1, tone: .moonlight, pulses: false)
        case .blood:
            return MoonStyle(illumination: 1, tone: .eclipse, pulses: false)
        }
    }
}
