import XCTest
@testable import LaunchdotCore

final class SupportMatrixTests: XCTestCase {
    private func supports(_ action: DeviceAction, _ device: Device) -> Bool {
        DeviceActionSupport.supports(action, on: device)
    }

    private func assertRow(
        _ action: DeviceAction,
        simulator: Bool,
        emulator: Bool,
        physicalAndroid: Bool,
        physicalIOS: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(supports(action, TestDevices.simulator), simulator, "simulator \(action)", file: file, line: line)
        XCTAssertEqual(supports(action, TestDevices.runningEmulator), emulator, "emulator \(action)", file: file, line: line)
        XCTAssertEqual(supports(action, TestDevices.androidPhone), physicalAndroid, "physical android \(action)", file: file, line: line)
        XCTAssertEqual(supports(action, TestDevices.iPhone), physicalIOS, "physical ios \(action)", file: file, line: line)
        XCTAssertFalse(supports(action, TestDevices.chrome), "web \(action)", file: file, line: line)
    }

    func testBootShutdownWipeDelete() {
        for action in [DeviceAction.boot, .shutdown, .wipe, .delete] {
            assertRow(action, simulator: true, emulator: true, physicalAndroid: false, physicalIOS: false)
        }
    }

    func testColdBootIsAndroidEmulatorOnly() {
        assertRow(.coldBoot, simulator: false, emulator: true, physicalAndroid: false, physicalIOS: false)
    }

    func testCaptureLinksAndAppearanceCoverAndroidPhones() {
        let link = URL(string: "myapp://home")!
        for action in [DeviceAction.screenshot, .startRecording, .stopRecording, .openDeepLink(link), .setAppearance(dark: true)] {
            assertRow(action, simulator: true, emulator: true, physicalAndroid: true, physicalIOS: false)
        }
    }

    func testLocationIsEmulatorAndSimulatorOnly() {
        assertRow(.setLocation(latitude: 1, longitude: 2), simulator: true, emulator: true, physicalAndroid: false, physicalIOS: false)
    }

    func testNetworkIsAndroidOnly() {
        assertRow(.setNetwork(enabled: false), simulator: false, emulator: true, physicalAndroid: true, physicalIOS: false)
    }

    func testInstallDependsOnTheArtifact() {
        assertRow(.install(URL(fileURLWithPath: "/tmp/app.apk")), simulator: false, emulator: true, physicalAndroid: true, physicalIOS: false)
        assertRow(.install(URL(fileURLWithPath: "/tmp/app.aab")), simulator: false, emulator: true, physicalAndroid: true, physicalIOS: false)
        assertRow(.install(URL(fileURLWithPath: "/tmp/Runner.app")), simulator: true, emulator: false, physicalAndroid: false, physicalIOS: true)
        assertRow(.install(URL(fileURLWithPath: "/tmp/Runner.ipa")), simulator: false, emulator: false, physicalAndroid: false, physicalIOS: true)
        assertRow(.install(URL(fileURLWithPath: "/tmp/notes.txt")), simulator: false, emulator: false, physicalAndroid: false, physicalIOS: false)
    }
}
