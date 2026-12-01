import XCTest
@testable import LaunchdotCore

final class ChildProcessTests: XCTestCase {
    private func shell(_ script: String) -> ChildProcess {
        ChildProcess(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", script],
            workingDirectory: FileManager.default.temporaryDirectory,
            environment: ProcessInfo.processInfo.environment
        )
    }

    func testCapturesStdoutAndStderrThenExitStatus() async throws {
        let output = LockedValue(Data())
        let exitStatus = LockedValue<Int32?>(nil)
        let child = shell("echo one; echo two 1>&2; exit 3")
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { status in exitStatus.mutate { $0 = status } }
        )
        try await eventually { exitStatus.value != nil }
        XCTAssertEqual(exitStatus.value, 3)
        let text = String(decoding: output.value, as: UTF8.self)
        XCTAssertTrue(text.contains("one\n"))
        XCTAssertTrue(text.contains("two\n"))
    }

    func testOutputArrivesBeforeExit() async throws {
        let events = LockedValue<[String]>([])
        let child = shell("printf 'last line'")
        try child.start(
            onOutput: { _ in events.mutate { $0.append("output") } },
            onExit: { _ in events.mutate { $0.append("exit") } }
        )
        try await eventually { events.value.contains("exit") }
        XCTAssertEqual(events.value.last, "exit")
        XCTAssertEqual(events.value.first, "output")
    }

    func testWritesToStdin() async throws {
        let output = LockedValue(Data())
        let exitStatus = LockedValue<Int32?>(nil)
        let child = shell("read line; echo \"got $line\"")
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { status in exitStatus.mutate { $0 = status } }
        )
        try child.write("hello\n")
        try await eventually { exitStatus.value != nil }
        XCTAssertEqual(String(decoding: output.value, as: UTF8.self), "got hello\n")
    }

    func testTerminateWaitsForVoluntaryExitWithinGrace() async throws {
        let exitStatus = LockedValue<Int32?>(nil)
        let child = shell("sleep 0.2; exit 0")
        try child.start(onOutput: { _ in }, onExit: { status in exitStatus.mutate { $0 = status } })
        await child.terminate(grace: .seconds(2))
        try await eventually { exitStatus.value != nil }
        XCTAssertEqual(exitStatus.value, 0)
    }

    func testTerminateEscalatesToKillWhenTermIsIgnored() async throws {
        let exited = LockedValue(false)
        let child = shell("trap '' TERM; sleep 30")
        try child.start(onOutput: { _ in }, onExit: { _ in exited.mutate { $0 = true } })
        try await Task.sleep(for: .milliseconds(200))
        let start = ContinuousClock.now
        await child.terminate(grace: .zero)
        try await eventually { exited.value }
        XCTAssertLessThan(start.duration(to: .now), .seconds(8))
        XCTAssertFalse(child.isRunning)
    }
}
