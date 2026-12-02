import XCTest
@testable import LaunchdotCore

final class SimctlClientTests: XCTestCase {
    private let udid = "A1B2C3D4-0000-4000-8000-000000000016"

    private func makeClient(_ runner: ScriptedCommandRunner) -> SimctlClient {
        SimctlClient(environment: [:], runner: runner, locator: .fake)
    }

    func testListsSimulatorsFromJson() async throws {
        let json = try Fixture.text("simctl-devices.json")
        let runner = ScriptedCommandRunner { _ in .success(json) }
        let simulators = try await makeClient(runner).simulators()
        XCTAssertEqual(simulators.count, 4)
        XCTAssertEqual(runner.commandLines, ["xcrun simctl list -j devices available"])
    }

    func testListsRuntimesFromJson() async throws {
        let json = try Fixture.text("simctl-runtimes.json")
        let runner = ScriptedCommandRunner { _ in .success(json) }
        let runtimes = try await makeClient(runner).runtimes()
        XCTAssertEqual(runtimes.count, 2)
        XCTAssertEqual(runner.commandLines, ["xcrun simctl list -j runtimes available"])
    }

    func testBootShutdownEraseDelete() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        try await client.boot(udid: udid)
        try await client.shutdown(udid: udid)
        try await client.erase(udid: udid)
        try await client.delete(udid: udid)
        XCTAssertEqual(runner.commandLines, [
            "xcrun simctl boot \(udid)",
            "xcrun simctl shutdown \(udid)",
            "xcrun simctl erase \(udid)",
            "xcrun simctl delete \(udid)"
        ])
    }

    func testBootingABootedDeviceIsNotAnError() async throws {
        let runner = ScriptedCommandRunner { _ in .failure(149, "Unable to boot device in current state: Booted") }
        try await makeClient(runner).boot(udid: udid)
    }

    func testShuttingDownAShutdownDeviceIsNotAnError() async throws {
        let runner = ScriptedCommandRunner { _ in .failure(149, "Unable to shutdown device in current state: Shutdown") }
        try await makeClient(runner).shutdown(udid: udid)
    }

    func testOtherBootFailuresSurface() async {
        let runner = ScriptedCommandRunner { _ in .failure(163, "Unable to boot device because it cannot be located on disk.") }
        do {
            try await makeClient(runner).boot(udid: udid)
            XCTFail("Expected failure")
        } catch let error as DeviceActionError {
            XCTAssertEqual(error, .commandFailed(tool: .xcrun, exitCode: 163, message: "Unable to boot device because it cannot be located on disk."))
        } catch {
            XCTFail("Wrong error \(error)")
        }
    }

    func testCreateReturnsTrimmedUdid() async throws {
        let runner = ScriptedCommandRunner { _ in .success("C0FFEE00-0000-4000-8000-000000000001\n") }
        let created = try await makeClient(runner).create(
            name: "QA iPhone",
            deviceTypeIdentifier: "com.apple.CoreSimulator.SimDeviceType.iPhone-16",
            runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-18-2"
        )
        XCTAssertEqual(created, "C0FFEE00-0000-4000-8000-000000000001")
        XCTAssertEqual(runner.commandLines, [
            "xcrun simctl create QA iPhone com.apple.CoreSimulator.SimDeviceType.iPhone-16 com.apple.CoreSimulator.SimRuntime.iOS-18-2"
        ])
        XCTAssertEqual(runner.invocations.value[0].arguments[2], "QA iPhone")
    }

    func testCreateWithEmptyOutputThrows() async {
        let runner = ScriptedCommandRunner { _ in .success("") }
        do {
            _ = try await makeClient(runner).create(name: "x", deviceTypeIdentifier: "t", runtimeIdentifier: "r")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("simctl create"))
        }
    }

    func testScreenshotAndOpenUrl() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        let file = URL(fileURLWithPath: "/tmp/shot.png")
        try await client.screenshot(udid: udid, to: file)
        try await client.openURL(udid: udid, url: URL(string: "myapp://home?tab=2")!)
        XCTAssertEqual(runner.commandLines, [
            "xcrun simctl io \(udid) screenshot --type=png /tmp/shot.png",
            "xcrun simctl openurl \(udid) myapp://home?tab=2"
        ])
    }

    func testLocationAppearanceInstallLaunch() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        try await client.setLocation(udid: udid, latitude: -23.5505, longitude: -46.6333)
        try await client.setAppearance(udid: udid, dark: true)
        try await client.setAppearance(udid: udid, dark: false)
        try await client.install(udid: udid, appPath: "/tmp/Runner.app")
        try await client.launch(udid: udid, bundleIdentifier: "com.isalab.atende.dev")
        XCTAssertEqual(runner.commandLines, [
            "xcrun simctl location \(udid) set -23.550500,-46.633300",
            "xcrun simctl ui \(udid) appearance dark",
            "xcrun simctl ui \(udid) appearance light",
            "xcrun simctl install \(udid) /tmp/Runner.app",
            "xcrun simctl launch \(udid) com.isalab.atende.dev"
        ])
    }

    func testStartRecordingStartsAStreamingProcess() throws {
        let runner = ScriptedCommandRunner()
        _ = try makeClient(runner).startRecording(udid: udid, to: URL(fileURLWithPath: "/tmp/clip.mp4"))
        XCTAssertEqual(runner.commandLines, ["xcrun simctl io \(udid) recordVideo --codec=h264 --force /tmp/clip.mp4"])
        XCTAssertEqual(runner.started.value.count, 1)
    }

    func testOpenSimulatorApp() async throws {
        let runner = ScriptedCommandRunner()
        try await makeClient(runner).openSimulatorApp(udid: udid)
        XCTAssertEqual(runner.commandLines, ["open -a Simulator --args -CurrentDeviceUDID \(udid)"])
    }

    func testMissingXcrunThrowsToolMissing() async {
        let locator = ToolLocator(environment: [:], isExecutable: { _ in false }, listDirectory: { _ in [] })
        let client = SimctlClient(environment: [:], runner: ScriptedCommandRunner(), locator: locator)
        do {
            try await client.boot(udid: udid)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .toolMissing(.xcrun))
        }
    }
}
