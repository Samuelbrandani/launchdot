import XCTest
@testable import LaunchdotCore

@MainActor
final class ControlServerLifecycleTests: XCTestCase {
    private func makeDirectory() throws -> ShortTempDirectory {
        let directory = try ShortTempDirectory()
        addTeardownBlock { directory.remove() }
        return directory
    }

    private func makeLifecycle(_ directory: ShortTempDirectory) -> ControlServerLifecycle {
        ControlServerLifecycle(
            socketURL: directory.socketURL,
            makeHandler: { FakeControlHandler() },
            onStartFailure: { _ in }
        )
    }

    private func eventuallyAnswers(_ url: URL) async -> Bool {
        for _ in 0..<100 {
            if (try? await ControlClient(socketURL: url).send(.listSessions)) != nil { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    func testStartedLifecycleServesRequests() async throws {
        let directory = try makeDirectory()
        let lifecycle = makeLifecycle(directory)
        lifecycle.start()
        let answered = await eventuallyAnswers(directory.socketURL)
        await lifecycle.stop()?.value
        XCTAssertTrue(answered)
    }

    func testStopRightAfterStartLeavesNoSocket() async throws {
        let directory = try makeDirectory()
        let lifecycle = makeLifecycle(directory)
        lifecycle.start()
        let stopping = lifecycle.stop()
        await stopping?.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.socketURL.path))
        XCTAssertFalse(lifecycle.isActive)
    }

    func testStopAfterServingClosesTheSocket() async throws {
        let directory = try makeDirectory()
        let lifecycle = makeLifecycle(directory)
        lifecycle.start()
        _ = await eventuallyAnswers(directory.socketURL)
        await lifecycle.stop()?.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.socketURL.path))
        do {
            _ = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
            XCTFail("Expected the connection to fail after stop")
        } catch {}
    }

    func testStoppingALifecycleWhoseStartFailedLeavesTheLiveSocketAlone() async throws {
        let directory = try makeDirectory()
        let live = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await live.start()
        let failed = expectation(description: "start fails")
        let lifecycle = ControlServerLifecycle(
            socketURL: directory.socketURL,
            makeHandler: { FakeControlHandler() },
            onStartFailure: { _ in failed.fulfill() }
        )
        lifecycle.start()
        await fulfillment(of: [failed], timeout: 5)
        await lifecycle.stop()?.value
        let answered = await eventuallyAnswers(directory.socketURL)
        await live.stop()
        XCTAssertTrue(answered)
    }

    func testStopWithoutStartIsANoOp() throws {
        let directory = try makeDirectory()
        let lifecycle = makeLifecycle(directory)
        XCTAssertNil(lifecycle.stop())
    }

    func testRestartAfterStopServesAgain() async throws {
        let directory = try makeDirectory()
        let lifecycle = makeLifecycle(directory)
        lifecycle.start()
        await lifecycle.stop()?.value
        lifecycle.start()
        let answered = await eventuallyAnswers(directory.socketURL)
        await lifecycle.stop()?.value
        XCTAssertTrue(answered)
    }
}
