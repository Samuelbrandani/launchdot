import XCTest
@testable import LaunchdotCore

final class AdbClientTests: XCTestCase {
    private let serial = "emulator-5554"

    private func makeClient(_ runner: ScriptedCommandRunner) -> AdbClient {
        AdbClient(environment: [:], runner: runner, locator: .fake)
    }

    func testDevicesUsesLongFormat() async throws {
        let listing = try Fixture.text("adb-devices-l.txt")
        let runner = ScriptedCommandRunner { _ in .success(listing) }
        let devices = try await makeClient(runner).devices()
        XCTAssertEqual(devices.count, 4)
        XCTAssertEqual(runner.commandLines, ["adb devices -l"])
    }

    func testAvdNameOfRunningEmulator() async throws {
        let text = try Fixture.text("adb-emu-avd-name.txt")
        let runner = ScriptedCommandRunner { _ in .success(text) }
        let name = try await makeClient(runner).avdName(serial: serial)
        XCTAssertEqual(name, "Pixel_8_API_34")
        XCTAssertEqual(runner.commandLines, ["adb -s emulator-5554 emu avd name"])
    }

    func testKillEmulator() async throws {
        let runner = ScriptedCommandRunner()
        try await makeClient(runner).killEmulator(serial: serial)
        XCTAssertEqual(runner.commandLines, ["adb -s emulator-5554 emu kill"])
    }

    func testScreenshotStreamsToFile() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let runner = ScriptedCommandRunner { _ in .success(data: png) }
        try await makeClient(runner).screenshot(serial: serial, to: file)
        XCTAssertEqual(runner.commandLines, ["adb -s emulator-5554 exec-out screencap -p"])
        XCTAssertEqual(runner.invocations.value[0].standardOutputFile, file)
        XCTAssertEqual(try Data(contentsOf: file), png)
    }

    func testEmptyScreenshotIsRejected() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let runner = ScriptedCommandRunner { _ in .success(data: Data()) }
        do {
            try await makeClient(runner).screenshot(serial: serial, to: file)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .rejected("The device returned an empty screenshot."))
        }
    }

    func testScreenRecordingCommands() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        _ = try client.startScreenRecording(serial: serial, remotePath: "/sdcard/clip.mp4")
        try await client.stopScreenRecording(serial: serial)
        try await client.pull(serial: serial, remotePath: "/sdcard/clip.mp4", to: URL(fileURLWithPath: "/tmp/clip.mp4"))
        try await client.remove(serial: serial, remotePath: "/sdcard/clip.mp4")
        XCTAssertEqual(runner.commandLines, [
            "adb -s emulator-5554 shell screenrecord /sdcard/clip.mp4",
            "adb -s emulator-5554 shell pkill -2 screenrecord",
            "adb -s emulator-5554 pull /sdcard/clip.mp4 /tmp/clip.mp4",
            "adb -s emulator-5554 shell rm /sdcard/clip.mp4"
        ])
    }

    func testStopRecordingToleratesNothingToKill() async throws {
        let runner = ScriptedCommandRunner { _ in .failure(1, "") }
        try await makeClient(runner).stopScreenRecording(serial: serial)
    }

    func testDeepLinkIsQuotedForTheDeviceShell() async throws {
        let runner = ScriptedCommandRunner { _ in .success("Starting: Intent { act=android.intent.action.VIEW }") }
        try await makeClient(runner).openURL(serial: serial, url: URL(string: "https://isa.example/a?b=1&c=2")!)
        XCTAssertEqual(runner.commandLines, [
            "adb -s emulator-5554 shell am start -a android.intent.action.VIEW -d 'https://isa.example/a?b=1&c=2'"
        ])
    }

    func testDeepLinkThatResolvesNothingIsRejected() async throws {
        let text = try Fixture.text("am-start-failure.txt")
        let runner = ScriptedCommandRunner { _ in .success(text) }
        do {
            try await makeClient(runner).openURL(serial: serial, url: URL(string: "nope://x")!)
            XCTFail("Expected failure")
        } catch let error as DeviceActionError {
            guard case .rejected = error else { return XCTFail("Wrong error \(error)") }
        }
    }

    func testLocationSendsLongitudeFirst() async throws {
        let runner = ScriptedCommandRunner()
        try await makeClient(runner).setLocation(serial: serial, latitude: 37.7749, longitude: -122.4194)
        XCTAssertEqual(runner.commandLines, ["adb -s emulator-5554 emu geo fix -122.419400 37.774900"])
    }

    func testNightModeAndNetwork() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        try await client.setNightMode(serial: serial, dark: true)
        try await client.setNightMode(serial: serial, dark: false)
        try await client.setNetwork(serial: serial, enabled: false)
        try await client.setNetwork(serial: serial, enabled: true)
        XCTAssertEqual(runner.commandLines, [
            "adb -s emulator-5554 shell cmd uimode night yes",
            "adb -s emulator-5554 shell cmd uimode night no",
            "adb -s emulator-5554 shell svc wifi disable",
            "adb -s emulator-5554 shell svc data disable",
            "adb -s emulator-5554 shell svc wifi enable",
            "adb -s emulator-5554 shell svc data enable"
        ])
    }

    func testInstallAndLaunch() async throws {
        let runner = ScriptedCommandRunner { _ in .success("Performing Streamed Install\nSuccess\n") }
        let client = makeClient(runner)
        try await client.install(serial: serial, apkPath: "/tmp/app.apk")
        try await client.launch(serial: serial, package: "com.isalab.atende")
        XCTAssertEqual(runner.commandLines, [
            "adb -s emulator-5554 install -r /tmp/app.apk",
            "adb -s emulator-5554 shell monkey -p com.isalab.atende -c android.intent.category.LAUNCHER 1"
        ])
    }

    func testInstallFailureSurfacesThePackageManagerReason() async throws {
        let text = try Fixture.text("adb-install-failure.txt")
        let runner = ScriptedCommandRunner { _ in .failure(1, text) }
        do {
            try await makeClient(runner).install(serial: serial, apkPath: "/tmp/app.apk")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(
                error as? DeviceActionError,
                .rejected("INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package com.isalab.atende signatures do not match newer version; ignoring!")
            )
        }
    }
}
