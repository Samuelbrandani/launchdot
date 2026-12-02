import XCTest

final class PerfBudgetsTests: XCTestCase {
    private let budgets = PerfBudgets(
        tolerance: 0.2,
        metrics: [
            PerfBudget(id: .logIngestionLinesPerSecond, direction: .higherIsBetter, value: 100, unit: "lines/s"),
            PerfBudget(id: .processScanMilliseconds, direction: .lowerIsBetter, value: 100, unit: "ms")
        ]
    )

    func testHigherIsBetterPassesWithinTolerance() throws {
        XCTAssertTrue(try budgets.verdict(.logIngestionLinesPerSecond, measured: 85).passed)
        XCTAssertTrue(try budgets.verdict(.logIngestionLinesPerSecond, measured: 250).passed)
    }

    func testHigherIsBetterFailsBeyondTolerance() throws {
        let verdict = try budgets.verdict(.logIngestionLinesPerSecond, measured: 75)
        XCTAssertFalse(verdict.passed)
        XCTAssertEqual(verdict.limit, 80, accuracy: 0.0001)
    }

    func testLowerIsBetterPassesWithinTolerance() throws {
        XCTAssertTrue(try budgets.verdict(.processScanMilliseconds, measured: 115).passed)
        XCTAssertTrue(try budgets.verdict(.processScanMilliseconds, measured: 3).passed)
    }

    func testLowerIsBetterFailsBeyondTolerance() throws {
        let verdict = try budgets.verdict(.processScanMilliseconds, measured: 125)
        XCTAssertFalse(verdict.passed)
        XCTAssertEqual(verdict.limit, 120, accuracy: 0.0001)
    }

    func testRunnerFactorWidensBothDirections() throws {
        let slow = try budgets.verdict(.processScanMilliseconds, measured: 230, runnerFactor: 2)
        XCTAssertTrue(slow.passed)
        XCTAssertEqual(slow.limit, 240, accuracy: 0.0001)
        let throughput = try budgets.verdict(.logIngestionLinesPerSecond, measured: 41, runnerFactor: 2)
        XCTAssertTrue(throughput.passed)
        XCTAssertEqual(throughput.limit, 40, accuracy: 0.0001)
        XCTAssertFalse(try budgets.verdict(.processScanMilliseconds, measured: 230).passed)
    }

    func testRunnerFactorLeavesResourceMetricsStrict() throws {
        let resource = PerfBudgets(
            tolerance: 0.2,
            metrics: [PerfBudget(id: .idleFootprintMegabytes, direction: .lowerIsBetter, value: 60, unit: "MB")]
        )
        let verdict = try resource.verdict(.idleFootprintMegabytes, measured: 80, runnerFactor: 3)
        XCTAssertFalse(verdict.passed)
        XCTAssertEqual(verdict.limit, 72, accuracy: 0.0001)
    }

    func testRunnerFactorIgnoresMissingInvalidAndShrinkingValues() {
        XCTAssertEqual(PerfBudgets.runnerFactor(environment: [:]), 1)
        XCTAssertEqual(PerfBudgets.runnerFactor(environment: [PerfBudgets.runnerFactorKey: "fast"]), 1)
        XCTAssertEqual(PerfBudgets.runnerFactor(environment: [PerfBudgets.runnerFactorKey: "0.5"]), 1)
        XCTAssertEqual(PerfBudgets.runnerFactor(environment: [PerfBudgets.runnerFactorKey: "2"]), 2)
    }

    func testZeroBudgetAllowsOnlyZero() throws {
        let strict = PerfBudgets(
            tolerance: 0.2,
            metrics: [PerfBudget(id: .idleBackgroundIntervals, direction: .lowerIsBetter, value: 0, unit: "intervals")]
        )
        XCTAssertTrue(try strict.verdict(.idleBackgroundIntervals, measured: 0).passed)
        XCTAssertFalse(try strict.verdict(.idleBackgroundIntervals, measured: 1).passed)
    }

    func testMissingBudgetThrows() {
        XCTAssertThrowsError(try budgets.verdict(.projectScanMilliseconds, measured: 1)) { error in
            XCTAssertEqual(error as? PerfBudgetError, .missingBudget(.projectScanMilliseconds))
        }
    }

    func testShippedBudgetsCoverEveryMetric() throws {
        let shipped = try PerfBudgets.load()
        XCTAssertEqual(shipped.tolerance, 0.2, accuracy: 0.0001)
        for metric in PerfMetricID.allCases {
            XCTAssertNoThrow(try shipped.budget(for: metric), "missing budget for \(metric.rawValue)")
        }
        XCTAssertEqual(shipped.metrics.count, PerfMetricID.allCases.count)
    }

    func testUnknownMetricIsRejected() {
        let json = #"{"tolerance":0.2,"metrics":[{"id":"bogus","direction":"lowerIsBetter","value":1,"unit":"ms"}]}"#
        XCTAssertThrowsError(try JSONDecoder().decode(PerfBudgets.self, from: Data(json.utf8)))
    }

    func testMedianOfOddAndEvenCounts() {
        XCTAssertEqual(PerfMeasure.median([5, 1, 3]), 3)
        XCTAssertEqual(PerfMeasure.median([4, 1, 3, 2]), 2.5)
    }
}
