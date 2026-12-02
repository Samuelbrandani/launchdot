import XCTest
@testable import LaunchdotCore

final class SignpostOverheadPerformanceTests: XCTestCase {
    func testIntervalOverheadStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let intervalsPerRun = 200_000
        let seconds = PerfMeasure.medianSeconds(warmup: 1, iterations: 5) {
            for _ in 0..<intervalsPerRun {
                Signposts.intervalSync(.logBatch) {}
            }
        }
        PerfGate.check(.signpostOverheadMicroseconds, measured: seconds * 1_000_000 / Double(intervalsPerRun))
    }
}
