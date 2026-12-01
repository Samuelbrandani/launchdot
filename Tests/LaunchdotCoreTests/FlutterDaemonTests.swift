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

    func testEnableDiscoverySeedsThenFollowsEvents() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        var lists = daemon.devices.makeAsyncIterator()
        try await daemon.start()
        try await daemon.enableDiscovery()

        let seeded = await lists.next()
        let added = await lists.next()
        let removed = await lists.next()
        XCTAssertEqual(seeded?.map(\.id), ["chrome", "sim-1"])
        XCTAssertEqual(added?.map(\.id), ["chrome", "sim-1", "emulator-5554"])
        XCTAssertEqual(removed?.map(\.id), ["sim-1", "emulator-5554"])
        let pixel = try XCTUnwrap(added?.first { $0.id == "emulator-5554" })
        XCTAssertEqual(pixel, Device(id: "emulator-5554", name: "Pixel 8", platform: .android, kind: .emulator, state: .booted))
        let enabled = await daemon.isDiscoveryEnabled
        XCTAssertTrue(enabled)
        await daemon.stop()
    }

    func testDisableDiscoverySendsDisable() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        try await daemon.enableDiscovery()
        try await daemon.disableDiscovery()
        XCTAssertTrue(fixture.logLines.contains("device.disable"))
        let enabled = await daemon.isDiscoveryEnabled
        XCTAssertFalse(enabled)
        await daemon.stop()
    }

    func testDisableDiscoveryWhenNotRunningDoesNothing() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.disableDiscovery()
        XCTAssertEqual(fixture.logLines, [])
    }

    func testRestartReEnablesDiscovery() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        try await daemon.enableDiscovery()
        await daemon.stop()
        try await daemon.start()
        XCTAssertEqual(fixture.logLines.filter { $0 == "device.enable" }.count, 2)
        XCTAssertEqual(fixture.logLines.filter { $0 == "device.getDevices" }.count, 2)
        await daemon.stop()
    }

    func testEnableDiscoveryBeforeStartThrowsThenStartHonoursIt() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        do {
            try await daemon.enableDiscovery()
            XCTFail("Expected enableDiscovery to throw")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .notRunning)
        }
        try await daemon.start()
        XCTAssertTrue(fixture.logLines.contains("device.enable"))
        await daemon.stop()
    }

    func testEmulatorsAreDecoded() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        let emulators = try await daemon.emulators()
        XCTAssertEqual(emulators, [
            Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android),
            Emulator(id: "apple_ios_simulator", name: "iOS Simulator", platform: .ios)
        ])
        await daemon.stop()
    }

    func testLaunchEmulatorSendsColdBootFlag() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        try await daemon.launchEmulator(id: "Pixel_8", coldBoot: true)
        let launch = try XCTUnwrap(fixture.logLines.first { $0.hasPrefix("emulator.launch") })
        XCTAssertTrue(launch.contains(#""emulatorId":"Pixel_8""#))
        XCTAssertTrue(launch.contains(#""coldBoot":true"#))
        await daemon.stop()
    }

    func testLaunchFailureThrowsRequestFailed() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        do {
            try await daemon.launchEmulator(id: "Broken", coldBoot: false)
            XCTFail("Expected launchEmulator to throw")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .requestFailed("Emulator not found"))
        }
        await daemon.stop()
    }

    func testEmulatorRequestBeforeStartThrowsNotRunning() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        do {
            _ = try await daemon.emulators()
            XCTFail("Expected emulators to throw")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .notRunning)
        }
    }
}
