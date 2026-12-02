import XCTest
@testable import LaunchdotCore

final class ProcessScannerPerformanceTests: XCTestCase {
    private static let defaultBudgetMilliseconds = 5.0
    private static let budgetEnvironmentKey = "LAUNCHDOT_SCAN_BUDGET_MS"
    private static let iterations = 50

    private var budgetMilliseconds: Double {
        ProcessInfo.processInfo.environment[Self.budgetEnvironmentKey].flatMap(Double.init) ?? Self.defaultBudgetMilliseconds
    }

    private func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    func testFullScanAverageStaysUnderBudget() {
        let scanner = ProcessScanner()
        _ = scanner.scan(includePorts: false)
        let elapsed = ContinuousClock().measure {
            for _ in 0..<Self.iterations {
                _ = scanner.scan(includePorts: false)
            }
        }
        let average = milliseconds(elapsed) / Double(Self.iterations)
        XCTAssertLessThan(average, budgetMilliseconds, "average full scan took \(average) ms")
    }

    func testFullScanMeasured() {
        let scanner = ProcessScanner()
        measure(metrics: [XCTClockMetric()]) {
            _ = scanner.scan(includePorts: false)
        }
    }

    func testFullScanWithPortsMeasured() {
        let scanner = ProcessScanner()
        measure(metrics: [XCTClockMetric()]) {
            _ = scanner.scan(includePorts: true)
        }
    }
}
