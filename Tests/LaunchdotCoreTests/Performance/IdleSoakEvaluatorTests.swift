import XCTest
@testable import LaunchdotCore

final class IdleSoakEvaluatorTests: XCTestCase {
    private func snapshot(
        footprintMegabytes: UInt64 = 40,
        wakeups: UInt64,
        launchCount: Int = 1,
        logBatches: Int = 0
    ) -> TelemetrySnapshot {
        let intervals = SignpostName.allCases.map { name -> IntervalEntry in
            switch name {
            case .launch:
                return IntervalEntry(name: name, statistics: IntervalStatistics(count: launchCount, totalNanoseconds: 180_000_000, maxNanoseconds: 180_000_000))
            case .logBatch:
                return IntervalEntry(name: name, statistics: IntervalStatistics(count: logBatches, totalNanoseconds: 0, maxNanoseconds: 0))
            default:
                return IntervalEntry(name: name, statistics: .empty)
            }
        }
        return TelemetrySnapshot(
            footprintBytes: footprintMegabytes * 1_048_576,
            cpuMicroseconds: 0,
            interruptWakeups: wakeups,
            platformIdleWakeups: 0,
            intervals: intervals
        )
    }

    private func report(
        afterIdle: TelemetrySnapshot,
        samples: [IdleSoakSample]? = nil
    ) -> IdleSoakReport {
        IdleSoakReport(
            settleSeconds: 30,
            durationSeconds: 120,
            afterSettle: snapshot(wakeups: 100),
            afterCalibration: snapshot(wakeups: 103),
            afterIdle: afterIdle,
            samples: samples ?? [
                IdleSoakSample(elapsedSeconds: 0, residentKilobytes: 50_000, cpuMilliseconds: 1_000),
                IdleSoakSample(elapsedSeconds: 90, residentKilobytes: 50_100, cpuMilliseconds: 1_010)
            ]
        )
    }

    private func value(_ metric: PerfMetricID, in measurements: [PerfMeasurement]) throws -> Double {
        try XCTUnwrap(measurements.first { $0.metric == metric }).value
    }

    func testQuietIdleProducesZeroWakeupsAndBackgroundWork() throws {
        let measurements = try IdleSoakEvaluator.measurements(from: report(afterIdle: snapshot(wakeups: 106)))
        XCTAssertEqual(try value(.idleWakeupsPerMinute, in: measurements), 0, accuracy: 0.0001)
        XCTAssertEqual(try value(.idleBackgroundIntervals, in: measurements), 0)
        XCTAssertEqual(try value(.launchToDotVisibleMilliseconds, in: measurements), 180, accuracy: 0.0001)
        XCTAssertEqual(try value(.idleFootprintMegabytes, in: measurements), 40, accuracy: 0.0001)
        XCTAssertEqual(try value(.idleResidentGrowthKilobytes, in: measurements), 100)
        XCTAssertEqual(try value(.idleCpuMillisecondsPerMinute, in: measurements), 10.0 / 1.5, accuracy: 0.0001)
    }

    func testWakeupsAboveRequestOverheadAreCountedPerMinute() throws {
        let measurements = try IdleSoakEvaluator.measurements(from: report(afterIdle: snapshot(wakeups: 133)))
        XCTAssertEqual(try value(.idleWakeupsPerMinute, in: measurements), 27.0 / 1.5, accuracy: 0.0001)
    }

    func testBackgroundIntervalsDuringIdleAreSummed() throws {
        let measurements = try IdleSoakEvaluator.measurements(from: report(afterIdle: snapshot(wakeups: 106, logBatches: 4)))
        XCTAssertEqual(try value(.idleBackgroundIntervals, in: measurements), 4)
    }

    func testTooFewSamplesThrows() {
        let sparse = report(
            afterIdle: snapshot(wakeups: 106),
            samples: [IdleSoakSample(elapsedSeconds: 0, residentKilobytes: 1, cpuMilliseconds: 1)]
        )
        XCTAssertThrowsError(try IdleSoakEvaluator.measurements(from: sparse)) { error in
            XCTAssertEqual(error as? IdleSoakEvaluatorError, .tooFewSamples(1))
        }
    }

    func testMissingLaunchIntervalThrows() {
        let silent = report(afterIdle: snapshot(wakeups: 106, launchCount: 0))
        XCTAssertThrowsError(try IdleSoakEvaluator.measurements(from: silent)) { error in
            XCTAssertEqual(error as? IdleSoakEvaluatorError, .launchNotRecorded(0))
        }
    }

    func testSoakReportDecodesFromScriptShape() throws {
        let intervals = SignpostName.allCases.map { #"{"name":"\#($0.rawValue)","statistics":{"count":0,"totalNanoseconds":0,"maxNanoseconds":0}}"# }.joined(separator: ",")
        let snapshotJSON = #"{"footprintBytes":1,"cpuMicroseconds":2,"interruptWakeups":3,"platformIdleWakeups":4,"intervals":[\#(intervals)]}"#
        let json = #"{"settleSeconds":30,"durationSeconds":120,"afterSettle":\#(snapshotJSON),"afterCalibration":\#(snapshotJSON),"afterIdle":\#(snapshotJSON),"samples":[{"elapsedSeconds":0,"residentKilobytes":10,"cpuMilliseconds":20}]}"#
        let decoded = try JSONDecoder().decode(IdleSoakReport.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.samples, [IdleSoakSample(elapsedSeconds: 0, residentKilobytes: 10, cpuMilliseconds: 20)])
        XCTAssertEqual(decoded.afterIdle.interruptWakeups, 3)
    }
}
