import XCTest
@testable import LaunchdotCore

@MainActor
final class ControlEndToEndTests: XCTestCase {
    func testRunReloadLogAndStopOverTheSocket() async throws {
        let directory = try ShortTempDirectory()
        addTeardownBlock { directory.remove() }
        let handle = FakeRunHandle()
        let harness = ControlHarness.make(handles: [handle])
        let server = ControlServer(socketURL: directory.socketURL, handler: harness.handler)
        try await server.start()
        let client = ControlClient(socketURL: directory.socketURL)

        let started = try await client.send(.run(RunParameters(workingDirectory: "/work/demo")))
        guard case .session(let summary) = started else { return XCTFail("Expected session, got \(started)") }
        harness.activeID.mutate { $0 = UUID(uuidString: summary.id) }

        handle.emit(.log("flutter: hello"))
        try await eventually { await MainActor.run { harness.store.sessions.first?.log.lines.count == 1 } }

        let reloaded = try await client.send(.hotReload(SessionParameters()))
        XCTAssertEqual(reloaded, .reloaded(ReloadSummary(sessionId: summary.id, kind: .reload, durationMilliseconds: 120)))

        let log = try await client.send(.readLog(ReadLogParameters()))
        guard case .log(let window) = log else { return XCTFail("Expected log, got \(log)") }
        XCTAssertTrue(window.lines.contains("flutter: hello"))

        let stopped = try await client.send(.stop(SessionParameters()))
        XCTAssertEqual(stopped, .done(MessageSummary(message: "Stopped demo dev on iPhone 17.")))
        XCTAssertEqual(handle.stopCount.value, 1)
        await server.stop()
    }
}
