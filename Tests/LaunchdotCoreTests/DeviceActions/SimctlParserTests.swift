import XCTest
@testable import LaunchdotCore

final class SimctlParserTests: XCTestCase {
    func testSimulatorsKeepOnlyAvailableIOSSortedNewestRuntimeFirst() throws {
        let simulators = try SimctlParser.simulators(from: Fixture.data("simctl-devices.json"))
        XCTAssertEqual(simulators.map(\.name), ["iPhone 16", "iPhone 16 Pro Max", "iPad Pro 11-inch (M4)", "iPhone 15 Pro"])
    }

    func testSimulatorFields() throws {
        let simulators = try SimctlParser.simulators(from: Fixture.data("simctl-devices.json"))
        let first = try XCTUnwrap(simulators.first)
        XCTAssertEqual(first.udid, "A1B2C3D4-0000-4000-8000-000000000016")
        XCTAssertEqual(first.runtimeIdentifier, "com.apple.CoreSimulator.SimRuntime.iOS-18-2")
        XCTAssertEqual(first.runtimeName, "iOS 18.2")
        XCTAssertEqual(first.state, .booted)
    }

    func testStatesMapToDeviceStates() throws {
        let simulators = try SimctlParser.simulators(from: Fixture.data("simctl-devices.json"))
        XCTAssertEqual(simulators.map(\.state), [.booted, .shutdown, .shutdown, .shuttingDown])
        XCTAssertEqual(simulators.map(\.device.state), [.booted, .available, .available, .offline])
        XCTAssertEqual(simulators[0].device.platform, .ios)
        XCTAssertEqual(simulators[0].device.kind, .simulator)
        XCTAssertEqual(simulators[0].device.id, simulators[0].udid)
    }

    func testRuntimesKeepAvailableIOSNewestFirst() throws {
        let runtimes = try SimctlParser.runtimes(from: Fixture.data("simctl-runtimes.json"))
        XCTAssertEqual(runtimes.map(\.name), ["iOS 18.2", "iOS 17.5"])
        XCTAssertEqual(runtimes[0].identifier, "com.apple.CoreSimulator.SimRuntime.iOS-18-2")
    }

    func testRuntimeDeviceTypesFeedThePicker() throws {
        let runtimes = try SimctlParser.runtimes(from: Fixture.data("simctl-runtimes.json"))
        XCTAssertEqual(runtimes[0].supportedDeviceTypes.map(\.name), ["iPhone 16", "iPhone 16 Pro Max", "iPad Pro 11-inch (M4)"])
        XCTAssertEqual(runtimes[1].supportedDeviceTypes.map(\.identifier), [
            "com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro",
            "com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation"
        ])
    }

    func testRuntimeDisplayNameFromIdentifier() {
        XCTAssertEqual(SimulatorRuntime.displayName(forIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-17-5"), "iOS 17.5")
        XCTAssertEqual(SimulatorRuntime.displayName(forIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-26-0"), "iOS 26.0")
    }

    func testMalformedJsonThrows() {
        XCTAssertThrowsError(try SimctlParser.simulators(from: Data("not json".utf8))) { error in
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("simctl list devices"))
        }
        XCTAssertThrowsError(try SimctlParser.runtimes(from: Data("{}".utf8))) { error in
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("simctl list runtimes"))
        }
    }
}
