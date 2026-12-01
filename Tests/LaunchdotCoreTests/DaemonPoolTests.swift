import XCTest
@testable import LaunchdotCore

final class DaemonPoolTests: XCTestCase {
    private func makePool(
        environment: [String: String],
        idleTimeout: Duration,
        calls: LockedValue<Int> = LockedValue(0)
    ) -> DaemonPool {
        DaemonPool(
            environment: {
                calls.mutate { $0 += 1 }
                return environment
            },
            idleTimeout: idleTimeout
        )
    }

    func testDefaultIdleTimeoutIsFiveMinutes() {
        XCTAssertEqual(DaemonPool.defaultIdleTimeout, .seconds(300))
    }

    func testSameSDKSharesOneDaemon() async throws {
        let fixture = try FakeDaemonFixture()
        let calls = LockedValue(0)
        let pool = makePool(environment: fixture.environment, idleTimeout: .seconds(300), calls: calls)
        let first = try await pool.daemon(for: fixture.sdk)
        let second = try await pool.daemon(for: fixture.sdk)
        XCTAssertTrue(first === second)
        XCTAssertEqual(fixture.logLines.filter { $0 == "start daemon" }.count, 1)
        XCTAssertEqual(calls.value, 1)
        await pool.shutdown()
    }

    func testDifferentSDKsGetDifferentDaemons() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .seconds(300))
        let first = try await pool.daemon(for: fixture.sdk)
        let second = try await pool.daemon(for: fixture.alternateSDK)
        XCTAssertFalse(first === second)
        let count = await pool.daemonCount
        XCTAssertEqual(count, 2)
        await pool.shutdown()
    }

    func testDaemonStopsAfterIdleTimeoutWithoutInterest() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .milliseconds(300))
        let daemon = try await pool.daemon(for: fixture.sdk)
        await pool.release(fixture.sdk)
        let stillRunning = await daemon.isRunning
        XCTAssertTrue(stillRunning)
        try await eventually { await daemon.isRunning == false }
        let count = await pool.daemonCount
        XCTAssertEqual(count, 0)
    }

    func testInterestKeepsDaemonAlive() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .milliseconds(300))
        let daemon = try await pool.daemon(for: fixture.sdk)
        _ = try await pool.daemon(for: fixture.sdk)
        await pool.release(fixture.sdk)
        try await Task.sleep(for: .milliseconds(700))
        let running = await daemon.isRunning
        XCTAssertTrue(running)
        await pool.release(fixture.sdk)
        try await eventually { await daemon.isRunning == false }
    }

    func testAcquireAfterExpiryStartsFreshDaemon() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .milliseconds(300))
        let first = try await pool.daemon(for: fixture.sdk)
        await pool.release(fixture.sdk)
        try await eventually { await first.isRunning == false }

        var firstStream = first.devices.makeAsyncIterator()
        let finished = await firstStream.next()
        XCTAssertNil(finished)

        let second = try await pool.daemon(for: fixture.sdk)
        XCTAssertFalse(first === second)
        let running = await second.isRunning
        XCTAssertTrue(running)
        await pool.shutdown()
    }

    func testWarmUpStartsDaemonAndLetsItExpire() async throws {
        let fixture = try FakeDaemonFixture()
        let calls = LockedValue(0)
        let pool = makePool(environment: fixture.environment, idleTimeout: .milliseconds(300), calls: calls)
        await pool.warmUp(fixture.sdk)
        XCTAssertEqual(fixture.logLines, ["start daemon"])
        XCTAssertEqual(calls.value, 1)
        try await eventually { fixture.logLines.contains("daemon.shutdown") }
        let count = await pool.daemonCount
        XCTAssertEqual(count, 0)
    }

    func testStartFailureIsThrown() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .milliseconds(300))
        let broken = FlutterSDK(invocation: ["/nonexistent/flutter-binary"], workingDirectory: FileManager.default.temporaryDirectory)
        do {
            _ = try await pool.daemon(for: broken)
            XCTFail("Expected daemon(for:) to throw")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .processExited)
        }
        try await eventually { await pool.daemonCount == 0 }
    }

    func testShutdownStopsEveryDaemon() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .seconds(300))
        let first = try await pool.daemon(for: fixture.sdk)
        let second = try await pool.daemon(for: fixture.alternateSDK)
        await pool.shutdown()
        let firstRunning = await first.isRunning
        let secondRunning = await second.isRunning
        let count = await pool.daemonCount
        XCTAssertFalse(firstRunning)
        XCTAssertFalse(secondRunning)
        XCTAssertEqual(count, 0)
    }
}
