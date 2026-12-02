import XCTest
@testable import LaunchdotCore

final class AdbParserTests: XCTestCase {
    func testDevicesSkipDaemonNoticesAndParseFields() throws {
        let devices = AdbParser.devices(from: try Fixture.text("adb-devices-l.txt"))
        XCTAssertEqual(devices.map(\.serial), ["emulator-5554", "R5CT20ABCDE", "192.168.0.42:5555", "ZY22XXXXXXX"])
        XCTAssertEqual(devices.map(\.state), [.device, .device, .offline, .unauthorized])
        XCTAssertEqual(devices[1].model, "SM_A546E")
        XCTAssertEqual(devices[1].product, "a54xnsxx")
        XCTAssertEqual(devices[1].transportID, "2")
        XCTAssertNil(devices[3].model)
    }

    func testEmulatorDetection() throws {
        let devices = AdbParser.devices(from: try Fixture.text("adb-devices-l.txt"))
        XCTAssertEqual(devices.map(\.isEmulator), [true, false, false, false])
    }

    func testConversionToDevice() throws {
        let devices = AdbParser.devices(from: try Fixture.text("adb-devices-l.txt"))
        XCTAssertEqual(devices[0].device, Device(id: "emulator-5554", name: "sdk gphone64 arm64", platform: .android, kind: .emulator, state: .booted))
        XCTAssertEqual(devices[1].device, Device(id: "R5CT20ABCDE", name: "SM A546E", platform: .android, kind: .physical, state: .booted))
        XCTAssertEqual(devices[2].device.state, .offline)
        XCTAssertEqual(devices[3].device.name, "ZY22XXXXXXX")
        XCTAssertEqual(devices[3].device.state, .offline)
    }

    func testMissingHeaderYieldsNothing() {
        XCTAssertEqual(AdbParser.devices(from: "error: no devices/emulators found\n"), [])
        XCTAssertEqual(AdbParser.devices(from: ""), [])
    }

    func testEmptyList() {
        XCTAssertEqual(AdbParser.devices(from: "List of devices attached\n\n"), [])
    }

    func testAvdNameStopsAtOk() throws {
        XCTAssertEqual(AdbParser.avdName(from: try Fixture.text("adb-emu-avd-name.txt")), "Pixel_8_API_34")
    }

    func testAvdNameMissing() {
        XCTAssertNil(AdbParser.avdName(from: "OK\r\n"))
        XCTAssertNil(AdbParser.avdName(from: ""))
    }

    func testActivityStartSuccess() throws {
        XCTAssertNoThrow(try AdbParser.checkActivityStart(Fixture.text("am-start-success.txt")))
    }

    func testActivityStartFailureCarriesTheToolMessage() throws {
        let text = try Fixture.text("am-start-failure.txt")
        XCTAssertThrowsError(try AdbParser.checkActivityStart(text)) { error in
            XCTAssertEqual(
                error as? DeviceActionError,
                .rejected("Activity not started, unable to resolve Intent { act=android.intent.action.VIEW dat=nope://x flg=0x10000000 }")
            )
        }
    }

    func testInstallFailureMessage() throws {
        let text = try Fixture.text("adb-install-failure.txt")
        XCTAssertThrowsError(try AdbParser.checkInstall(text)) { error in
            XCTAssertEqual(
                error as? DeviceActionError,
                .rejected("INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package com.isalab.atende signatures do not match newer version; ignoring!")
            )
        }
    }

    func testInstallSuccess() {
        XCTAssertNoThrow(try AdbParser.checkInstall("Performing Streamed Install\nSuccess\n"))
    }
}
