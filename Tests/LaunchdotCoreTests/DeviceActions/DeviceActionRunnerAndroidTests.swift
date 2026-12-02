import XCTest
@testable import LaunchdotCore

private let runningListing = """
List of devices attached
emulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:1


"""

private let emptyListing = "List of devices attached\n\n"

final class DeviceActionRunnerAndroidTests: XCTestCase {
    private let phone = TestDevices.androidPhone
    private let running = TestDevices.runningEmulator
    private let stopped = TestDevices.stoppedEmulator

    private func makeHarness(
        startedEarlyExit: Int32? = nil,
        _ responder: @escaping ScriptedCommandRunner.Responder = { _ in .success() }
    ) -> RunnerHarness {
        let harness = RunnerHarness(startedEarlyExit: startedEarlyExit, responder: responder)
        addTeardownBlock { harness.cleanUp() }
        return harness
    }

    func testScreenshotWritesTheFileThroughExecOut() async throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let harness = makeHarness { _ in .success(data: png) }
        let result = try await harness.actions.perform(.screenshot, on: running)
        let expected = harness.file("Launchdot-Screenshot-Pixel-8-20261201-143005.png")
        XCTAssertEqual(result, .file(expected))
        XCTAssertEqual(harness.runner.commandLines, ["adb -s emulator-5554 exec-out screencap -p"])
        XCTAssertEqual(try Data(contentsOf: expected), png)
    }

    func testPhoneActionsUseTheSerial() async throws {
        let harness = makeHarness { _ in .success("Starting: Intent { }") }
        let actions = harness.actions
        _ = try await actions.perform(.openDeepLink(URL(string: "isaatende://agenda")!), on: phone)
        _ = try await actions.perform(.setAppearance(dark: true), on: phone)
        _ = try await actions.perform(.setNetwork(enabled: false), on: phone)
        XCTAssertEqual(harness.runner.commandLines, [
            "adb -s R5CT20ABCDE shell am start -a android.intent.action.VIEW -d 'isaatende://agenda'",
            "adb -s R5CT20ABCDE shell cmd uimode night yes",
            "adb -s R5CT20ABCDE shell svc wifi disable",
            "adb -s R5CT20ABCDE shell svc data disable"
        ])
    }

    func testLocationOnEmulator() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.setLocation(latitude: 37.7749, longitude: -122.4194), on: running)
        XCTAssertEqual(harness.runner.commandLines, ["adb -s emulator-5554 emu geo fix -122.419400 37.774900"])
    }

    func testLocationOnPhoneIsUnsupported() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.setLocation(latitude: 1, longitude: 2), on: phone)
            XCTFail("Expected failure")
        } catch {
            guard case .unsupported = error as? DeviceActionError else { return XCTFail("Wrong error \(error)") }
        }
    }

    func testBootLaunchesTheStoppedAvd() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.boot, on: stopped)
        XCTAssertEqual(harness.runner.commandLines, ["emulator -avd Pixel_8_API_34"])
    }

    func testBootOfARunningEmulatorIsRejected() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.boot, on: running)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .invalidState("Pixel 8 is already running."))
        }
        XCTAssertTrue(harness.runner.invocations.value.isEmpty)
    }

    func testBootReportsAnEmulatorThatExitsImmediately() async {
        let harness = makeHarness(startedEarlyExit: 1)
        do {
            _ = try await harness.actions.perform(.boot, on: stopped)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .emulatorExited(1))
        }
    }

    func testShutdownKillsTheRunningEmulator() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.shutdown, on: running)
        XCTAssertEqual(harness.runner.commandLines, ["adb -s emulator-5554 emu kill"])
    }

    func testShutdownEndsAnActiveRecordingBeforeKilling() async throws {
        let harness = makeHarness()
        let local = harness.file("Launchdot-Recording-Pixel-8-20261201-143005.mp4")
        let remote = "/sdcard/Launchdot-Recording-Pixel-8-20261201-143005.mp4"
        _ = try await harness.actions.perform(.startRecording, on: running)
        _ = try await harness.actions.perform(.shutdown, on: running)
        XCTAssertEqual(harness.runner.commandLines, [
            "adb -s emulator-5554 shell screenrecord \(remote)",
            "adb -s emulator-5554 shell pkill -2 screenrecord",
            "adb -s emulator-5554 pull \(remote) \(local.path)",
            "adb -s emulator-5554 shell rm \(remote)",
            "adb -s emulator-5554 emu kill"
        ])
    }

    func testShutdownOfAStoppedAvdIsRejected() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.shutdown, on: stopped)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .invalidState("Pixel 8 API 34 is not running."))
        }
    }

    func testColdBootOfARunningEmulatorKillsWaitsThenRelaunches() async throws {
        let killed = LockedValue(false)
        let harness = makeHarness { invocation in
            switch invocation.commandLine {
            case "adb -s emulator-5554 emu avd name":
                return .success("Pixel_8_API_34\r\nOK\r\n")
            case "adb -s emulator-5554 emu kill":
                killed.mutate { $0 = true }
                return .success("OK: killing emulator, bye bye\r\nOK\r\n")
            case "adb devices -l":
                return .success(killed.value ? emptyListing : runningListing)
            default:
                return .success()
            }
        }
        _ = try await harness.actions.perform(.coldBoot, on: running)
        XCTAssertEqual(harness.runner.commandLines, [
            "adb -s emulator-5554 emu avd name",
            "adb -s emulator-5554 emu kill",
            "adb devices -l",
            "emulator -avd Pixel_8_API_34 -no-snapshot-load"
        ])
    }

    func testColdBootOfAStoppedAvdSkipsTheKill() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.coldBoot, on: stopped)
        XCTAssertEqual(harness.runner.commandLines, ["emulator -avd Pixel_8_API_34 -no-snapshot-load"])
    }

    func testWipeUsesWipeDataFlag() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.wipe, on: stopped)
        XCTAssertEqual(harness.runner.commandLines, ["emulator -avd Pixel_8_API_34 -wipe-data"])
    }

    func testDeleteOfAStoppedAvd() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.delete, on: stopped)
        XCTAssertEqual(harness.runner.commandLines, ["avdmanager delete avd -n Pixel_8_API_34"])
    }

    func testDeleteOfARunningEmulatorStopsItFirst() async throws {
        let killed = LockedValue(false)
        let harness = makeHarness { invocation in
            switch invocation.commandLine {
            case "adb -s emulator-5554 emu avd name":
                return .success("Pixel_8_API_34\r\nOK\r\n")
            case "adb -s emulator-5554 emu kill":
                killed.mutate { $0 = true }
                return .success("OK\r\n")
            case "adb devices -l":
                return .success(killed.value ? emptyListing : runningListing)
            default:
                return .success()
            }
        }
        _ = try await harness.actions.perform(.delete, on: running)
        XCTAssertEqual(harness.runner.commandLines.last, "avdmanager delete avd -n Pixel_8_API_34")
    }

    func testRecordingRecordsOnDevicePullsAndCleansUp() async throws {
        let harness = makeHarness()
        let local = harness.file("Launchdot-Recording-Galaxy-A54-20261201-143005.mp4")
        let remote = "/sdcard/Launchdot-Recording-Galaxy-A54-20261201-143005.mp4"

        let started = try await harness.actions.perform(.startRecording, on: phone)
        XCTAssertEqual(started, .done)
        XCTAssertEqual(harness.runner.commandLines, ["adb -s R5CT20ABCDE shell screenrecord \(remote)"])

        let stopped = try await harness.actions.perform(.stopRecording, on: phone)
        XCTAssertEqual(stopped, .file(local))
        XCTAssertEqual(Array(harness.runner.commandLines.dropFirst()), [
            "adb -s R5CT20ABCDE shell pkill -2 screenrecord",
            "adb -s R5CT20ABCDE pull \(remote) \(local.path)",
            "adb -s R5CT20ABCDE shell rm \(remote)"
        ])
    }

    func testInstallApkUsesAdb() async throws {
        let harness = makeHarness { _ in .success("Performing Streamed Install\nSuccess\n") }
        _ = try await harness.actions.perform(.install(URL(fileURLWithPath: "/tmp/app.apk")), on: phone)
        XCTAssertEqual(harness.runner.commandLines, ["adb -s R5CT20ABCDE install -r /tmp/app.apk"])
    }

    func testInstallAabUsesBundletool() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.install(URL(fileURLWithPath: "/tmp/app.aab")), on: running)
        let lines = harness.runner.commandLines
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("bundletool build-apks --bundle=/tmp/app.aab"))
        XCTAssertTrue(lines[0].contains("--device-id=emulator-5554"))
        XCTAssertTrue(lines[1].hasPrefix("bundletool install-apks"))
    }

    func testInstallingAnIosArtifactOnAndroidIsUnsupported() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.install(URL(fileURLWithPath: "/tmp/Runner.app")), on: phone)
            XCTFail("Expected failure")
        } catch {
            guard case .unsupported = error as? DeviceActionError else { return XCTFail("Wrong error \(error)") }
        }
    }
}
