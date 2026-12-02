import XCTest
@testable import LaunchdotCore

@MainActor
final class ProcessMonitorTests: XCTestCase {
    private typealias Fake = FakeProcessTable

    private let dartPath = "/opt/flutter/bin/cache/dart-sdk/bin/dart"

    private func monitor(
        _ table: FakeProcessTable,
        signaler: any ProcessSignaler = SystemProcessSignaler(),
        interval: Duration = .milliseconds(20),
        killEscalation: Duration = .milliseconds(150)
    ) -> ProcessMonitor {
        ProcessMonitor(
            scanner: ProcessScanner(table: table, userID: Fake.currentUser),
            interval: interval,
            signaler: signaler,
            killEscalation: killEscalation,
            pollInterval: .milliseconds(5)
        )
    }

    private func emulatorTable() -> FakeProcessTable {
        Fake([Fake.entry(2_000, name: "qemu-system-aarch64", resident: 4_096, ports: [5554])])
    }

    func testNothingRunsUntilSomethingIsVisible() async throws {
        let table = emulatorTable()
        let monitor = monitor(table)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(table.listCalls.value, 0)
        XCTAssertFalse(monitor.isRefreshing)
        XCTAssertTrue(monitor.processes.isEmpty)
    }

    func testRefreshesWhileVisibleAndStopsWhenHidden() async throws {
        let table = emulatorTable()
        let monitor = monitor(table)
        monitor.setVisible(true)
        try await eventually { await MainActor.run { monitor.processes.count == 1 } }
        try await eventually { table.listCalls.value >= 3 }

        monitor.setVisible(false)
        XCTAssertFalse(monitor.isRefreshing)
        try await Task.sleep(for: .milliseconds(60))
        let callsAfterHide = table.listCalls.value
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(table.listCalls.value, callsAfterHide)
    }

    func testSetVisibleTwiceKeepsASingleLoop() async throws {
        let table = emulatorTable()
        let monitor = monitor(table, interval: .milliseconds(200))
        monitor.setVisible(true)
        monitor.setVisible(true)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(table.listCalls.value, 1)
        monitor.setVisible(false)
    }

    func testPortsAreScannedOnlyForTheProcessesSection() async throws {
        let table = emulatorTable()
        let monitor = monitor(table)
        monitor.memoryLabelDidAppear()
        try await eventually { await MainActor.run { monitor.processes.count == 1 } }
        XCTAssertTrue(table.portCalls.value.isEmpty)
        XCTAssertEqual(monitor.processes.first?.listeningPorts, [])

        monitor.setVisible(true)
        try await eventually { await MainActor.run { monitor.processes.first?.listeningPorts == [5554] } }
        monitor.setVisible(false)
        monitor.memoryLabelDidDisappear()
        XCTAssertFalse(monitor.isRefreshing)
    }

    func testMemoryLabelsKeepTheLoopAliveUntilTheLastOneDisappears() {
        let monitor = monitor(emulatorTable())
        monitor.memoryLabelDidAppear()
        monitor.memoryLabelDidAppear()
        monitor.memoryLabelDidDisappear()
        XCTAssertTrue(monitor.isRefreshing)
        monitor.memoryLabelDidDisappear()
        XCTAssertFalse(monitor.isRefreshing)
        monitor.memoryLabelDidDisappear()
        XCTAssertFalse(monitor.isRefreshing)
    }

    func testMemoryPerSessionUsesSessionRoots() async throws {
        let session = UUID()
        let table = Fake([
            Fake.entry(3_000, parent: 1, name: "bash", path: "/bin/bash", arguments: ["bash", "/f/bin/flutter", "run"], resident: 100),
            Fake.entry(3_001, parent: 3_000, name: "dart", path: dartPath, arguments: ["dart", "/f/cache/flutter_tools.snapshot", "run"], resident: 400)
        ])
        let monitor = monitor(table)
        monitor.sessionRoots = { [session: 3_000] }
        await monitor.refresh()
        XCTAssertEqual(monitor.memory(forSession: session), 500)
        XCTAssertEqual(monitor.memory(forSession: UUID()), 0)
        let summary = monitor.summary(physicalMemory: 1_000, warningFraction: 0.4)
        XCTAssertEqual(summary.flutterRelatedBytes, 500)
        XCTAssertNotNil(summary.warning)
    }

    func testMemoryPerEmulatorByAvdName() async {
        let megabyte: UInt64 = 1_048_576
        let table = Fake([
            Fake.entry(2_100, name: "qemu-system-aarch64", arguments: ["qemu-system-aarch64", "-avd", "Pixel_8"], resident: 3_000 * megabyte),
            Fake.entry(2_101, name: "qemu-system-aarch64", arguments: ["qemu-system-aarch64", "-avd", "Pixel_Tablet"], resident: 2_000 * megabyte)
        ])
        let monitor = monitor(table)
        await monitor.refresh()
        XCTAssertEqual(monitor.memory(forAvd: "Pixel_8"), 3_000 * megabyte)
        XCTAssertEqual(monitor.memory(forAvd: "Pixel_Tablet"), 2_000 * megabyte)
        XCTAssertNil(monitor.memory(forAvd: "Unknown"))
    }

    func testStopSendsTermAndDoesNotKillWhenProcessExits() async throws {
        let table = emulatorTable()
        let signaler = FakeSignaler(alive: [2_000])
        let monitor = monitor(table, signaler: signaler)
        await monitor.refresh()
        let target = try XCTUnwrap(monitor.processes.first)
        await monitor.stop(target)
        XCTAssertEqual(signaler.sent.value, ["terminate-2000"])
    }

    func testStopEscalatesToKillWhenTermIsIgnored() async throws {
        let table = emulatorTable()
        let signaler = FakeSignaler(alive: [2_000], ignoresTerminate: true)
        let monitor = monitor(table, signaler: signaler, killEscalation: .milliseconds(100))
        await monitor.refresh()
        let target = try XCTUnwrap(monitor.processes.first)
        let start = ContinuousClock.now
        await monitor.stop(target)
        XCTAssertEqual(signaler.sent.value, ["terminate-2000", "kill-2000"])
        XCTAssertGreaterThanOrEqual(start.duration(to: .now), .milliseconds(100))
        XCTAssertFalse(signaler.isAlive(2_000))
    }

    func testStopRefusesLaunchdotItselfAndPIDOne() async {
        let signaler = FakeSignaler(alive: [1, getpid()])
        let monitor = monitor(emulatorTable(), signaler: signaler)
        await monitor.stop(ManagedProcess(id: 1, command: "launchd", kind: .other))
        await monitor.stop(ManagedProcess(id: getpid(), command: "launchdot", kind: .other))
        XCTAssertTrue(signaler.sent.value.isEmpty)
    }

    func testFreePortStopsTheListeningProcess() async throws {
        let table = Fake([
            Fake.entry(4_000, name: "node", ports: [3000]),
            Fake.entry(4_001, name: "dart", ports: [8080])
        ])
        let signaler = FakeSignaler(alive: [4_000, 4_001])
        let monitor = monitor(table, signaler: signaler)
        try await monitor.freePort(8_080)
        XCTAssertEqual(signaler.sent.value, ["terminate-4001"])
    }

    func testFreePortThrowsWhenNothingListens() async {
        let signaler = FakeSignaler(alive: [])
        let monitor = monitor(Fake([Fake.entry(4_000, name: "node", ports: [3000])]), signaler: signaler)
        do {
            try await monitor.freePort(9_999)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? ProcessMonitorError, .noProcessListening(9_999))
        }
        XCTAssertTrue(signaler.sent.value.isEmpty)
    }

    func testFreePortRefusesToStopLaunchdot() async {
        let table = Fake([Fake.entry(getpid(), name: "launchdot", ports: [7777])])
        let signaler = FakeSignaler(alive: [getpid()])
        let monitor = monitor(table, signaler: signaler)
        do {
            try await monitor.freePort(7_777)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? ProcessMonitorError, .refusesToStopLaunchdot)
        }
        XCTAssertTrue(signaler.sent.value.isEmpty)
    }

    func testEmulatorLaunchConfirmationFollowsRunningEmulators() async {
        let withEmulator = monitor(emulatorTable())
        let running = await withEmulator.runningAndroidEmulators()
        XCTAssertEqual(running.map(\.id), [2_000])
        let needsConfirmation = await withEmulator.shouldConfirmEmulatorLaunch()
        XCTAssertTrue(needsConfirmation)

        let withoutEmulator = monitor(Fake([Fake.entry(1, name: "Simulator")]))
        let noConfirmation = await withoutEmulator.shouldConfirmEmulatorLaunch()
        XCTAssertFalse(noConfirmation)
    }

    func testStopsARealProcessThatHonoursTerm() async throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        addTeardownBlock { child.terminate() }
        let monitor = monitor(Fake(), killEscalation: .seconds(5))
        await monitor.stop(ManagedProcess(id: child.processIdentifier, command: "sleep 30", kind: .other))
        try await eventually { !child.isRunning }
        XCTAssertEqual(child.terminationReason, .uncaughtSignal)
        XCTAssertEqual(child.terminationStatus, SIGTERM)
    }

    func testKillsARealProcessThatIgnoresTerm() async throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        child.arguments = ["-c", "trap '' TERM; exec sleep 30"]
        try child.run()
        addTeardownBlock { child.terminate() }
        try await Task.sleep(for: .milliseconds(200))
        let monitor = monitor(Fake(), killEscalation: .milliseconds(300))
        await monitor.stop(ManagedProcess(id: child.processIdentifier, command: "sleep 30", kind: .other))
        try await eventually { !child.isRunning }
        XCTAssertEqual(child.terminationStatus, SIGKILL)
    }
}
