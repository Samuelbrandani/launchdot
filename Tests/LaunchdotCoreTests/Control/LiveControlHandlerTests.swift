import XCTest
@testable import LaunchdotCore

private final class FailingReloadHandle: RunHandle, @unchecked Sendable {
    let events = AsyncStream<RunEvent> { _ in }

    func hotReload() async throws -> Duration {
        throw FlutterRunError.requestFailed("Compilation failed")
    }

    func hotRestart() async throws -> Duration {
        throw FlutterRunError.requestFailed("Compilation failed")
    }

    func stop() async {}
}

@MainActor
final class LiveControlHandlerTests: XCTestCase {
    private func failureCode(_ response: ControlResponse) -> ControlErrorCode? {
        if case .failure(let error) = response { return error.code }
        return nil
    }

    func testListProjectsSummarizesTargets() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.listProjects)
        XCTAssertEqual(response, .projects([ProjectSummary(ControlHarness.project)]))
    }

    func testListDevicesIncludesBootableEmulators() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.listDevices)
        XCTAssertEqual(response, .devices([DeviceSummary(ControlHarness.iPhone), DeviceSummary(ControlHarness.pixel)]))
    }

    func testRunStartsASessionOnTheOnlyBootedDevice() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let response = await harness.handler.handle(.run(RunParameters(workingDirectory: "/work/demo/lib")))
        guard case .session(let summary) = response else { return XCTFail("Expected session, got \(response)") }
        XCTAssertEqual(summary.project, "demo")
        XCTAssertEqual(summary.target, "dev")
        XCTAssertEqual(summary.deviceId, "sim-1")
        XCTAssertEqual(summary.state, .starting)
        XCTAssertEqual(harness.store.sessions.count, 1)
        XCTAssertEqual(harness.remembered.value, ["demo/dev/sim-1"])
    }

    func testRunWithAnUnbootedDeviceExplainsHowToBootIt() async {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let response = await harness.handler.handle(.run(RunParameters(project: "demo", device: "Pixel 8")))
        guard case .failure(let error) = response else { return XCTFail("Expected failure") }
        XCTAssertEqual(error.code, .deviceNotFound)
        XCTAssertTrue(error.message.contains("not booted"))
        XCTAssertTrue(harness.store.sessions.isEmpty)
    }

    func testRunWithAnUnknownProjectFails() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.run(RunParameters(project: "ghost")))
        XCTAssertEqual(failureCode(response), .projectNotFound)
    }

    func testRunWithAPathOutsideEveryProjectFailsInsteadOfFallingBack() async {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let response = await harness.handler.handle(.run(RunParameters(project: "/tmp/x", workingDirectory: "/work/demo")))
        XCTAssertEqual(failureCode(response), .projectNotFound)
        XCTAssertTrue(harness.store.sessions.isEmpty)
    }

    func testRunWithAPathInsideAProjectStartsIt() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let response = await harness.handler.handle(.run(RunParameters(project: "/work/demo/lib", workingDirectory: "/tmp")))
        guard case .session(let summary) = response else { return XCTFail("Expected session, got \(response)") }
        XCTAssertEqual(summary.project, "demo")
    }

    func testListSessionsMarksTheActiveSession() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let started = try await harness.run()
        let response = await harness.handler.handle(.listSessions)
        XCTAssertEqual(response, .sessions([started.withActive(true)]))
    }

    func testHotReloadUsesTheActiveSession() async throws {
        let handle = FakeRunHandle()
        let harness = ControlHarness.make(handles: [handle])
        let started = try await harness.run()
        let response = await harness.handler.handle(.hotReload(SessionParameters()))
        XCTAssertEqual(response, .reloaded(ReloadSummary(sessionId: started.id, kind: .reload, durationMilliseconds: 120)))
        XCTAssertEqual(handle.reloadCount.value, 1)
    }

    func testHotRestartReportsTheRestartKind() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let started = try await harness.run()
        let response = await harness.handler.handle(.hotRestart(SessionParameters(session: String(started.id.prefix(8)))))
        XCTAssertEqual(response, .reloaded(ReloadSummary(sessionId: started.id, kind: .restart, durationMilliseconds: 120)))
    }

    func testHotReloadWithoutSessionsFails() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.hotReload(SessionParameters()))
        XCTAssertEqual(failureCode(response), .noActiveSession)
    }

    func testReloadFailureCarriesTheRecentLog() async throws {
        let harness = ControlHarness.make(handles: [FailingReloadHandle()])
        _ = try await harness.run()
        harness.store.sessions[0].apply(.log("lib/main.dart:3:1: Error: Expected ';'"))
        let response = await harness.handler.handle(.hotReload(SessionParameters()))
        XCTAssertEqual(
            response,
            .failure(ControlError(.actionFailed, "Compilation failed", details: ["lib/main.dart:3:1: Error: Expected ';'"]))
        )
    }

    func testStopStopsTheSession() async throws {
        let handle = FakeRunHandle()
        let harness = ControlHarness.make(handles: [handle])
        _ = try await harness.run()
        let response = await harness.handler.handle(.stop(SessionParameters()))
        XCTAssertEqual(response, .done(MessageSummary(message: "Stopped demo dev on iPhone 17.")))
        XCTAssertEqual(handle.stopCount.value, 1)
    }

    func testReadLogReturnsTheTailAndCursor() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let started = try await harness.run()
        for index in 0..<5 {
            harness.store.sessions[0].apply(.log("l\(index)"))
        }
        let response = await harness.handler.handle(.readLog(ReadLogParameters(lines: 2)))
        XCTAssertEqual(response, .log(LogSummary(sessionId: started.id, lines: ["l3", "l4"], cursor: 5)))
    }

    func testReadLogSinceCursorReturnsOnlyNewerLines() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let started = try await harness.run()
        for index in 0..<5 {
            harness.store.sessions[0].apply(.log("l\(index)"))
        }
        let newer = await harness.handler.handle(.readLog(ReadLogParameters(since: 3)))
        XCTAssertEqual(newer, .log(LogSummary(sessionId: started.id, lines: ["l3", "l4"], cursor: 5)))
        let none = await harness.handler.handle(.readLog(ReadLogParameters(since: 5)))
        XCTAssertEqual(none, .log(LogSummary(sessionId: started.id, lines: [], cursor: 5)))
    }

    func testReadLogIsClampedToTwoThousandLines() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        _ = try await harness.run()
        for index in 0..<2_500 {
            harness.store.sessions[0].apply(.log("l\(index)"))
        }
        let response = await harness.handler.handle(.readLog(ReadLogParameters(lines: 10_000)))
        guard case .log(let log) = response else { return XCTFail("Expected log") }
        XCTAssertEqual(log.lines.count, 2_000)
        XCTAssertEqual(log.lines.last, "l2499")
    }

    func testScreenshotDefaultsToTheActiveSessionDevice() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        _ = try await harness.run()
        let response = await harness.handler.handle(.screenshot(DeviceParameters()))
        XCTAssertEqual(response, .file(FileSummary(path: "/tmp/shot.png")))
        XCTAssertEqual(harness.performed.value, [.screenshot])
    }

    func testScreenshotOnAnUnsupportedDeviceFails() async {
        let harness = ControlHarness.make(supportsActions: false)
        let response = await harness.handler.handle(.screenshot(DeviceParameters(device: "iPhone 17")))
        XCTAssertEqual(failureCode(response), .unsupported)
        XCTAssertTrue(harness.performed.value.isEmpty)
    }

    func testDeepLinkRejectsAnInvalidURL() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.openDeepLink(DeepLinkParameters(url: "not a url")))
        XCTAssertEqual(failureCode(response), .invalidRequest)
    }

    func testDeepLinkOpensOnTheNamedDevice() async throws {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.openDeepLink(DeepLinkParameters(url: "myapp://home", device: "iphone")))
        XCTAssertEqual(response, .done(MessageSummary(message: "Opened myapp://home on iPhone 17.")))
        XCTAssertEqual(harness.performed.value, [.openDeepLink(try XCTUnwrap(URL(string: "myapp://home")))])
    }

    func testBootStartsAnAvailableEmulator() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.bootDevice(BootParameters(device: "Pixel 8")))
        XCTAssertEqual(response, .done(MessageSummary(message: "Booted Pixel 8.")))
        XCTAssertEqual(harness.performed.value, [.boot])
    }

    func testBootOfABootedDeviceIsANoOp() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.bootDevice(BootParameters(device: "iPhone 17")))
        XCTAssertEqual(response, .done(MessageSummary(message: "iPhone 17 is already booted.")))
        XCTAssertTrue(harness.performed.value.isEmpty)
    }

    func testBootWithoutADeviceIsInvalid() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.bootDevice(BootParameters(device: "  ")))
        XCTAssertEqual(failureCode(response), .invalidRequest)
    }
}

private extension SessionSummary {
    func withActive(_ active: Bool) -> SessionSummary {
        SessionSummary(
            id: id, project: project, target: target, deviceId: deviceId, deviceName: deviceName,
            state: state, startedAtEpochSeconds: startedAtEpochSeconds, webURL: webURL,
            lastReloadMilliseconds: lastReloadMilliseconds, failureSummary: failureSummary, isActive: active
        )
    }
}
