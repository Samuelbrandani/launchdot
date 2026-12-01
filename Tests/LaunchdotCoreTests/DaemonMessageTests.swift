import XCTest
@testable import LaunchdotCore

final class DaemonMessageTests: XCTestCase {
    private enum TestFailure: Error {
        case unexpectedMessage
    }

    private let androidEmulator = #"{"id":"emulator-5554","name":"sdk gphone64 arm64","platform":"android-arm64","emulator":true,"category":"mobile","platformType":"android","ephemeral":true,"emulatorId":"Pixel_8"}"#
    private let iosSimulator = #"{"id":"sim-1","name":"iPhone 17","platform":"ios","emulator":true,"category":"mobile","platformType":"ios","ephemeral":true,"emulatorId":"apple_ios_simulator"}"#
    private let iosPhysical = #"{"id":"00008110-001","name":"Samuel's iPhone","platform":"ios","emulator":false,"category":"mobile","platformType":"ios","ephemeral":true}"#
    private let chrome = #"{"id":"chrome","name":"Chrome","platform":"web-javascript","emulator":false,"category":"web","platformType":"web","ephemeral":false}"#
    private let webServer = #"{"id":"web-server","name":"Web Server","platform":"web-javascript","emulator":false,"category":"web","platformType":"web","ephemeral":false}"#
    private let macos = #"{"id":"macos","name":"macOS","platform":"darwin","emulator":false,"category":"desktop","platformType":"macos","ephemeral":false}"#

    private func added(_ payload: String) throws -> Device {
        let line = "[{\"event\":\"device.added\",\"params\":\(payload)}]"
        let message = try XCTUnwrap(DaemonParser.parse(line))
        guard case .deviceAdded(let device) = message else { throw TestFailure.unexpectedMessage }
        return device.device
    }

    func testPlainTextIsNotProtocol() {
        XCTAssertNil(DaemonParser.parse("Downloading Material fonts..."))
    }

    func testMalformedJsonIsNotProtocol() {
        XCTAssertNil(DaemonParser.parse("[{oops"))
    }

    func testConnected() {
        let line = #"[{"event":"daemon.connected","params":{"version":"0.6.1","pid":4242}}]"#
        XCTAssertEqual(DaemonParser.parse(line), .connected)
    }

    func testAndroidEmulatorMapsToEmulator() throws {
        XCTAssertEqual(
            try added(androidEmulator),
            Device(id: "emulator-5554", name: "sdk gphone64 arm64", platform: .android, kind: .emulator, state: .booted)
        )
    }

    func testIosSimulatorMapsToSimulator() throws {
        XCTAssertEqual(
            try added(iosSimulator),
            Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator, state: .booted)
        )
    }

    func testIosDeviceMapsToPhysical() throws {
        let device = try added(iosPhysical)
        XCTAssertEqual(device.platform, .ios)
        XCTAssertEqual(device.kind, .physical)
    }

    func testChromeMapsToBrowser() throws {
        let device = try added(chrome)
        XCTAssertEqual(device.platform, .web)
        XCTAssertEqual(device.kind, .browser)
    }

    func testWebServerMapsToBrowser() throws {
        XCTAssertEqual(try added(webServer).kind, .browser)
    }

    func testMacosDesktopMapsToPhysicalMacos() throws {
        let device = try added(macos)
        XCTAssertEqual(device.platform, .macos)
        XCTAssertEqual(device.kind, .physical)
    }

    func testUnknownPlatformTypeMapsToUnknown() throws {
        let payload = #"{"id":"w","name":"Wasm","emulator":false,"category":"mobile","platformType":"wasm"}"#
        XCTAssertEqual(try added(payload).platform, .unknown)
    }

    func testOnlyIdAndNameAreRequired() throws {
        let device = try added(#"{"id":"x","name":"X"}"#)
        XCTAssertEqual(device, Device(id: "x", name: "X", platform: .unknown, kind: .physical, state: .booted))
    }

    func testDeviceRemoved() {
        let line = "[{\"event\":\"device.removed\",\"params\":\(chrome)}]"
        XCTAssertEqual(DaemonParser.parse(line), .deviceRemoved(id: "chrome"))
    }

    func testLogMessage() {
        let line = #"[{"event":"daemon.logMessage","params":{"level":"warning","message":"adb not found"}}]"#
        XCTAssertEqual(DaemonParser.parse(line), .logMessage("adb not found"))
    }

    func testSuccessfulResponseWithoutResult() {
        XCTAssertEqual(DaemonParser.parse(#"[{"id":5}]"#), .response(id: 5, error: nil))
    }

    func testErrorResponse() {
        XCTAssertEqual(
            DaemonParser.parse(##"[{"id":6,"error":"Emulator not found","trace":"#0 main"}]"##),
            .response(id: 6, error: "Emulator not found")
        )
    }

    func testUnknownEventIsOther() {
        XCTAssertEqual(DaemonParser.parse(#"[{"event":"daemon.showMessage","params":{"level":"info"}}]"#), .other(event: "daemon.showMessage"))
    }

    func testDecodeDevicesResult() throws {
        let line = "[{\"id\":2,\"result\":[\(iosSimulator),\(chrome)]}]"
        let payloads = try DaemonParser.decodeResult([DaemonDevicePayload].self, from: line)
        XCTAssertEqual(payloads.map(\.id), ["sim-1", "chrome"])
    }

    func testDecodeEmulatorsResult() throws {
        let line = #"[{"id":3,"result":[{"id":"Pixel_8","name":"Pixel 8","category":"mobile","platformType":"android"},{"id":"apple_ios_simulator","name":"iOS Simulator","category":"mobile","platformType":"ios"}]}]"#
        let emulators = try DaemonParser.decodeResult([DaemonEmulatorPayload].self, from: line).map(\.emulator)
        XCTAssertEqual(emulators, [
            Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android),
            Emulator(id: "apple_ios_simulator", name: "iOS Simulator", platform: .ios)
        ])
    }

    func testMissingResultThrowsMalformedResponse() {
        XCTAssertThrowsError(try DaemonParser.decodeResult([DaemonEmulatorPayload].self, from: #"[{"id":3}]"#)) { error in
            XCTAssertEqual(error as? FlutterDaemonError, .malformedResponse)
        }
    }
}
