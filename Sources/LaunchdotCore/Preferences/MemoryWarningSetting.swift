import Foundation

public enum MemoryWarningSetting {
    public static let percentRange = 10...90
    public static let percentStep = 5

    public static func percent(fromFraction fraction: Double) -> Int {
        clamp(Int((fraction * 100).rounded()))
    }

    public static func fraction(fromPercent percent: Int) -> Double {
        Double(clamp(percent)) / 100
    }

    private static func clamp(_ percent: Int) -> Int {
        min(max(percent, percentRange.lowerBound), percentRange.upperBound)
    }
}
