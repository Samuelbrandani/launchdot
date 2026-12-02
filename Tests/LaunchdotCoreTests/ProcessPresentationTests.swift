import XCTest
@testable import LaunchdotCore

final class ProcessPresentationTests: XCTestCase {
    func testMemoryFormat() {
        XCTAssertEqual(MemoryFormat.string(0), "0 MB")
        XCTAssertEqual(MemoryFormat.string(512 * 1_048_576), "512 MB")
        XCTAssertEqual(MemoryFormat.string(1_023 * 1_048_576), "1023 MB")
        XCTAssertEqual(MemoryFormat.string(1_024 * 1_048_576), "1.0 GB")
        XCTAssertEqual(MemoryFormat.string(UInt64(2.5 * 1_073_741_824)), "2.5 GB")
    }

    func testUptimeFormat() {
        let start = Date(timeIntervalSince1970: 0)
        func text(_ seconds: TimeInterval) -> String {
            UptimeFormat.string(since: start, now: Date(timeIntervalSince1970: seconds))
        }
        XCTAssertEqual(text(-5), "0s")
        XCTAssertEqual(text(42), "42s")
        XCTAssertEqual(text(60), "1m")
        XCTAssertEqual(text(3_599), "59m")
        XCTAssertEqual(text(3_600 + 5 * 60), "1h 5m")
        XCTAssertEqual(text(86_400 + 3 * 3_600), "1d 3h")
    }

    func testGroupsFollowSessionOrderThenStray() {
        let first = UUID()
        let second = UUID()
        let processes = [
            ManagedProcess(id: 1, command: "a", kind: .dart, ownerSessionID: nil, residentBytes: 9),
            ManagedProcess(id: 2, command: "b", kind: .flutterTools, ownerSessionID: second, residentBytes: 5),
            ManagedProcess(id: 3, command: "c", kind: .flutterRun, ownerSessionID: second, residentBytes: 7),
            ManagedProcess(id: 4, command: "d", kind: .flutterTools, ownerSessionID: first, residentBytes: 1)
        ]
        let groups = ProcessGrouping.groups(from: processes, sessionOrder: [first, second, UUID()])
        XCTAssertEqual(groups.map(\.ownerSessionID), [first, second, nil])
        XCTAssertEqual(groups[1].processes.map(\.id), [3, 2])
        XCTAssertEqual(groups[1].residentBytes, 12)
        XCTAssertEqual(groups[2].id, "stray")
    }

    func testGroupsOmitEmptyOnes() {
        XCTAssertTrue(ProcessGrouping.groups(from: [], sessionOrder: [UUID()]).isEmpty)
    }

    func testEmulatorPolicy() {
        let emulator = ManagedProcess(id: 1, command: "qemu", kind: .androidEmulator)
        let simulator = ManagedProcess(id: 2, command: "sim", kind: .iosSimulator)
        XCTAssertFalse(EmulatorLaunchPolicy.requiresConfirmation(running: []))
        XCTAssertFalse(EmulatorLaunchPolicy.requiresConfirmation(running: [simulator]))
        XCTAssertTrue(EmulatorLaunchPolicy.requiresConfirmation(running: [simulator, emulator]))
        XCTAssertEqual(EmulatorLaunchPolicy.runningEmulators(in: [simulator, emulator]), [emulator])
    }

    func testAvdNameFromEmulatorCommandLine() {
        XCTAssertEqual(EmulatorIdentity.avdName(fromCommand: "qemu-system-aarch64 -netdelay none -avd Pixel_8 -port 5554"), "Pixel_8")
        XCTAssertEqual(EmulatorIdentity.avdName(fromCommand: "qemu-system-aarch64 @Pixel_Tablet -no-snapshot"), "Pixel_Tablet")
        XCTAssertNil(EmulatorIdentity.avdName(fromCommand: "qemu-system-aarch64 -avd"))
        XCTAssertNil(EmulatorIdentity.avdName(fromCommand: "qemu-system-aarch64 -port 5554"))
    }
}
