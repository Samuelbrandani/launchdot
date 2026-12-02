import XCTest
import LaunchdotCore
@testable import LaunchdotUI

@MainActor
final class DevicesPanelModelTests: XCTestCase {
    private let simulator = Device(id: "SIM-1", name: "iPhone 16", platform: .ios, kind: .simulator, state: .booted)
    private let phone = Device(id: "R5CT20ABCDE", name: "Galaxy A54", platform: .android, kind: .physical, state: .booted)
    private let runningEmulator = Device(id: "emulator-5554", name: "Pixel 8", platform: .android, kind: .emulator, state: .booted)
    private let stoppedEmulator = Device(id: "Pixel_8_API_34", name: "Pixel 8 API 34", platform: .android, kind: .emulator, state: .available)

    private struct Harness {
        let model: DevicesPanelModel
        let runner: StubCommandRunner
        let clipboard: RecordingClipboard
        let history: DeviceHistoryStore
        let preferences: PreferencesStore
        let outputDirectory: URL
    }

    private func makeHarness(
        flutterDevices: [Device] = [],
        projectID: String? = "/work/app",
        responder: @escaping StubCommandRunner.Responder = { _ in .ok() }
    ) -> Harness {
        let suite = "launchdot.ui.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let outputDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-ui-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: outputDirectory)
        }
        let preferences = PreferencesStore(defaults: defaults)
        preferences.set(outputDirectory, for: DevicePreferences.outputDirectory)
        let runner = StubCommandRunner(responder)
        let clipboard = RecordingClipboard()
        let history = DeviceHistoryStore(preferences: preferences)
        let model = DevicesPanelModel(
            flutterDevices: { flutterDevices },
            toolbox: DeviceToolbox(environment: [:], runner: runner, locator: .everythingPresent),
            preferences: preferences,
            history: history,
            clipboard: clipboard
        )
        model.projectID = { projectID }
        return Harness(model: model, runner: runner, clipboard: clipboard, history: history, preferences: preferences, outputDirectory: outputDirectory)
    }

    func testRefreshMergesEverySource() async {
        let simulators = #"{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-18-2":[{"udid":"SIM-1","name":"iPhone 16","state":"Shutdown","isAvailable":true}]}}"#
        let harness = makeHarness { invocation in
            switch invocation.commandLine {
            case "xcrun simctl list -j devices available": return .ok(simulators)
            case "adb devices -l": return .ok("List of devices attached\nR5CT20ABCDE device model:SM_A546E\n\n")
            case "avdmanager list avd": return .ok("Available Android Virtual Devices:\n    Name: Pixel_8_API_34\n  Device: pixel_8 (Google)\n---------\n")
            default: return .ok()
            }
        }
        await harness.model.refresh()
        XCTAssertEqual(harness.model.devices.map(\.name), ["SM A546E", "iPhone 16", "Pixel 8 API 34"])
        XCTAssertFalse(harness.model.isRefreshing)
    }

    func testScreenshotIsCopiedToTheClipboardAndReported() async {
        let harness = makeHarness()
        await harness.model.perform(.screenshot, on: simulator)
        let copied = harness.clipboard.files
        XCTAssertEqual(copied.count, 1)
        XCTAssertTrue(copied[0].lastPathComponent.hasPrefix("Launchdot-Screenshot-iPhone-16-"))
        XCTAssertEqual(copied[0].deletingLastPathComponent().path, harness.outputDirectory.path)
        XCTAssertEqual(harness.model.feedback, .saved(copied[0]))
    }

    func testDeepLinkIsRecordedForTheActiveProject() async {
        let harness = makeHarness()
        let link = URL(string: "isaatende://agenda/42")!
        await harness.model.perform(.openDeepLink(link), on: simulator)
        XCTAssertEqual(harness.history.history(for: "/work/app").deepLinks, [link])
        XCTAssertEqual(harness.model.feedback, .done("Opened link on iPhone 16"))
        XCTAssertEqual(harness.model.currentHistory.deepLinks, [link])
    }

    func testLocationIsRecordedInTheGlobalBucketWithoutAProject() async {
        let harness = makeHarness(projectID: nil)
        await harness.model.perform(.setLocation(latitude: -23.5505, longitude: -46.6333), on: simulator)
        XCTAssertEqual(harness.history.history(for: nil).locations, [SavedLocation(latitude: -23.5505, longitude: -46.6333)])
    }

    func testFailureBecomesFeedbackAndRecordsNothing() async {
        let harness = makeHarness { _ in .fail("Invalid device state") }
        await harness.model.perform(.openDeepLink(URL(string: "isaatende://x")!), on: simulator)
        XCTAssertEqual(harness.model.feedback, .failed("xcrun failed: Invalid device state"))
        XCTAssertEqual(harness.history.history(for: "/work/app"), .empty)
    }

    func testRecordingStateFollowsStartAndStop() async {
        let harness = makeHarness()
        await harness.model.perform(.startRecording, on: simulator)
        XCTAssertTrue(harness.model.recordingDeviceIDs.contains("SIM-1"))
        await harness.model.perform(.stopRecording, on: simulator)
        XCTAssertFalse(harness.model.recordingDeviceIDs.contains("SIM-1"))
        XCTAssertEqual(harness.clipboard.files.count, 1)
        XCTAssertTrue(harness.clipboard.files[0].lastPathComponent.hasSuffix(".mp4"))
    }

    func testShutdownEndsTheRecordingInThePanel() async {
        let harness = makeHarness()
        await harness.model.perform(.startRecording, on: simulator)
        XCTAssertTrue(harness.model.recordingDeviceIDs.contains("SIM-1"))
        await harness.model.perform(.shutdown, on: simulator)
        XCTAssertFalse(harness.model.recordingDeviceIDs.contains("SIM-1"))
    }

    func testFailedStopEndsTheRecordingInThePanel() async {
        let harness = makeHarness { invocation in
            invocation.commandLine.contains(" pull ") ? .fail("remote object does not exist") : .ok()
        }
        await harness.model.perform(.startRecording, on: phone)
        XCTAssertTrue(harness.model.recordingDeviceIDs.contains("R5CT20ABCDE"))
        await harness.model.perform(.stopRecording, on: phone)
        guard case .failed = harness.model.feedback else {
            return XCTFail("expected a failed stop, got \(String(describing: harness.model.feedback))")
        }
        XCTAssertFalse(harness.model.recordingDeviceIDs.contains("R5CT20ABCDE"))
    }

    func testReplacingTheToolboxKeepsRecordings() async {
        let harness = makeHarness()
        await harness.model.perform(.startRecording, on: simulator)
        harness.model.replaceToolbox(DeviceToolbox(environment: [:], runner: harness.runner, locator: .everythingPresent, recordings: harness.model.toolbox.recordings))
        XCTAssertTrue(harness.model.recordingDeviceIDs.contains("SIM-1"))
        let stillRecording = await harness.model.toolbox.recordings.isRecording("SIM-1")
        XCTAssertTrue(stillRecording)
        await harness.model.perform(.stopRecording, on: simulator)
        XCTAssertFalse(harness.model.recordingDeviceIDs.contains("SIM-1"))
        let recordingAfterStop = await harness.model.toolbox.recordings.isRecording("SIM-1")
        XCTAssertFalse(recordingAfterStop)
        XCTAssertEqual(harness.clipboard.files.count, 1)
    }

    func testDestructiveActionsAskForConfirmation() {
        let harness = makeHarness()
        XCTAssertEqual(harness.model.confirmation(for: .wipe, on: simulator)?.isDestructive, true)
        XCTAssertEqual(harness.model.confirmation(for: .delete, on: simulator)?.confirmLabel, "Delete")
        XCTAssertNil(harness.model.confirmation(for: .screenshot, on: simulator))
    }

    func testBootIsNotConfirmedByThePanelModel() {
        let harness = makeHarness()
        XCTAssertNil(harness.model.confirmation(for: .boot, on: stoppedEmulator))
        XCTAssertNil(harness.model.confirmation(for: .coldBoot, on: stoppedEmulator))
    }

    func testOnlyStartingAStoppedAndroidEmulatorLaunchesOne() {
        let harness = makeHarness()
        XCTAssertTrue(harness.model.launchesAndroidEmulator(.boot, on: stoppedEmulator))
        XCTAssertTrue(harness.model.launchesAndroidEmulator(.coldBoot, on: stoppedEmulator))
        XCTAssertFalse(harness.model.launchesAndroidEmulator(.coldBoot, on: runningEmulator))
        XCTAssertTrue(harness.model.launchesAndroidEmulator(.wipe, on: stoppedEmulator))
        XCTAssertFalse(harness.model.launchesAndroidEmulator(.wipe, on: runningEmulator))
        XCTAssertFalse(harness.model.launchesAndroidEmulator(.screenshot, on: stoppedEmulator))
        XCTAssertFalse(harness.model.launchesAndroidEmulator(.boot, on: simulator))
    }

    func testAvdNameOfARunningEmulatorComesFromAdb() async {
        let harness = makeHarness(flutterDevices: [runningEmulator]) { invocation in
            switch invocation.commandLine {
            case "adb devices -l":
                return .ok("List of devices attached\nemulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:1\n\n")
            case "adb -s emulator-5554 emu avd name":
                return .ok("Pixel_8_API_34\r\nOK\r\n")
            default:
                return .ok()
            }
        }
        await harness.model.refresh()
        XCTAssertEqual(harness.model.avdName(for: runningEmulator), "Pixel_8_API_34")
    }

    func testAvdNameOfAStoppedEmulatorIsItsIDAndOtherDevicesHaveNone() {
        let harness = makeHarness()
        XCTAssertEqual(harness.model.avdName(for: stoppedEmulator), "Pixel_8_API_34")
        XCTAssertNil(harness.model.avdName(for: phone))
        XCTAssertNil(harness.model.avdName(for: simulator))
    }

    func testReplacingTheToolboxRoutesActionsToTheNewTools() async {
        let harness = makeHarness()
        let replacement = StubCommandRunner()
        harness.model.replaceToolbox(DeviceToolbox(environment: [:], runner: replacement, locator: .everythingPresent))
        await harness.model.perform(.screenshot, on: simulator)
        XCTAssertTrue(harness.runner.commandLines.isEmpty)
        XCTAssertFalse(replacement.commandLines.isEmpty)
    }

    func testDropAcceptsBuildsOnly() {
        let harness = makeHarness()
        XCTAssertFalse(harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/notes.txt")]))
        XCTAssertNil(harness.model.pendingInstall)
        XCTAssertTrue(harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/notes.txt"), URL(fileURLWithPath: "/tmp/app.apk")]))
        XCTAssertEqual(harness.model.pendingInstall?.displayName, "app.apk")
    }

    func testChooserListsOnlyCompatibleBootedDevices() async {
        let harness = makeHarness(flutterDevices: [simulator, phone, runningEmulator, stoppedEmulator])
        await harness.model.refresh()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        XCTAssertEqual(Set(harness.model.eligibleInstallDevices.map(\.id)), ["R5CT20ABCDE", "emulator-5554"])
    }

    func testInstallPendingInstallsAndClosesTheChooser() async {
        let harness = makeHarness(flutterDevices: [phone]) { _ in .ok("Performing Streamed Install\nSuccess\n") }
        await harness.model.refresh()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        await harness.model.installPending(on: phone, launchAfter: false)
        XCTAssertTrue(harness.runner.commandLines.contains("adb -s R5CT20ABCDE install -r /tmp/app.apk"))
        XCTAssertNil(harness.model.pendingInstall)
        XCTAssertEqual(harness.model.installState, .idle)
        XCTAssertEqual(harness.model.feedback, .done("Installed app.apk on Galaxy A54"))
    }

    func testInstallThenLaunchReportsBoth() async {
        let harness = makeHarness(flutterDevices: [phone]) { invocation in
            invocation.executable.lastPathComponent == "aapt2" ? .ok("com.isalab.atende\n") : .ok("Success\n")
        }
        await harness.model.refresh()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        await harness.model.installPending(on: phone, launchAfter: true)
        XCTAssertEqual(harness.model.feedback, .done("Installed and launched app.apk on Galaxy A54"))
    }

    func testInstallFailureKeepsTheChooserOpen() async {
        let harness = makeHarness(flutterDevices: [phone]) { _ in .fail("adb: failed to install /tmp/app.apk: Failure [INSTALL_FAILED_NO_MATCHING_ABIS]") }
        await harness.model.refresh()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        await harness.model.installPending(on: phone, launchAfter: true)
        XCTAssertNotNil(harness.model.pendingInstall)
        XCTAssertEqual(harness.model.installState, .failed("INSTALL_FAILED_NO_MATCHING_ABIS"))
    }

    func testDropDuringInstallIsRejected() async {
        let gate = DispatchSemaphore(value: 0)
        let harness = makeHarness(flutterDevices: [phone]) { invocation in
            if invocation.commandLine.contains(" install ") { gate.wait() }
            return .ok("Success\n")
        }
        await harness.model.refresh()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        let install = Task { await harness.model.installPending(on: phone, launchAfter: false) }
        while !harness.model.isInstalling { await Task.yield() }
        XCTAssertFalse(harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/other.ipa")]))
        XCTAssertEqual(harness.model.pendingInstall?.displayName, "app.apk")
        XCTAssertEqual(harness.model.installState, .installing(deviceID: phone.id))
        gate.signal()
        await install.value
        XCTAssertEqual(harness.model.feedback, .done("Installed app.apk on Galaxy A54"))
    }

    func testCancelInstallResetsState() {
        let harness = makeHarness()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        harness.model.cancelInstall()
        XCTAssertNil(harness.model.pendingInstall)
        XCTAssertEqual(harness.model.installState, .idle)
    }

    func testOutputDirectoryChangePersists() {
        let harness = makeHarness()
        let chosen = URL(fileURLWithPath: "/Users/dev/Captures", isDirectory: true)
        harness.model.setOutputDirectory(chosen)
        XCTAssertEqual(harness.model.outputDirectory, chosen)
        XCTAssertEqual(harness.preferences.value(for: DevicePreferences.outputDirectory), chosen)
    }

    func testCopyIDAndName() {
        let harness = makeHarness()
        harness.model.copyID(simulator)
        harness.model.copyName(simulator)
        XCTAssertEqual(harness.clipboard.texts, ["SIM-1", "iPhone 16"])
    }
}
