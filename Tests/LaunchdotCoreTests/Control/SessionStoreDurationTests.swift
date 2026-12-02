import XCTest
@testable import LaunchdotCore

@MainActor
final class SessionStoreDurationTests: XCTestCase {
    private let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
    private let device = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)

    private func startSession(_ store: SessionStore) async throws -> RunSession {
        let handle = FakeRunHandle(reloadDuration: .milliseconds(250))
        let session = try await store.start(project: project, target: Target(name: "dev"), device: device, provider: FakeProvider(handles: [handle]))
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { session.status == .running } }
        return session
    }

    func testReloadReturnsTheHandleDuration() async throws {
        let store = SessionStore()
        let session = try await startSession(store)
        let duration = try await store.reload(session)
        XCTAssertEqual(duration, .milliseconds(250))
        await store.stop(session)
    }

    func testRestartReturnsTheHandleDuration() async throws {
        let store = SessionStore()
        let session = try await startSession(store)
        let duration = try await store.restart(session)
        XCTAssertEqual(duration, .milliseconds(250))
        await store.stop(session)
    }
}
