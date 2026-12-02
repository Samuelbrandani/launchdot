import Foundation

extension Duration {
    var seconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

enum PerfMeasure {
    static func medianSeconds(warmup: Int = 1, iterations: Int, _ body: () throws -> Void) rethrows -> Double {
        for _ in 0..<warmup {
            try body()
        }
        var samples: [Double] = []
        for _ in 0..<iterations {
            let startedAt = ContinuousClock.now
            try body()
            samples.append(startedAt.duration(to: .now).seconds)
        }
        return median(samples)
    }

    static func median(_ values: [Double]) -> Double {
        precondition(!values.isEmpty)
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }
}
