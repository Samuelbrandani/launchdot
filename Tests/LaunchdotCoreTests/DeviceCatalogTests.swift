import XCTest
@testable import LaunchdotCore

@MainActor
final class DeviceCatalogTests: XCTestCase {
    private func makeCacheURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-devices-\(UUID().uuidString).json")
    }

    private func makePool(_ environment: [String: String], idleTimeout: Duration = DaemonPool.defaultIdleTimeout) -> DaemonPool {
        DaemonPool(environment: { environment }, idleTimeout: idleTimeout)
    }

    func testShowsCachedDevicesImmediatelyWithoutStartingDaemon() async throws {
        let fixture = try FakeDaemonFixture()
        let cacheURL = makeCacheURL()
        try DeviceCacheStore(url: cacheURL).save(DeviceCacheSnapshot(
            devices: [Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)],
            emulators: [Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android)]
        ))
        let catalog = DeviceCatalog(pool: makePool(fixture.environment), cacheURL: cacheURL)
        XCTAssertEqual(catalog.devices.map(\.id), ["sim-1"])
        XCTAssertEqual(catalog.devices.map(\.state), [.offline])
        XCTAssertEqual(catalog.emulators.map(\.id), ["Pixel_8"])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(fixture.logLines, [])
    }

    func testDiscoveryRunsOnlyWhileSomeInterestIsActive() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())

        catalog.setInterest(.panelOpen, active: true, sdk: fixture.sdk)
        catalog.setInterest(.picker, active: true, sdk: fixture.sdk)
        try await eventually { await MainActor.run { catalog.devices.map(\.id) == ["sim-1", "emulator-5554"] } }
        XCTAssertTrue(fixture.logLines.contains("device.enable"))
        XCTAssertEqual(catalog.devices.map(\.state), [.booted, .booted])

        catalog.setInterest(.panelOpen, active: false, sdk: fixture.sdk)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(fixture.logLines.contains("device.disable"))

        catalog.setInterest(.picker, active: false, sdk: fixture.sdk)
        try await eventually { fixture.logLines.contains("device.disable") }
        await pool.shutdown()
    }

    func testDevicesArePersistedToCache() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let cacheURL = makeCacheURL()
        let catalog = DeviceCatalog(pool: pool, cacheURL: cacheURL)
        catalog.setInterest(.panelOpen, active: true, sdk: fixture.sdk)
        try await eventually { DeviceCacheStore(url: cacheURL).load()?.devices.map(\.id) == ["sim-1", "emulator-5554"] }
        await pool.shutdown()
    }

    func testRefreshEmulatorsPublishesList() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let cacheURL = makeCacheURL()
        let catalog = DeviceCatalog(pool: pool, cacheURL: cacheURL)
        await catalog.refreshEmulators(sdk: fixture.sdk)
        XCTAssertEqual(catalog.emulators.map(\.id), ["Pixel_8", "apple_ios_simulator"])
        try await eventually { DeviceCacheStore(url: cacheURL).load()?.emulators.map(\.id) == ["Pixel_8", "apple_ios_simulator"] }
        await pool.shutdown()
    }

    func testLaunchEmulatorWithColdBoot() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        let pixel = Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android)
        try await catalog.launchEmulator(pixel, coldBoot: true, sdk: fixture.sdk)
        let launch = try XCTUnwrap(fixture.logLines.first { $0.hasPrefix("emulator.launch") })
        XCTAssertTrue(launch.contains(#""coldBoot":true"#))
        await pool.shutdown()
    }

    func testDaemonFailureIsSurfaced() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        let broken = FlutterSDK(invocation: ["/nonexistent/flutter-binary"], workingDirectory: FileManager.default.temporaryDirectory)
        catalog.setInterest(.panelOpen, active: true, sdk: broken)
        try await eventually { await MainActor.run { catalog.discoveryFailure != nil } }
        await pool.shutdown()
    }

    func testFailureOfOneSDKSurvivesSuccessOfAnother() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        let broken = FlutterSDK(invocation: ["/nonexistent/flutter-binary"], workingDirectory: FileManager.default.temporaryDirectory)
        catalog.setInterest(.panelOpen, active: true, sdk: broken)
        try await eventually { await MainActor.run { catalog.discoveryFailure != nil } }
        catalog.setInterest(.panelOpen, active: true, sdk: fixture.sdk)
        try await eventually { await MainActor.run { catalog.devices.map(\.id) == ["sim-1", "emulator-5554"] } }
        XCTAssertNotNil(catalog.discoveryFailure)
        await pool.shutdown()
    }

    func testWarmUpStartsDaemonAndIdleShutdownFollows() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment, idleTimeout: .milliseconds(300))
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        catalog.warmUp(sdk: fixture.sdk)
        try await eventually { fixture.logLines.contains("start daemon") }
        try await eventually { fixture.logLines.contains("daemon.shutdown") }
    }

    func testDevicesFromTwoSDKsAreMerged() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        catalog.setInterest(.panelOpen, active: true, sdk: fixture.sdk)
        catalog.setInterest(.panelOpen, active: true, sdk: fixture.alternateSDK)
        try await eventually { fixture.logLines.filter { $0 == "start daemon" }.count == 2 }
        try await eventually { await MainActor.run { catalog.devices.map(\.id) == ["chrome", "sim-1", "emulator-5554"] } }
        await pool.shutdown()
    }

    func testRepeatedDaemonCrashesSurfaceThroughDiscoveryFailure() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 100)
        let environment = fixture.environment
        let pool = DaemonPool(
            environment: { environment },
            idleTimeout: .seconds(300),
            restartPolicy: DaemonRestartPolicy(sleep: { _ in })
        )
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        catalog.setInterest(.panelOpen, active: true, sdk: fixture.sdk)
        try await eventually { await MainActor.run { catalog.discoveryFailure == DeviceCatalog.daemonGaveUpMessage } }
        XCTAssertEqual(fixture.startCount, 5)
        XCTAssertEqual(catalog.devices.map(\.id), ["sim-1", "emulator-5554"])
        XCTAssertTrue(catalog.devices.allSatisfy { $0.state == .offline })
        await pool.shutdown()
    }

    func testGiveUpStopsDiscoveryOnLaterDaemonUse() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 5)
        let environment = fixture.environment
        let pool = DaemonPool(
            environment: { environment },
            idleTimeout: .seconds(300),
            restartPolicy: DaemonRestartPolicy(sleep: { _ in })
        )
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        catalog.setInterest(.panelOpen, active: true, sdk: fixture.sdk)
        try await eventually { await MainActor.run { catalog.discoveryFailure == DeviceCatalog.daemonGaveUpMessage } }
        catalog.setInterest(.panelOpen, active: false, sdk: fixture.sdk)
        let enablesBefore = fixture.logLines.filter { $0 == "device.enable" }.count
        await catalog.refreshEmulators(sdk: fixture.sdk)
        XCTAssertEqual(catalog.emulators.map(\.id), ["Pixel_8", "apple_ios_simulator"])
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(fixture.logLines.filter { $0 == "device.enable" }.count, enablesBefore)
        await pool.shutdown()
    }
}
