import XCTest
@testable import LaunchdotCore

final class DeviceInventoryTests: XCTestCase {
    private let runtimeIdentifier = "com.apple.CoreSimulator.SimRuntime.iOS-18-2"

    private func simulator(_ suffix: String, _ name: String, _ state: SimulatorState) -> Simulator {
        Simulator(udid: "A1B2C3D4-0000-4000-8000-0000000000\(suffix)", name: name, runtimeIdentifier: runtimeIdentifier, runtimeName: "iOS 18.2", state: state)
    }

    func testMergeCombinesSourcesAndOrdersByStateThenPlatform() {
        let flutter = [
            Device(id: "A1B2C3D4-0000-4000-8000-000000000016", name: "iPhone 16", platform: .ios, kind: .simulator, state: .booted),
            TestDevices.chrome,
            Device(id: "macos", name: "macOS", platform: .macos, kind: .physical, state: .booted),
            Device(id: "emulator-5554", name: "Pixel 8", platform: .android, kind: .emulator, state: .booted)
        ]
        let snapshot = DeviceSnapshot(
            simulators: [simulator("16", "iPhone 16", .booted), simulator("17", "iPhone 16 Pro Max", .shutdown)],
            adbDevices: [
                AdbDevice(serial: "emulator-5554", state: .device, model: "sdk_gphone64_arm64"),
                AdbDevice(serial: "R5CT20ABCDE", state: .device, model: "SM_A546E"),
                AdbDevice(serial: "ZY22XXXXXXX", state: .unauthorized)
            ],
            avds: [AvdInfo(name: "Pixel_8_API_34"), AvdInfo(name: "Pixel_Tablet_API_35")],
            runningAvdNames: ["emulator-5554": "Pixel_8_API_34"]
        )
        let merged = DeviceInventory.merge(flutterDevices: flutter, snapshot: snapshot)
        XCTAssertEqual(merged.map(\.id), [
            "A1B2C3D4-0000-4000-8000-000000000016",
            "emulator-5554",
            "R5CT20ABCDE",
            "ZY22XXXXXXX",
            "A1B2C3D4-0000-4000-8000-000000000017",
            "Pixel_Tablet_API_35"
        ])
        XCTAssertEqual(merged.map(\.state), [.booted, .booted, .booted, .offline, .available, .available])
        XCTAssertEqual(merged[1].name, "Pixel 8")
        XCTAssertEqual(merged[2].name, "SM A546E")
    }

    func testAdbStateOverridesTheDaemonState() {
        let flutter = [Device(id: "R5CT20ABCDE", name: "Galaxy A54", platform: .android, kind: .physical, state: .booted)]
        let snapshot = DeviceSnapshot(
            simulators: [],
            adbDevices: [AdbDevice(serial: "R5CT20ABCDE", state: .offline, model: "SM_A546E")],
            avds: [],
            runningAvdNames: [:]
        )
        let merged = DeviceInventory.merge(flutterDevices: flutter, snapshot: snapshot)
        XCTAssertEqual(merged, [Device(id: "R5CT20ABCDE", name: "Galaxy A54", platform: .android, kind: .physical, state: .offline)])
    }

    func testSimctlWinsForSimulators() {
        let flutter = [Device(id: "A1B2C3D4-0000-4000-8000-000000000016", name: "iPhone 16 (stale)", platform: .ios, kind: .simulator, state: .booted)]
        let snapshot = DeviceSnapshot(simulators: [simulator("16", "iPhone 16", .shutdown)], adbDevices: [], avds: [], runningAvdNames: [:])
        let merged = DeviceInventory.merge(flutterDevices: flutter, snapshot: snapshot)
        XCTAssertEqual(merged.map(\.name), ["iPhone 16"])
        XCTAssertEqual(merged.map(\.state), [.available])
    }

    func testPhysicalIPhoneFromTheDaemonIsKept() {
        let merged = DeviceInventory.merge(flutterDevices: [TestDevices.iPhone], snapshot: .empty)
        XCTAssertEqual(merged, [TestDevices.iPhone])
    }

    func testSnapshotLoadReadsEverySourceAndMapsRunningEmulators() async throws {
        let devices = try Fixture.text("simctl-devices.json")
        let adbList = try Fixture.text("adb-devices-l.txt")
        let avdList = try Fixture.text("avdmanager-list-avd.txt")
        let avdName = try Fixture.text("adb-emu-avd-name.txt")
        let runner = ScriptedCommandRunner { invocation in
            switch invocation.commandLine {
            case "xcrun simctl list -j devices available": return .success(devices)
            case "adb devices -l": return .success(adbList)
            case "emulator -list-avds": return .success("Pixel_8_API_34\nPixel_Tablet_API_35\n")
            case "avdmanager list avd": return .success(avdList)
            case "adb -s emulator-5554 emu avd name": return .success(avdName)
            default: return .failure(1, "unexpected \(invocation.commandLine)")
            }
        }
        let toolbox = DeviceToolbox(environment: [:], runner: runner, locator: .fake)
        let snapshot = await DeviceSnapshot.load(from: toolbox)
        XCTAssertEqual(snapshot.simulators.count, 4)
        XCTAssertEqual(snapshot.adbDevices.count, 4)
        XCTAssertEqual(snapshot.avds.count, 2)
        XCTAssertEqual(snapshot.runningAvdNames, ["emulator-5554": "Pixel_8_API_34"])
        XCTAssertEqual(Set(runner.commandLines), [
            "xcrun simctl list -j devices available",
            "adb devices -l",
            "emulator -list-avds",
            "avdmanager list avd",
            "adb -s emulator-5554 emu avd name"
        ])
    }

    func testBootingEmulatorIsNotListedAgainAsAStoppedAvd() async {
        let runner = ScriptedCommandRunner { invocation in
            switch invocation.commandLine {
            case "xcrun simctl list -j devices available": return .success(#"{"devices":{}}"#)
            case "adb devices -l": return .success("List of devices attached\nemulator-5554          offline transport_id:1\n\n")
            case "avdmanager list avd": return .success("Available Android Virtual Devices:\n    Name: Pixel_8_API_34\n  Device: pixel_8 (Google)\n---------\n")
            case "adb -s emulator-5554 emu avd name": return .success("Pixel_8_API_34\r\nOK\r\n")
            default: return .failure(1, "unexpected \(invocation.commandLine)")
            }
        }
        let toolbox = DeviceToolbox(environment: [:], runner: runner, locator: .fake)
        let snapshot = await DeviceSnapshot.load(from: toolbox)
        XCTAssertEqual(snapshot.runningAvdNames, ["emulator-5554": "Pixel_8_API_34"])
        let merged = DeviceInventory.merge(flutterDevices: [], snapshot: snapshot)
        XCTAssertEqual(merged.map(\.id), ["emulator-5554"])
        XCTAssertEqual(merged.map(\.state), [.offline])
    }

    func testSnapshotLoadToleratesMissingTools() async {
        let locator = ToolLocator(environment: [:], isExecutable: { _ in false }, listDirectory: { _ in [] })
        let toolbox = DeviceToolbox(environment: [:], runner: ScriptedCommandRunner(), locator: locator)
        let snapshot = await DeviceSnapshot.load(from: toolbox)
        XCTAssertEqual(snapshot, .empty)
    }

    func testSnapshotLoadSurvivesAFailingTool() async throws {
        let devices = try Fixture.text("simctl-devices.json")
        let runner = ScriptedCommandRunner { invocation in
            invocation.executable.lastPathComponent == "xcrun" ? .success(devices) : .failure(1, "boom")
        }
        let toolbox = DeviceToolbox(environment: [:], runner: runner, locator: .fake)
        let snapshot = await DeviceSnapshot.load(from: toolbox)
        XCTAssertEqual(snapshot.simulators.count, 4)
        XCTAssertTrue(snapshot.adbDevices.isEmpty)
        XCTAssertTrue(snapshot.avds.isEmpty)
    }
}
