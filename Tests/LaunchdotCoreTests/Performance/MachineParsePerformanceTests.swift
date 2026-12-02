import XCTest
@testable import LaunchdotCore

final class MachineParsePerformanceTests: XCTestCase {
    func testParseThroughputStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let corpus = SyntheticMachineLines.corpus
        let parsesPerRun = 50_000
        var parsed = 0
        let seconds = PerfMeasure.medianSeconds(warmup: 1, iterations: 5) {
            parsed = 0
            for index in 0..<parsesPerRun where MachineParser.parse(corpus[index % corpus.count]) != nil {
                parsed += 1
            }
        }
        XCTAssertEqual(parsed, parsesPerRun)
        PerfGate.check(.machineParseEventsPerSecond, measured: Double(parsesPerRun) / seconds)
    }
}
