import XCTest
@testable import LaunchdotCore

final class TelemetryTests: XCTestCase {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-telemetry-\(UUID().uuidString).json")
    }

    func testSamplerReadsPlausibleValues() {
        let first = TelemetrySampler.sample()
        let second = TelemetrySampler.sample()
        XCTAssertGreaterThan(first.footprintBytes, 1_000_000)
        XCTAssertGreaterThan(first.cpuMicroseconds, 0)
        XCTAssertGreaterThanOrEqual(second.cpuMicroseconds, first.cpuMicroseconds)
        XCTAssertGreaterThanOrEqual(second.interruptWakeups, first.interruptWakeups)
        XCTAssertEqual(first.intervals.map(\.name), SignpostName.allCases)
    }

    func testSnapshotRoundTripsThroughJSON() throws {
        let original = TelemetrySampler.sample()
        let decoded = try JSONDecoder().decode(TelemetrySnapshot.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded, original)
    }

    func testSnapshotLooksUpStatisticsByName() {
        let entry = IntervalEntry(name: .launch, statistics: IntervalStatistics(count: 1, totalNanoseconds: 5, maxNanoseconds: 5))
        let snapshot = TelemetrySnapshot(footprintBytes: 1, cpuMicroseconds: 2, interruptWakeups: 3, platformIdleWakeups: 4, intervals: [entry])
        XCTAssertEqual(snapshot.statistics(for: .launch).count, 1)
        XCTAssertEqual(snapshot.statistics(for: .logBatch), .empty)
    }

    func testReporterIsAbsentWithoutEnvironmentKey() {
        XCTAssertNil(TelemetryReporter.fromEnvironment([:]))
        XCTAssertNil(TelemetryReporter.fromEnvironment([TelemetryEnvironment.fileKey: ""]))
    }

    func testReporterIsCreatedFromEnvironmentKey() {
        let reporter = TelemetryReporter.fromEnvironment([TelemetryEnvironment.fileKey: "/tmp/launchdot-telemetry.json"])
        XCTAssertEqual(reporter?.fileURL.path, "/tmp/launchdot-telemetry.json")
    }

    func testSignalWritesSnapshotFile() async throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let reporter = TelemetryReporter(fileURL: file)
        reporter.start()
        defer { reporter.stop() }

        XCTAssertEqual(kill(getpid(), SIGUSR1), 0)
        try await eventually { FileManager.default.fileExists(atPath: file.path) }

        let snapshot = try JSONDecoder().decode(TelemetrySnapshot.self, from: Data(contentsOf: file))
        XCTAssertGreaterThan(snapshot.footprintBytes, 1_000_000)
    }

    func testSignalAfterStopDoesNotTerminateProcess() async throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let reporter = TelemetryReporter(fileURL: file)
        reporter.start()
        reporter.stop()

        XCTAssertEqual(kill(getpid(), SIGUSR1), 0)
        try await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertFalse(reporter.isRunning)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testConcurrentStartAndStopLeaveConsistentState() async throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let reporter = TelemetryReporter(fileURL: file)

        DispatchQueue.concurrentPerform(iterations: 200) { index in
            if index.isMultiple(of: 2) { reporter.start() } else { reporter.stop() }
        }
        reporter.stop()
        XCTAssertFalse(reporter.isRunning)

        DispatchQueue.concurrentPerform(iterations: 50) { _ in reporter.start() }
        XCTAssertTrue(reporter.isRunning)
        defer { reporter.stop() }

        XCTAssertEqual(kill(getpid(), SIGUSR1), 0)
        try await eventually { FileManager.default.fileExists(atPath: file.path) }
    }
}
