import XCTest
@testable import LaunchdotCore

final class DeviceActionRunnerInstallTests: XCTestCase {
    private func makeHarness(_ responder: @escaping ScriptedCommandRunner.Responder = { _ in .success() }) -> RunnerHarness {
        let harness = RunnerHarness(responder: responder)
        addTeardownBlock { harness.cleanUp() }
        return harness
    }

    private func makeAppBundle() throws -> AppArtifact {
        let bundle = FileManager.default.temporaryDirectory.appendingPathComponent("Runner-\(UUID().uuidString).app")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        try Fixture.data("Info.plist.xml").write(to: bundle.appendingPathComponent("Info.plist"))
        addTeardownBlock { try? FileManager.default.removeItem(at: bundle) }
        return try XCTUnwrap(AppArtifact(url: bundle))
    }

    func testPhysicalIPhoneInstallsThroughDevicectl() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.install(URL(fileURLWithPath: "/tmp/App.ipa")), on: TestDevices.iPhone)
        XCTAssertEqual(harness.runner.commandLines, [
            "xcrun devicectl device install app --device 00008110-001A2B3C4D5E6F01 /tmp/App.ipa"
        ])
    }

    func testPhysicalIPhoneSupportsNothingElse() async {
        let harness = makeHarness()
        for action in [DeviceAction.screenshot, .boot, .setAppearance(dark: true)] {
            do {
                _ = try await harness.actions.perform(action, on: TestDevices.iPhone)
                XCTFail("Expected failure for \(action)")
            } catch {
                guard case .unsupported = error as? DeviceActionError else { return XCTFail("Wrong error \(error)") }
            }
        }
        XCTAssertTrue(harness.runner.invocations.value.isEmpty)
    }

    func testLaunchOnSimulatorReadsTheBundleIdentifier() async throws {
        let harness = makeHarness()
        try await harness.actions.launchInstalled(try makeAppBundle(), on: TestDevices.simulator)
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl launch \(TestDevices.simulator.id) com.isalab.atende.dev"])
    }

    func testLaunchOnPhysicalIPhoneUsesDevicectl() async throws {
        let harness = makeHarness()
        try await harness.actions.launchInstalled(try makeAppBundle(), on: TestDevices.iPhone)
        XCTAssertEqual(harness.runner.commandLines, [
            "xcrun devicectl device process launch --device 00008110-001A2B3C4D5E6F01 com.isalab.atende.dev"
        ])
    }

    func testLaunchOnAndroidUsesMonkeyWithThePackageName() async throws {
        let harness = makeHarness { invocation in
            invocation.executable.lastPathComponent == "aapt2" ? .success("com.isalab.atende\n") : .success()
        }
        try await harness.actions.launchInstalled(try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/app.apk"))), on: TestDevices.androidPhone)
        XCTAssertEqual(harness.runner.commandLines, [
            "aapt2 dump packagename /tmp/app.apk",
            "adb -s R5CT20ABCDE shell monkey -p com.isalab.atende -c android.intent.category.LAUNCHER 1"
        ])
    }

    func testCoordinatorInstallWithoutLaunch() async throws {
        let harness = makeHarness { _ in .success("Success\n") }
        let artifact = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/app.apk")))
        let outcome = try await InstallCoordinator(runner: harness.actions).install(artifact, on: TestDevices.androidPhone, launchAfter: false)
        XCTAssertEqual(outcome, .installed)
        XCTAssertEqual(harness.runner.commandLines, ["adb -s R5CT20ABCDE install -r /tmp/app.apk"])
    }

    func testCoordinatorInstallThenLaunch() async throws {
        let harness = makeHarness { invocation in
            invocation.executable.lastPathComponent == "aapt2" ? .success("com.isalab.atende\n") : .success("Success\n")
        }
        let artifact = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/app.apk")))
        let outcome = try await InstallCoordinator(runner: harness.actions).install(artifact, on: TestDevices.androidPhone, launchAfter: true)
        XCTAssertEqual(outcome, .launched)
        XCTAssertEqual(harness.runner.commandLines.count, 3)
    }

    func testCoordinatorReportsLaunchFailureWithoutFailingTheInstall() async throws {
        let harness = makeHarness { invocation in
            invocation.executable.lastPathComponent == "aapt2" ? .failure(1, "aapt2: error: not a valid apk") : .success("Success\n")
        }
        let artifact = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/app.apk")))
        let outcome = try await InstallCoordinator(runner: harness.actions).install(artifact, on: TestDevices.androidPhone, launchAfter: true)
        XCTAssertEqual(outcome, .installedLaunchFailed("aapt2 failed: aapt2: error: not a valid apk"))
    }

    func testCoordinatorPropagatesInstallFailure() async throws {
        let harness = makeHarness { _ in .failure(1, "adb: failed to install /tmp/app.apk: Failure [INSTALL_FAILED_NO_MATCHING_ABIS]") }
        let artifact = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/app.apk")))
        do {
            _ = try await InstallCoordinator(runner: harness.actions).install(artifact, on: TestDevices.androidPhone, launchAfter: true)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .rejected("INSTALL_FAILED_NO_MATCHING_ABIS"))
        }
    }

    func testToolboxSharesRecordingsAcrossRunners() async throws {
        let runner = ScriptedCommandRunner()
        let toolbox = DeviceToolbox(environment: [:], runner: runner, locator: .fake)
        let first = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-a-\(UUID().uuidString)")
        let second = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-b-\(UUID().uuidString)")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        _ = try await toolbox.actionRunner(outputDirectory: first).perform(.startRecording, on: TestDevices.simulator)
        let result = try await toolbox.actionRunner(outputDirectory: second).perform(.stopRecording, on: TestDevices.simulator)
        guard case .file(let url) = result else { return XCTFail("Expected a file") }
        XCTAssertEqual(url.deletingLastPathComponent().path, first.path)
        XCTAssertEqual(runner.started.value[0].interruptCount.value, 1)
    }

    func testToolboxReportsBundletoolAvailability() {
        let present = DeviceToolbox(environment: [:], runner: ScriptedCommandRunner(), locator: .fake)
        XCTAssertTrue(present.isBundletoolAvailable)
        let absent = DeviceToolbox(
            environment: [:],
            runner: ScriptedCommandRunner(),
            locator: ToolLocator(environment: [:], isExecutable: { _ in false }, listDirectory: { _ in [] })
        )
        XCTAssertFalse(absent.isBundletoolAvailable)
    }
}
