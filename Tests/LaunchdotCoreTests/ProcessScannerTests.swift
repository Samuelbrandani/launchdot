import XCTest
@testable import LaunchdotCore

final class ProcessScannerTests: XCTestCase {
    private typealias Fake = FakeProcessTable

    private let snapshotPath = "/opt/flutter/bin/cache/flutter_tools.snapshot"
    private let dartPath = "/opt/flutter/bin/cache/dart-sdk/bin/dart"

    private func scanner(_ table: FakeProcessTable) -> ProcessScanner {
        ProcessScanner(table: table, userID: Fake.currentUser)
    }

    func testClassifiesStrayProcessesOfEveryKind() {
        let table = Fake([
            Fake.entry(100, name: "bash", path: "/bin/bash", arguments: ["bash", "/opt/flutter/bin/flutter", "run"]),
            Fake.entry(101, name: "dart", path: dartPath, arguments: ["dart", snapshotPath, "daemon"]),
            Fake.entry(102, name: "dart", path: dartPath, arguments: ["dart", "run", "build_runner"]),
            Fake.entry(103, name: "qemu-system-aarch64", arguments: ["qemu-system-aarch64", "-avd", "Pixel_8"]),
            Fake.entry(104, name: "Simulator", arguments: ["Simulator"]),
            Fake.entry(105, name: "launchd_sim", arguments: ["launchd_sim"]),
            Fake.entry(106, name: "dart", path: dartPath, arguments: ["dart", snapshotPath, "run", "--machine"])
        ])
        let kinds = Dictionary(uniqueKeysWithValues: scanner(table).scan(includePorts: false).map { ($0.id, $0.kind) })
        XCTAssertEqual(kinds, [
            100: .flutterRun, 101: .flutterTools, 102: .dart,
            103: .androidEmulator, 104: .iosSimulator, 105: .iosSimulator, 106: .flutterRun
        ])
    }

    func testExcludesAnalysisServerDevToolsAndUnrelatedProcesses() {
        let table = Fake([
            Fake.entry(200, name: "dart", path: dartPath, arguments: ["dart", "language-server"]),
            Fake.entry(201, name: "dart", path: dartPath, arguments: ["dart", "devtools"]),
            Fake.entry(202, name: "bash", path: "/bin/bash", arguments: ["-bash"]),
            Fake.entry(203, name: "Safari"),
            Fake.entry(204, name: "node")
        ])
        XCTAssertTrue(scanner(table).scan(includePorts: false).isEmpty)
    }

    func testReadsCommandLineOnlyForCandidates() {
        let table = Fake([
            Fake.entry(300, name: "Safari"),
            Fake.entry(301, name: "node"),
            Fake.entry(302, name: "dart", path: dartPath, arguments: ["dart", "run"])
        ])
        _ = scanner(table).scan(includePorts: false)
        XCTAssertEqual(table.commandLineCalls.value, [302])
    }

    func testIgnoresProcessesOfOtherUsers() {
        let table = Fake([
            Fake.entry(400, name: "qemu-system-aarch64", user: Fake.otherUser),
            Fake.entry(401, name: "qemu-system-aarch64")
        ])
        XCTAssertEqual(scanner(table).scan(includePorts: false).map(\.id), [401])
    }

    func testOwnershipFollowsSessionRootAndItsDescendants() {
        let session = UUID()
        let table = Fake([
            Fake.entry(500, parent: 90, name: "dart", path: dartPath, arguments: ["dart", snapshotPath, "run", "--machine"]),
            Fake.entry(501, parent: 500, name: "dart", path: dartPath, arguments: ["dart", "run", "build_runner"]),
            Fake.entry(502, parent: 501, name: "dart", path: dartPath, arguments: ["dart", "pub", "get"]),
            Fake.entry(510, parent: 1, name: "dart", path: dartPath, arguments: ["dart", snapshotPath, "run"]),
            Fake.entry(90, parent: 1, name: "launchdot")
        ])
        let found = scanner(table).scan(includePorts: false, sessionRoots: [session: 500])
        let owners = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0.ownerSessionID) })
        XCTAssertEqual(owners[500], session)
        XCTAssertEqual(owners[501], session)
        XCTAssertEqual(owners[502], session)
        XCTAssertEqual(owners[510] ?? nil, nil)
        XCTAssertNil(found.first { $0.id == 90 })
    }

    func testProcessesSpawnedByLaunchdotOutsideASessionAreNotStray() {
        let session = UUID()
        let table = Fake([
            Fake.entry(90, parent: 1, name: "launchdot"),
            Fake.entry(520, parent: 90, name: "dart", path: dartPath, arguments: ["dart", snapshotPath, "daemon"]),
            Fake.entry(521, parent: 90, name: "dart", path: dartPath, arguments: ["dart", snapshotPath, "run"]),
            Fake.entry(522, parent: 520, name: "qemu-system-aarch64"),
            Fake.entry(523, parent: 1, name: "dart", path: dartPath, arguments: ["dart", snapshotPath, "daemon"])
        ])
        let found = ProcessScanner(table: table, userID: Fake.currentUser, launchdotPID: 90)
            .scan(includePorts: false, sessionRoots: [session: 521])
        XCTAssertEqual(Set(found.map(\.id)), [521, 523])
    }

    func testSessionRootIsListedEvenWhenItIsNotRecognisedAsFlutter() {
        let session = UUID()
        let table = Fake([Fake.entry(600, name: "wrapper", arguments: ["wrapper", "--serve"])])
        let found = scanner(table).scan(includePorts: false, sessionRoots: [session: 600])
        XCTAssertEqual(found.map(\.id), [600])
        XCTAssertEqual(found.first?.kind, .other)
        XCTAssertEqual(found.first?.ownerSessionID, session)
        XCTAssertEqual(found.first?.command, "wrapper --serve")
    }

    func testPortsAreResolvedOnlyWhenAskedAndOnlyForListedProcesses() {
        let table = Fake([
            Fake.entry(700, name: "dart", path: dartPath, arguments: ["dart", "run"], ports: [8080, 5037, 8080]),
            Fake.entry(701, name: "Safari", ports: [443])
        ])
        let without = scanner(table).scan(includePorts: false)
        XCTAssertEqual(without.first?.listeningPorts, [])
        XCTAssertTrue(table.portCalls.value.isEmpty)

        let with = scanner(table).scan(includePorts: true)
        XCTAssertEqual(with.first?.listeningPorts, [5037, 8080])
        XCTAssertEqual(table.portCalls.value, [700])
    }

    func testSimulatorRuntimeAggregatesItsDescendantsMemory() {
        let megabyte: UInt64 = 1_048_576
        let table = Fake([
            Fake.entry(800, parent: 1, name: "launchd_sim", resident: 10 * megabyte),
            Fake.entry(801, parent: 800, name: "SpringBoard", resident: 200 * megabyte),
            Fake.entry(802, parent: 801, name: "Runner", resident: 300 * megabyte),
            Fake.entry(803, parent: 1, name: "Simulator", resident: 150 * megabyte)
        ])
        let byID = Dictionary(uniqueKeysWithValues: scanner(table).scan(includePorts: false).map { ($0.id, $0.residentBytes) })
        XCTAssertEqual(byID[800], 510 * megabyte)
        XCTAssertEqual(byID[803], 150 * megabyte)
        XCTAssertNil(byID[801])
    }

    func testResultsAreSortedByMemoryDescending() {
        let megabyte: UInt64 = 1_048_576
        let table = Fake([
            Fake.entry(900, name: "qemu-system-aarch64", resident: 2_000 * megabyte),
            Fake.entry(901, name: "dart", path: dartPath, arguments: ["dart", "run"], resident: 100 * megabyte),
            Fake.entry(902, name: "Simulator", resident: 1_000 * megabyte)
        ])
        XCTAssertEqual(scanner(table).scan(includePorts: false).map(\.id), [900, 902, 901])
    }

    func testMissingCommandLineFallsBackToProcessName() {
        let entry = FakeProcessTable.Entry(
            record: ProcessRecord(pid: 950, parentPID: 1, userID: Fake.currentUser, name: "qemu-system-aarch64", startedAt: Fake.epoch, residentBytes: 5),
            commandLine: nil,
            ports: []
        )
        let found = scanner(Fake([entry])).scan(includePorts: false)
        XCTAssertEqual(found.first?.kind, .androidEmulator)
        XCTAssertEqual(found.first?.command, "qemu-system-aarch64")
        XCTAssertEqual(found.first?.startedAt, Fake.epoch)
    }

    func testProcessListeningOnPort() {
        let table = Fake([
            Fake.entry(1_000, name: "node", ports: [3000]),
            Fake.entry(1_001, name: "dart", ports: [8080]),
            Fake.entry(1_002, name: "node", user: Fake.otherUser, ports: [9090])
        ])
        XCTAssertEqual(scanner(table).processListening(on: 8080), 1_001)
        XCTAssertNil(scanner(table).processListening(on: 9090))
        XCTAssertNil(scanner(table).processListening(on: 1))
    }

    func testAncestorWalkTerminatesOnCycles() {
        let session = UUID()
        let table = Fake([
            Fake.entry(1_100, parent: 1_101, name: "dart", path: dartPath, arguments: ["dart", "run"]),
            Fake.entry(1_101, parent: 1_100, name: "dart", path: dartPath, arguments: ["dart", "run"])
        ])
        let found = scanner(table).scan(includePorts: false, sessionRoots: [session: 9_999])
        XCTAssertEqual(found.count, 2)
        XCTAssertTrue(found.allSatisfy { $0.ownerSessionID == nil })
    }
}
