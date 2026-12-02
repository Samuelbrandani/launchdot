import XCTest
@testable import LaunchdotCore

final class ProcessScanPerformanceTests: XCTestCase {
    func testFullScanStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let scanner = ProcessScanner()
        let seconds = PerfMeasure.medianSeconds(warmup: 3, iterations: 30) {
            _ = scanner.scan(includePorts: false)
        }
        PerfGate.check(.processScanMilliseconds, measured: seconds * 1_000)
    }
}
