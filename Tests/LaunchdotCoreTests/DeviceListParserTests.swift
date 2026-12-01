import XCTest
@testable import LaunchdotCore

final class DeviceListParserTests: XCTestCase {
    func testSimctlKeepsOnlyBootedAvailableIOSSimulators() throws {
        let devices = try DeviceListParser.parse(try CommandFixtures.text("simctl-booted.json"), format: .simctlJSON, platform: .ios)
        XCTAssertEqual(devices, [
            Device(id: "99999999-8888-7777-6666-555555555555", name: "iPad Air 11-inch", platform: .ios, kind: .simulator),
            Device(id: "6F2C0A5E-1B7D-4C55-9A0B-3E8D7C1F2A10", name: "iPhone 16 Pro", platform: .ios, kind: .simulator)
        ])
    }

    func testSimctlEmptyDevicesIsEmptyList() throws {
        XCTAssertEqual(try DeviceListParser.parse(#"{"devices":{}}"#, format: .simctlJSON, platform: .ios), [])
    }

    func testSimctlInvalidJsonThrows() {
        XCTAssertThrowsError(try DeviceListParser.parse("not json", format: .simctlJSON, platform: .ios)) { error in
            XCTAssertEqual(error as? DeviceListError, .invalidSimctlJSON)
        }
    }

    func testAdbPlainListing() throws {
        let devices = try DeviceListParser.parse(try CommandFixtures.text("adb-devices.txt"), format: .adbDevices, platform: .android)
        XCTAssertEqual(devices, [
            Device(id: "emulator-5554", name: "emulator-5554", platform: .android, kind: .emulator),
            Device(id: "R58M123ABC", name: "R58M123ABC", platform: .android, kind: .physical)
        ])
    }

    func testAdbLongListingUsesModelAndSkipsDaemonNoise() throws {
        let devices = try DeviceListParser.parse(try CommandFixtures.text("adb-devices-l.txt"), format: .adbDevices, platform: .android)
        XCTAssertEqual(devices, [
            Device(id: "emulator-5554", name: "sdk gphone64 arm64", platform: .android, kind: .emulator),
            Device(id: "R58M123ABC", name: "Pixel 7", platform: .android, kind: .physical)
        ])
    }

    func testAdbHeaderOnlyIsEmpty() throws {
        XCTAssertEqual(try DeviceListParser.parse("List of devices attached\n\n", format: .adbDevices, platform: .android), [])
    }

    func testLinesFormatWithTabAndBareIds() throws {
        let devices = try DeviceListParser.parse(try CommandFixtures.text("lines.txt"), format: .lines, platform: .unknown)
        XCTAssertEqual(devices, [
            Device(id: "sim-1", name: "iPhone 17", platform: .unknown, kind: .physical),
            Device(id: "browser", name: "browser", platform: .unknown, kind: .physical),
            Device(id: "chrome", name: "Chrome Dev", platform: .unknown, kind: .physical)
        ])
    }

    func testLinesFormatOnWebPlatformProducesBrowsers() throws {
        let devices = try DeviceListParser.parse("browser\tBrowser\n", format: .lines, platform: .web)
        XCTAssertEqual(devices, [Device(id: "browser", name: "Browser", platform: .web, kind: .browser)])
    }

    func testLinesFormatEmptyOutput() throws {
        XCTAssertEqual(try DeviceListParser.parse("", format: .lines, platform: .unknown), [])
    }
}
