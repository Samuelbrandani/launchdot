import XCTest
@testable import LaunchdotCore

final class RingBufferPerformanceTests: XCTestCase {
    private let lines = (0..<1_000).map { "flutter: line \($0)" }

    func testAppendThroughputStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let appendsPerRun = 2_000_000
        var buffer = RingBuffer<String>(capacity: PerfWorkload.historyCapacity)
        let seconds = PerfMeasure.medianSeconds(warmup: 1, iterations: 5) {
            for index in 0..<appendsPerRun {
                buffer.append(lines[index % lines.count])
            }
        }
        XCTAssertEqual(buffer.count, PerfWorkload.historyCapacity)
        PerfGate.check(.ringBufferAppendsPerSecond, measured: Double(appendsPerRun) / seconds)
    }

    func testPanelSnapshotLatencyStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let panelLines = 500
        var buffer = RingBuffer<String>(capacity: PerfWorkload.historyCapacity)
        buffer.append(contentsOf: (0..<(PerfWorkload.historyCapacity + PerfWorkload.historyCapacity / 2)).map { "line \($0)" })
        var snapshotSize = 0
        let seconds = PerfMeasure.medianSeconds(warmup: 5, iterations: 50) {
            snapshotSize = buffer.suffix(panelLines).count
        }
        XCTAssertEqual(snapshotSize, panelLines)
        PerfGate.check(.ringBufferSnapshotMicroseconds, measured: seconds * 1_000_000)
    }
}
