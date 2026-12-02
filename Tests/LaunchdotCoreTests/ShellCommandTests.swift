import XCTest
@testable import LaunchdotCore

final class ShellCommandTests: XCTestCase {
    private let environment = ProcessInfo.processInfo.environment
    private let directory = FileManager.default.temporaryDirectory

    func testTimeoutKillsDescendantsThatIgnoreTerminate() async throws {
        let marker = directory.appendingPathComponent("shell-group-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: marker) }
        let command = "echo $$ > \(ShellQuoting.quote(marker.path)); (trap '' TERM; exec sleep 100) & wait"
        let started = ContinuousClock.now
        do {
            _ = try await ShellCommand.output(of: command, in: directory, environment: environment, timeout: .milliseconds(500))
            XCTFail("Expected a timeout")
        } catch let error as ShellCommandError {
            XCTAssertEqual(error, .timedOut)
        }
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(3))
        let group = try XCTUnwrap(Int32(String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        let gone = await groupIsGone(group)
        XCTAssertTrue(gone)
    }

    func testCancellationStopsTheCommandAndThrows() async throws {
        let marker = directory.appendingPathComponent("shell-cancel-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: marker) }
        let command = "echo $$ > \(ShellQuoting.quote(marker.path)); sleep 100; echo done"
        let environment = environment
        let directory = directory
        let task = Task {
            try await ShellCommand.output(of: command, in: directory, environment: environment, timeout: .seconds(60))
        }
        try await Task.sleep(for: .milliseconds(500))
        let started = ContinuousClock.now
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
        }
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(5))
        let group = try XCTUnwrap(Int32(String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        let gone = await groupIsGone(group)
        XCTAssertTrue(gone)
    }

    func testCancelledBeforeStartThrowsWithoutRunning() async {
        let environment = environment
        let directory = directory
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ShellCommand.output(of: "echo hi", in: directory, environment: environment, timeout: .seconds(5))
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    private func groupIsGone(_ group: Int32) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(8)
        while killpg(group, 0) == 0 {
            if ContinuousClock.now >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return true
    }
}
