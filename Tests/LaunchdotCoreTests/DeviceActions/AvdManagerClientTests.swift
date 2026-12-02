import XCTest
@testable import LaunchdotCore

final class AvdManagerClientTests: XCTestCase {
    private func makeClient(_ runner: ScriptedCommandRunner) -> AvdManagerClient {
        AvdManagerClient(environment: [:], runner: runner, locator: .fake)
    }

    func testListAvds() async throws {
        let text = try Fixture.text("avdmanager-list-avd.txt")
        let runner = ScriptedCommandRunner { invocation in
            invocation.executable.lastPathComponent == "emulator" ? .success("Pixel_8_API_34\nPixel_Tablet_API_35\n") : .success(text)
        }
        let avds = try await makeClient(runner).avds()
        XCTAssertEqual(avds.map(\.name), ["Pixel_8_API_34", "Pixel_Tablet_API_35"])
        XCTAssertEqual(avds.first?.deviceProfile, "pixel_8")
        XCTAssertEqual(runner.commandLines, ["emulator -list-avds", "avdmanager list avd"])
    }

    func testListAvdsFallsBackToTheEmulatorWhenAvdmanagerNeedsANewerJDK() async throws {
        let runner = ScriptedCommandRunner { invocation in
            invocation.executable.lastPathComponent == "emulator"
                ? .success("INFO    | Storing crashdata in: /tmp/android/emu-crash.db\nflutter_emulator\n")
                : .failure(1, "This tool requires JDK 17 or later. Your version was detected as 11.0.19.")
        }
        let avds = try await makeClient(runner).avds()
        XCTAssertEqual(avds, [AvdInfo(name: "flutter_emulator")])
    }

    func testListAvdsKeepsAvdmanagerResultsWhenTheEmulatorIsMissing() async throws {
        let text = try Fixture.text("avdmanager-list-avd.txt")
        let runner = ScriptedCommandRunner { invocation in
            invocation.executable.lastPathComponent == "emulator" ? .failure(127, "not found") : .success(text)
        }
        let avds = try await makeClient(runner).avds()
        XCTAssertEqual(avds.map(\.name), ["Pixel_8_API_34", "Pixel_Tablet_API_35"])
    }

    func testListSystemImagesAndProfiles() async throws {
        let installed = try Fixture.text("sdkmanager-list-installed.txt")
        let profiles = try Fixture.text("avdmanager-list-device-compact.txt")
        let runner = ScriptedCommandRunner { invocation in
            invocation.executable.lastPathComponent == "sdkmanager" ? .success(installed) : .success(profiles)
        }
        let client = makeClient(runner)
        let images = try await client.systemImages()
        let deviceProfiles = try await client.deviceProfiles()
        XCTAssertEqual(images.count, 2)
        XCTAssertEqual(deviceProfiles.count, 6)
        XCTAssertEqual(runner.commandLines, ["sdkmanager --list_installed", "avdmanager list device -c"])
    }

    func testCreateAnswersNoToTheHardwareProfilePrompt() async throws {
        let runner = ScriptedCommandRunner()
        try await makeClient(runner).create(name: "QA_Pixel", systemImagePackage: "system-images;android-34;google_apis;arm64-v8a", deviceProfile: "pixel_8")
        XCTAssertEqual(runner.commandLines, ["avdmanager create avd -n QA_Pixel -k system-images;android-34;google_apis;arm64-v8a -d pixel_8"])
        XCTAssertEqual(runner.invocations.value[0].standardInput, "no\n")
    }

    func testCreateRejectsInvalidNames() async {
        let runner = ScriptedCommandRunner()
        do {
            try await makeClient(runner).create(name: "bad name!", systemImagePackage: "x", deviceProfile: "y")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .invalidName("bad name!"))
            XCTAssertTrue(runner.invocations.value.isEmpty)
        }
    }

    func testDelete() async throws {
        let runner = ScriptedCommandRunner()
        try await makeClient(runner).delete(name: "Pixel_8_API_34")
        XCTAssertEqual(runner.commandLines, ["avdmanager delete avd -n Pixel_8_API_34"])
    }

    func testLaunchVariants() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        try await client.launch(name: "Pixel_8_API_34", coldBoot: false, wipeData: false)
        try await client.launch(name: "Pixel_8_API_34", coldBoot: true, wipeData: false)
        try await client.launch(name: "Pixel_8_API_34", coldBoot: false, wipeData: true)
        XCTAssertEqual(runner.commandLines, [
            "emulator -avd Pixel_8_API_34",
            "emulator -avd Pixel_8_API_34 -no-snapshot-load",
            "emulator -avd Pixel_8_API_34 -wipe-data"
        ])
        XCTAssertEqual(runner.started.value.count, 3)
    }

    func testLaunchReportsAnEmulatorThatDiesImmediately() async {
        let runner = ScriptedCommandRunner(startedEarlyExit: 1)
        do {
            try await makeClient(runner).launch(name: "Pixel_8_API_34", coldBoot: false, wipeData: false)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .emulatorExited(1))
        }
    }
}
