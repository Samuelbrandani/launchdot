import XCTest
@testable import LaunchdotCore

final class DeviceMenuItemTests: XCTestCase {
    private func available(on device: Device, recording: Bool = false) -> Set<DeviceMenuItem> {
        Set(DeviceMenuItem.allCases.filter { $0.isAvailable(on: device, isRecording: recording) })
    }

    func testBootedSimulator() {
        XCTAssertEqual(available(on: TestDevices.simulator), [
            .shutdown, .wipe, .delete, .screenshot, .startRecording, .openDeepLink, .setLocation,
            .lightMode, .darkMode, .install, .copyID, .copyName
        ])
    }

    func testShutdownSimulatorOffersBootAndMaintenanceOnly() {
        XCTAssertEqual(available(on: TestDevices.shutdownSimulator), [.boot, .wipe, .delete, .copyID, .copyName])
    }

    func testRunningEmulator() {
        XCTAssertEqual(available(on: TestDevices.runningEmulator), [
            .shutdown, .coldBoot, .wipe, .delete, .screenshot, .startRecording, .openDeepLink, .setLocation,
            .lightMode, .darkMode, .networkOn, .networkOff, .install, .copyID, .copyName
        ])
    }

    func testStoppedEmulator() {
        XCTAssertEqual(available(on: TestDevices.stoppedEmulator), [.boot, .coldBoot, .wipe, .delete, .copyID, .copyName])
    }

    func testPhysicalAndroid() {
        XCTAssertEqual(available(on: TestDevices.androidPhone), [
            .screenshot, .startRecording, .openDeepLink, .lightMode, .darkMode, .networkOn, .networkOff, .install, .copyID, .copyName
        ])
    }

    func testPhysicalIPhone() {
        XCTAssertEqual(available(on: TestDevices.iPhone), [.install, .copyID, .copyName])
    }

    func testRecordingSwapsStartForStop() {
        let items = available(on: TestDevices.simulator, recording: true)
        XCTAssertTrue(items.contains(.stopRecording))
        XCTAssertFalse(items.contains(.startRecording))
    }

    func testDestructiveItems() {
        XCTAssertEqual(Set(DeviceMenuItem.allCases.filter(\.isDestructive)), [.wipe, .delete])
    }
}
