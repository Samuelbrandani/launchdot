import Foundation

enum CoordinateFormatting {
    static func string(_ value: Double) -> String {
        String(format: "%.6f", value)
    }
}
