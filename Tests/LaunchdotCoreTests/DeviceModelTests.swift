import XCTest
@testable import LaunchdotCore

final class DeviceModelTests: XCTestCase {
    func testStateDefaultsToBooted() {
        let device = Device(id: "a", name: "A", platform: .ios, kind: .simulator)
        XCTAssertEqual(device.state, .booted)
    }

    func testDecodingWithoutStateDefaultsToBooted() throws {
        let json = #"{"id":"a","name":"A","platform":"ios","kind":"simulator"}"#
        let device = try JSONDecoder().decode(Device.self, from: Data(json.utf8))
        XCTAssertEqual(device.state, .booted)
    }

    func testRoundTripKeepsState() throws {
        let original = Device(id: "a", name: "A", platform: .android, kind: .emulator, state: .offline)
        let decoded = try JSONDecoder().decode(Device.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.state, .offline)
    }

    func testSettingStateKeepsOtherFields() {
        let device = Device(id: "a", name: "A", platform: .web, kind: .browser)
        let offline = device.settingState(.offline)
        XCTAssertEqual(offline, Device(id: "a", name: "A", platform: .web, kind: .browser, state: .offline))
    }

    func testSortingIsByNameThenId() {
        let devices = [
            Device(id: "z", name: "Pixel", platform: .android, kind: .emulator),
            Device(id: "b", name: "chrome", platform: .web, kind: .browser),
            Device(id: "a", name: "Pixel", platform: .android, kind: .emulator)
        ]
        XCTAssertEqual(DeviceSorting.sorted(devices).map(\.id), ["b", "a", "z"])
    }

    func testMergeDropsDuplicateIds() {
        let first = [Device(id: "x", name: "X", platform: .ios, kind: .simulator)]
        let second = [
            Device(id: "x", name: "X", platform: .ios, kind: .simulator),
            Device(id: "y", name: "Y", platform: .ios, kind: .simulator)
        ]
        XCTAssertEqual(DeviceSorting.merged([first, second]).map(\.id), ["x", "y"])
    }

    func testEmulatorRoundTrip() throws {
        let emulator = Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android)
        let decoded = try JSONDecoder().decode(Emulator.self, from: JSONEncoder().encode(emulator))
        XCTAssertEqual(decoded, emulator)
        XCTAssertEqual(emulator.id, "Pixel_8")
    }
}
