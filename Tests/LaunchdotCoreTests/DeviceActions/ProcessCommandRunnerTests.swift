import XCTest
@testable import LaunchdotCore

final class ProcessCommandRunnerTests: XCTestCase {
    private let runner = ProcessCommandRunner(environment: ProcessInfo.processInfo.environment)
    private let shell = URL(fileURLWithPath: "/bin/sh")

    func testCapturesStdoutStderrAndExitCode() async throws {
        let output = try await runner.run(CommandInvocation(executable: shell, arguments: ["-c", "echo out; echo err 1>&2; exit 3"]))
        XCTAssertEqual(output.exitCode, 3)
        XCTAssertEqual(output.text, "out\n")
        XCTAssertEqual(output.errorText, "err\n")
        XCTAssertFalse(output.isSuccess)
    }

    func testDeliversStandardInput() async throws {
        let output = try await runner.run(CommandInvocation(executable: URL(fileURLWithPath: "/bin/cat"), arguments: [], standardInput: "no\n"))
        XCTAssertEqual(output.text, "no\n")
    }

    func testStreamsStandardOutputToFile() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: file) }
        let output = try await runner.run(CommandInvocation(executable: shell, arguments: ["-c", "printf abc"], standardOutputFile: file))
        XCTAssertEqual(output.standardOutput, Data())
        XCTAssertEqual(try Data(contentsOf: file), Data("abc".utf8))
    }

    func testLargeOutputDoesNotDeadlock() async throws {
        let output = try await runner.run(CommandInvocation(executable: shell, arguments: ["-c", "head -c 2000000 /dev/zero"]))
        XCTAssertEqual(output.standardOutput.count, 2_000_000)
    }

    func testMissingExecutableThrowsLaunchFailed() async {
        do {
            _ = try await runner.run(CommandInvocation(executable: URL(fileURLWithPath: "/nonexistent/tool"), arguments: []))
            XCTFail("Expected launchFailed")
        } catch let error as CommandError {
            guard case .launchFailed(let executable, _) = error else { return XCTFail("Wrong error \(error)") }
            XCTAssertEqual(executable, "/nonexistent/tool")
        } catch {
            XCTFail("Wrong error \(error)")
        }
    }

    func testReturnsWhenBackgroundChildKeepsPipesOpen() async throws {
        let started = ContinuousClock.now
        let output = try await runner.run(CommandInvocation(executable: shell, arguments: ["-c", "echo out; echo err 1>&2; sleep 5 &"]))
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(4))
        XCTAssertEqual(output.exitCode, 0)
        XCTAssertEqual(output.text, "out\n")
        XCTAssertEqual(output.errorText, "err\n")
    }

    func testUnwritableOutputFileThrowsAndRunnerStaysUsable() async throws {
        let file = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/out.bin")
        do {
            _ = try await runner.run(CommandInvocation(executable: shell, arguments: ["-c", "printf abc"], standardOutputFile: file))
            XCTFail("Expected an error")
        } catch {}
        let output = try await runner.run(CommandInvocation(executable: shell, arguments: ["-c", "echo ok"]))
        XCTAssertEqual(output.text, "ok\n")
    }

    func testStartedCommandStopsOnInterrupt() async throws {
        let running = try runner.start(CommandInvocation(executable: shell, arguments: ["-c", "sleep 30"]))
        let stillRunning = await running.exitCode(within: .milliseconds(100))
        XCTAssertNil(stillRunning)
        running.interrupt()
        let exit = await running.exitCode(within: .seconds(3))
        XCTAssertNotNil(exit)
    }

    func testStartedCommandReportsEarlyExit() async throws {
        let running = try runner.start(CommandInvocation(executable: shell, arguments: ["-c", "exit 4"]))
        let exit = await running.exitCode(within: .seconds(3))
        XCTAssertEqual(exit, 4)
    }

    func testExitCodeReturnsPromptlyWhenCallerIsCancelled() async throws {
        let running = try runner.start(CommandInvocation(executable: shell, arguments: ["-c", "sleep 30"]))
        defer { running.terminate() }
        let waiter = Task { await running.exitCode(within: .seconds(30)) }
        try await Task.sleep(for: .milliseconds(100))
        let started = ContinuousClock.now
        waiter.cancel()
        let exit = await waiter.value
        XCTAssertNil(exit)
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(1))
    }
}
