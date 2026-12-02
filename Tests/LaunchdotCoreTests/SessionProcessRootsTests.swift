import XCTest
@testable import LaunchdotCore

extension FakeRunHandle: ProcessBackedHandle {
    var processIdentifier: Int32 { 4_242 }
}

@MainActor
final class SessionProcessRootsTests: XCTestCase {
    private let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
    private let target = Target(name: "dev")
    private let device = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)

    func testActiveSessionExposesItsProcessIdentifier() async throws {
        let store = SessionStore()
        let session = try await store.start(project: project, target: target, device: device, provider: FakeProvider(handles: [FakeRunHandle()]))
        XCTAssertEqual(store.processRoots, [session.id: 4_242])
    }

    func testFinishedSessionIsNotARoot() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: target, device: device, provider: FakeProvider(handles: [handle]))
        handle.emit(.exited(0))
        try await eventually { await MainActor.run { session.status == .stopped } }
        XCTAssertTrue(store.processRoots.isEmpty)
    }
}
