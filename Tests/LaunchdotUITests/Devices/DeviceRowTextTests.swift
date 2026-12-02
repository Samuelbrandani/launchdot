import XCTest
import LaunchdotCore
@testable import LaunchdotUI

final class DeviceRowTextTests: XCTestCase {
    func testSubtitleNamesKindAndState() {
        XCTAssertEqual(
            DeviceRowText.subtitle(for: Device(id: "a", name: "iPhone 16", platform: .ios, kind: .simulator, state: .booted)),
            "iOS Simulator · Booted"
        )
        XCTAssertEqual(
            DeviceRowText.subtitle(for: Device(id: "b", name: "Pixel", platform: .android, kind: .emulator, state: .available)),
            "Android Emulator · Stopped"
        )
        XCTAssertEqual(
            DeviceRowText.subtitle(for: Device(id: "c", name: "Samuel iPhone", platform: .ios, kind: .physical, state: .offline)),
            "iPhone or iPad · Offline"
        )
        XCTAssertEqual(
            DeviceRowText.subtitle(for: Device(id: "d", name: "Galaxy", platform: .android, kind: .physical, state: .booted)),
            "Android device · Booted"
        )
    }

    func testRunningAppReplacesTheBootStateInTheSubtitle() {
        let device = Device(id: "emulator-5554", name: "Pixel 8", platform: .android, kind: .emulator, state: .booted)
        XCTAssertEqual(
            DeviceRowText.subtitle(for: device, app: DeviceAppInfo(projectName: "app", targetName: "dev", status: .running)),
            "app · dev · running"
        )
        XCTAssertEqual(
            DeviceRowText.subtitle(for: device, app: DeviceAppInfo(projectName: "app", targetName: "dev", status: .building)),
            "app · dev · building"
        )
    }

    func testOnlyLiveSessionsMarkADevice() {
        XCTAssertTrue(DeviceAppInfo(projectName: "app", targetName: "dev", status: .reloading).isLive)
        XCTAssertFalse(DeviceAppInfo(projectName: "app", targetName: "dev", status: .stopped).isLive)
        XCTAssertFalse(DeviceAppInfo(projectName: "app", targetName: "dev", status: .failed).isLive)
    }

    func testImmediateActionsMapOneToOne() {
        XCTAssertEqual(DeviceMenuItem.boot.immediateAction, .boot)
        XCTAssertEqual(DeviceMenuItem.shutdown.immediateAction, .shutdown)
        XCTAssertEqual(DeviceMenuItem.coldBoot.immediateAction, .coldBoot)
        XCTAssertEqual(DeviceMenuItem.wipe.immediateAction, .wipe)
        XCTAssertEqual(DeviceMenuItem.delete.immediateAction, .delete)
        XCTAssertEqual(DeviceMenuItem.screenshot.immediateAction, .screenshot)
        XCTAssertEqual(DeviceMenuItem.startRecording.immediateAction, .startRecording)
        XCTAssertEqual(DeviceMenuItem.stopRecording.immediateAction, .stopRecording)
        XCTAssertEqual(DeviceMenuItem.lightMode.immediateAction, .setAppearance(dark: false))
        XCTAssertEqual(DeviceMenuItem.darkMode.immediateAction, .setAppearance(dark: true))
        XCTAssertEqual(DeviceMenuItem.networkOn.immediateAction, .setNetwork(enabled: true))
        XCTAssertEqual(DeviceMenuItem.networkOff.immediateAction, .setNetwork(enabled: false))
    }

    func testPromptedAndClipboardItemsHaveNoImmediateAction() {
        for item in [DeviceMenuItem.openDeepLink, .setLocation, .install, .copyID, .copyName] {
            XCTAssertNil(item.immediateAction, "\(item)")
        }
    }
}
