import XCTest
@testable import LaunchdotCore

final class ChildProcessPseudoTerminalTests: XCTestCase {
    private func terminalShell(_ script: String) -> ChildProcess {
        ChildProcess(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", script],
            workingDirectory: FileManager.default.temporaryDirectory,
            environment: ProcessInfo.processInfo.environment,
            usePseudoTerminal: true
        )
    }

    private func text(_ output: LockedValue<Data>) -> String {
        String(decoding: output.value, as: UTF8.self)
    }

    func testChildSeesATerminalWithTheConfiguredSize() async throws {
        let output = LockedValue(Data())
        let exitStatus = LockedValue<Int32?>(nil)
        let child = terminalShell("test -t 0 && test -t 1 && echo tty-yes; stty size")
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { status in exitStatus.mutate { $0 = status } }
        )
        try await eventually { exitStatus.value != nil }
        XCTAssertTrue(text(output).contains("tty-yes"))
        XCTAssertTrue(text(output).contains("50 200"))
    }

    func testWritesReachTheChildWithoutEcho() async throws {
        let output = LockedValue(Data())
        let exitStatus = LockedValue<Int32?>(nil)
        let child = terminalShell("read line; echo \"got $line\"")
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { status in exitStatus.mutate { $0 = status } }
        )
        try child.write("hello\n")
        try await eventually { exitStatus.value != nil }
        XCTAssertEqual(text(output), "got hello\r\n")
    }

    func testWriteBeforeStartThrows() {
        let child = terminalShell("true")
        XCTAssertThrowsError(try child.write("x")) { error in
            XCTAssertEqual(error as? ChildProcessError, .notStarted)
        }
    }

    func testTerminateEscalatesWhenTermIsIgnored() async throws {
        let exited = LockedValue(false)
        let child = terminalShell("trap '' TERM; sleep 30")
        try child.start(onOutput: { _ in }, onExit: { _ in exited.mutate { $0 = true } })
        try await Task.sleep(for: .milliseconds(200))
        await child.terminate(grace: .zero)
        try await eventually { exited.value }
        XCTAssertFalse(child.isRunning)
    }

    func testTerminateAlsoStopsBackgroundGrandchildren() async throws {
        let output = LockedValue(Data())
        let child = terminalShell("sleep 60 & echo grandchild=$!; wait")
        try child.start(onOutput: { data in output.mutate { $0.append(data) } }, onExit: { _ in })
        let grandchild = try await grandchildIdentifier(in: output)
        await child.terminate(grace: .zero)
        try await eventually { kill(grandchild, 0) == -1 }
    }

    private func grandchildIdentifier(in output: LockedValue<Data>) async throws -> Int32 {
        try await eventually { text(output).contains("grandchild=") && output.value.last == 0x0A }
        let digits = text(output).drop { !$0.isNumber }.prefix { $0.isNumber }
        return try XCTUnwrap(Int32(digits))
    }

    private func isOpen(_ descriptor: Int32) -> Bool {
        fcntl(descriptor, F_GETFD) != -1
    }

    func testTerminateStopsBackgroundChildrenAfterTheLeaderExited() async throws {
        let output = LockedValue(Data())
        let exited = LockedValue(false)
        let child = terminalShell("sleep 60 & echo grandchild=$!")
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { _ in exited.mutate { $0 = true } }
        )
        let grandchild = try await grandchildIdentifier(in: output)
        try await eventually { exited.value }
        XCTAssertEqual(kill(grandchild, 0), 0)
        await child.terminate(grace: .zero)
        try await eventually { kill(grandchild, 0) == -1 }
    }

    func testTerminateKillsBackgroundChildrenThatIgnoreTerm() async throws {
        let output = LockedValue(Data())
        let exited = LockedValue(false)
        let child = terminalShell("(trap '' TERM; while :; do sleep 1; done) & echo grandchild=$!")
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { _ in exited.mutate { $0 = true } }
        )
        let grandchild = try await grandchildIdentifier(in: output)
        try await eventually { exited.value }
        await child.terminate(grace: .zero)
        try await eventually { kill(grandchild, 0) == -1 }
    }

    func testMasterIsClosedWhenOutputEndsAfterTheTerminalWasReleased() async throws {
        let ended = LockedValue(false)
        var terminal: PseudoTerminal? = try PseudoTerminal()
        let master = try XCTUnwrap(terminal?.masterDescriptor)
        terminal?.beginReading(onOutput: { _ in }, onEnd: { ended.mutate { $0 = true } })
        weak let released = terminal
        let slave = try XCTUnwrap(terminal?.slaveDescriptor)
        let holder = dup(slave)
        terminal?.closeSlave()
        terminal = nil
        XCTAssertNotNil(released)
        close(holder)
        try await eventually { ended.value }
        XCTAssertFalse(isOpen(master))
        try await eventually { released == nil }
    }

    func testReleasingAnUnusedTerminalClosesBothDescriptors() throws {
        var terminal: PseudoTerminal? = try PseudoTerminal()
        let master = try XCTUnwrap(terminal?.masterDescriptor)
        let slave = try XCTUnwrap(terminal?.slaveDescriptor)
        XCTAssertTrue(isOpen(master))
        XCTAssertTrue(isOpen(slave))
        terminal = nil
        XCTAssertFalse(isOpen(master))
        XCTAssertFalse(isOpen(slave))
    }

    func testTerminateIsNotBlockedByAStalledWrite() async throws {
        let exited = LockedValue(false)
        let writeFinished = LockedValue(false)
        let child = terminalShell("sleep 30")
        try child.start(onOutput: { _ in }, onExit: { _ in exited.mutate { $0 = true } })
        let payload = String(repeating: "x\n", count: 524_288)
        Thread.detachNewThread {
            _ = try? child.write(payload)
            writeFinished.mutate { $0 = true }
        }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(writeFinished.value)
        await child.terminate(grace: .zero)
        try await eventually { exited.value }
        try await eventually { writeFinished.value }
        XCTAssertThrowsError(try child.write("x"))
    }

    func testPipeModeTerminateIsNotBlockedByAStalledWrite() async throws {
        let exited = LockedValue(false)
        let child = ChildProcess(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "sleep 30"],
            workingDirectory: FileManager.default.temporaryDirectory,
            environment: ProcessInfo.processInfo.environment
        )
        try child.start(onOutput: { _ in }, onExit: { _ in exited.mutate { $0 = true } })
        let payload = String(repeating: "x", count: 1_048_576)
        Thread.detachNewThread {
            _ = try? child.write(payload)
        }
        try await Task.sleep(for: .milliseconds(200))
        await child.terminate(grace: .zero)
        try await eventually { exited.value }
        XCTAssertFalse(child.isRunning)
    }

    func testPipeModeIsUnchangedByDefault() async throws {
        let output = LockedValue(Data())
        let exitStatus = LockedValue<Int32?>(nil)
        let child = ChildProcess(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "test -t 0 && echo tty || echo pipe"],
            workingDirectory: FileManager.default.temporaryDirectory,
            environment: ProcessInfo.processInfo.environment
        )
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { status in exitStatus.mutate { $0 = status } }
        )
        try await eventually { exitStatus.value != nil }
        XCTAssertEqual(text(output), "pipe\n")
    }
}
