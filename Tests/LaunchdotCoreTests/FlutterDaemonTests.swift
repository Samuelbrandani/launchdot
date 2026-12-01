import XCTest
@testable import LaunchdotCore

final class FlutterDaemonTests: XCTestCase {
    func testStartWaitsForConnection() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        let running = await daemon.isRunning
        XCTAssertTrue(running)
        XCTAssertEqual(fixture.logLines, ["start daemon"])
        await daemon.stop()
    }

    func testStartIsIdempotentWhileRunning() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        try await daemon.start()
        XCTAssertEqual(fixture.logLines.filter { $0 == "start daemon" }.count, 1)
        await daemon.stop()
    }

    func testStartTimesOutWhenDaemonNeverConnects() async throws {
        let fixture = try FakeDaemonFixture(mode: .neverConnect)
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment, startTimeout: .milliseconds(300))
        do {
            try await daemon.start()
            XCTFail("Expected start to time out")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .startTimedOut)
        }
        let running = await daemon.isRunning
        XCTAssertFalse(running)
    }

    func testStartFailsWhenProcessExitsEarly() async throws {
        let fixture = try FakeDaemonFixture(mode: .exitEarly)
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        do {
            try await daemon.start()
            XCTFail("Expected start to fail")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .processExited)
        }
        let running = await daemon.isRunning
        XCTAssertFalse(running)
    }

    func testStopEndsProcessAndAllowsRestart() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        await daemon.stop()
        let stopped = await daemon.isRunning
        XCTAssertFalse(stopped)
        XCTAssertTrue(fixture.logLines.contains("daemon.shutdown"))

        try await daemon.start()
        let restarted = await daemon.isRunning
        XCTAssertTrue(restarted)
        XCTAssertEqual(fixture.logLines.filter { $0 == "start daemon" }.count, 2)
        await daemon.stop()
    }
}
