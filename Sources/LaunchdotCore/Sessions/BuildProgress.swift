import Foundation

public enum BuildProgress {
    public static let startFraction = 0.1
    public static let ceiling = 0.9
    public static let stepRetention = 0.6
    public static let quantum = 0.05
    static let roundingTolerance = 1e-9

    public static func fraction(steps: Int) -> Double {
        let remaining = (ceiling - startFraction) * pow(stepRetention, Double(max(steps, 0)))
        let raw = ceiling - remaining
        let quanta = Int(((raw / quantum) + roundingTolerance).rounded(.down))
        return Double(min(quanta, maximumQuanta)) * quantum
    }

    private static var maximumQuanta: Int {
        Int(((ceiling / quantum) - roundingTolerance).rounded(.up)) - 1
    }
}
