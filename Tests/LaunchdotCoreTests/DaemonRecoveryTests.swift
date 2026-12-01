import XCTest
@testable import LaunchdotCore

final class DaemonRecoveryTests: XCTestCase {
    private func makePool(
        _ fixture: FakeDaemonFixture,
        sleeps: LockedValue<[Duration]>,
        healthyUptime: Duration = .seconds(60)
    ) -> DaemonPool {
        let environment = fixture.environment
        let policy = DaemonRestartPolicy(
            healthyUptime: healthyUptime,
            sleep: { duration in sleeps.mutate { $0.append(duration) } }
        )
        return DaemonPool(environment: { environment }, idleTimeout: .seconds(300), restartPolicy: policy)
    }

    func testBackoffDoublesAndIsCapped() {
        let policy = DaemonRestartPolicy()
        XCTAssertEqual(
            (1...7).map { policy.delay(forFailure: $0) },
            [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(30), .seconds(30)]
        )
    }

    func testCrashedDaemonIsRestartedAndDiscoveryReEnabled() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 1)
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps)
        let daemon = try await pool.daemon(for: fixture.sdk)
        try await daemon.enableDiscovery()
        try await eventually { fixture.startCount == 2 }
        try await eventually { fixture.logLines.filter { $0 == "device.enable" }.count == 2 }
        let running = await daemon.isRunning
        XCTAssertTrue(running)
        XCTAssertEqual(sleeps.value, [.seconds(1)])
        await pool.shutdown()
    }

    func testFailedReEnableAfterRestartIsRetriedOnNextStart() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 1, failEnableAt: 2)
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps)
        let daemon = try await pool.daemon(for: fixture.sdk)
        try await daemon.enableDiscovery()
        try await eventually { fixture.logLines.filter { $0 == "device.enable" }.count == 3 }
        try await eventually { fixture.logLines.filter { $0 == "device.getDevices" }.count == 2 }
        XCTAssertEqual(fixture.startCount, 2)
        let running = await daemon.isRunning
        XCTAssertTrue(running)
        XCTAssertEqual(sleeps.value, [.seconds(1), .seconds(2)])
        await pool.shutdown()
    }

    func testGivesUpAfterFiveConsecutiveCrashes() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 100)
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps)
        var giveUps = pool.giveUps.makeAsyncIterator()
        _ = try await pool.daemon(for: fixture.sdk)
        let gaveUp = await giveUps.next()
        XCTAssertEqual(gaveUp, fixture.sdk)
        XCTAssertEqual(fixture.startCount, 5)
        XCTAssertEqual(sleeps.value, [.seconds(1), .seconds(2), .seconds(4), .seconds(8)])
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(fixture.startCount, 5)
        await pool.shutdown()
    }

    func testHealthyUptimeResetsBackoff() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 2)
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps, healthyUptime: .zero)
        let daemon = try await pool.daemon(for: fixture.sdk)
        try await eventually { fixture.startCount == 3 }
        let running = await daemon.isRunning
        XCTAssertTrue(running)
        XCTAssertEqual(sleeps.value, [.seconds(1), .seconds(1)])
        await pool.shutdown()
    }

    func testExplicitStopDoesNotTriggerRestart() async throws {
        let fixture = try FakeDaemonFixture()
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps)
        let daemon = try await pool.daemon(for: fixture.sdk)
        await daemon.stop()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(fixture.startCount, 1)
        XCTAssertEqual(sleeps.value, [])
        await pool.shutdown()
    }

    func testCrashWithoutInterestIsNotRestarted() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 1)
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps)
        let daemon = try await pool.daemon(for: fixture.sdk)
        await pool.release(fixture.sdk)
        try await Task.sleep(for: .milliseconds(900))
        let running = await daemon.isRunning
        XCTAssertFalse(running)
        XCTAssertEqual(fixture.startCount, 1)
        XCTAssertEqual(sleeps.value, [])
        await pool.shutdown()
    }
}
