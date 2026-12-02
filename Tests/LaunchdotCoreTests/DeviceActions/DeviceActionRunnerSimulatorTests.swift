import XCTest
@testable import LaunchdotCore

final class DeviceActionRunnerSimulatorTests: XCTestCase {
    private let simulator = TestDevices.simulator
    private var udid: String { simulator.id }

    private func makeHarness(_ responder: @escaping ScriptedCommandRunner.Responder = { _ in .success() }) -> RunnerHarness {
        let harness = RunnerHarness(responder: responder)
        addTeardownBlock { harness.cleanUp() }
        return harness
    }

    func testSupportsDelegatesToTheMatrix() {
        let harness = makeHarness()
        XCTAssertTrue(harness.actions.supports(.screenshot, on: simulator))
        XCTAssertFalse(harness.actions.supports(.setNetwork(enabled: true), on: simulator))
    }

    func testUnsupportedActionThrowsWithoutRunningAnything() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.setNetwork(enabled: true), on: simulator)
            XCTFail("Expected failure")
        } catch {
            guard case .unsupported(_, let name) = error as? DeviceActionError else { return XCTFail("Wrong error \(error)") }
            XCTAssertEqual(name, "iPhone 16")
        }
        XCTAssertTrue(harness.runner.invocations.value.isEmpty)
    }

    func testBootOpensTheSimulatorWindow() async throws {
        let harness = makeHarness()
        let result = try await harness.actions.perform(.boot, on: TestDevices.shutdownSimulator)
        XCTAssertEqual(result, .done)
        XCTAssertEqual(harness.runner.commandLines, [
            "xcrun simctl boot \(TestDevices.shutdownSimulator.id)",
            "open -a Simulator --args -CurrentDeviceUDID \(TestDevices.shutdownSimulator.id)"
        ])
    }

    func testBootSucceedsEvenWhenOpeningTheWindowFails() async throws {
        let harness = makeHarness { invocation in
            invocation.executable.lastPathComponent == "open" ? .failure(1, "no display") : .success()
        }
        let result = try await harness.actions.perform(.boot, on: TestDevices.shutdownSimulator)
        XCTAssertEqual(result, .done)
    }

    func testShutdown() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.shutdown, on: simulator)
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl shutdown \(udid)"])
    }

    func testWipeShutsDownThenErases() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.wipe, on: simulator)
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl shutdown \(udid)", "xcrun simctl erase \(udid)"])
    }

    func testDeleteShutsDownThenDeletes() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.delete, on: simulator)
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl shutdown \(udid)", "xcrun simctl delete \(udid)"])
    }

    func testScreenshotReturnsTheTimestampedFile() async throws {
        let harness = makeHarness()
        let result = try await harness.actions.perform(.screenshot, on: simulator)
        let expected = harness.file("Launchdot-Screenshot-iPhone-16-20261201-143005.png")
        XCTAssertEqual(result, .file(expected))
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl io \(udid) screenshot --type=png \(expected.path)"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: harness.outputDirectory.path))
    }

    func testRecordingStartThenStopInterruptsTheProcess() async throws {
        let harness = makeHarness()
        let expected = harness.file("Launchdot-Recording-iPhone-16-20261201-143005.mp4")

        let started = try await harness.actions.perform(.startRecording, on: simulator)
        XCTAssertEqual(started, .done)
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl io \(udid) recordVideo --codec=h264 --force \(expected.path)"])

        let stopped = try await harness.actions.perform(.stopRecording, on: simulator)
        XCTAssertEqual(stopped, .file(expected))
        XCTAssertEqual(harness.runner.started.value[0].interruptCount.value, 1)
    }

    func testStartingTwiceIsRejected() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.startRecording, on: simulator)
        do {
            _ = try await harness.actions.perform(.startRecording, on: simulator)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .alreadyRecording)
        }
        XCTAssertEqual(harness.runner.started.value.count, 1)
    }

    func testStoppingWithoutStartingIsRejected() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.stopRecording, on: simulator)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .notRecording)
        }
    }

    func testLinkLocationAppearanceInstall() async throws {
        let harness = makeHarness()
        let actions = harness.actions
        _ = try await actions.perform(.openDeepLink(URL(string: "isaatende://agenda")!), on: simulator)
        _ = try await actions.perform(.setLocation(latitude: -23.5505, longitude: -46.6333), on: simulator)
        _ = try await actions.perform(.setAppearance(dark: true), on: simulator)
        _ = try await actions.perform(.install(URL(fileURLWithPath: "/tmp/Runner.app")), on: simulator)
        XCTAssertEqual(harness.runner.commandLines, [
            "xcrun simctl openurl \(udid) isaatende://agenda",
            "xcrun simctl location \(udid) set -23.550500,-46.633300",
            "xcrun simctl ui \(udid) appearance dark",
            "xcrun simctl install \(udid) /tmp/Runner.app"
        ])
    }

    func testToolFailureSurfaces() async {
        let harness = makeHarness { _ in .failure(1, "Invalid device state") }
        do {
            _ = try await harness.actions.perform(.setAppearance(dark: true), on: simulator)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .commandFailed(tool: .xcrun, exitCode: 1, message: "Invalid device state"))
        }
    }
}
