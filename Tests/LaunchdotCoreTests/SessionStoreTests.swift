import XCTest
@testable import LaunchdotCore

@MainActor
final class SessionStoreTests: XCTestCase {
    private let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
    private let dev = Target(name: "dev", flavor: "dev")
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let chrome = Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser)

    func testStatusFollowsRunEvents() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        XCTAssertEqual(session.status, .starting)

        handle.emit(.progress("Running Xcode build..."))
        try await eventually { await MainActor.run { session.status == .building } }

        handle.emit(.log("flutter: hello"))
        try await eventually { await MainActor.run { session.log.lines.elements.contains("flutter: hello") } }

        let url = URL(string: "http://localhost:8080")!
        handle.emit(.started(url: url))
        try await eventually { await MainActor.run { session.status == .running } }
        XCTAssertEqual(session.webURL, url)

        try await store.reload(session)
        try await eventually { await MainActor.run { session.lastReload == .milliseconds(120) } }
        XCTAssertEqual(session.status, .running)

        handle.emit(.failed("Device disconnected"))
        handle.emit(.exited(1))
        try await eventually { await MainActor.run { session.status == .failed } }
        XCTAssertEqual(session.failureSummary, "Device disconnected")
    }

    func testProgressDuringReloadKeepsReloadingStatus() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { session.status == .running } }
        session.apply(.progress("Performing hot reload..."))
        XCTAssertEqual(session.status, .running)
    }

    func testStopMarksSessionStoppedAndKeepsIt() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        await store.stop(session)
        try await eventually { await MainActor.run { session.status == .stopped } }
        XCTAssertEqual(store.sessions.count, 1)
        store.dismiss(session)
        XCTAssertTrue(store.sessions.isEmpty)
        try await eventually { handle.stopCount.value == 2 }
    }

    func testDismissingFailedSessionStillStopsItsProcess() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.started(url: nil))
        handle.emit(.failed("Application stopped with error"))
        try await eventually { await MainActor.run { session.status == .failed } }
        store.dismiss(session)
        XCTAssertTrue(store.sessions.isEmpty)
        try await eventually { handle.stopCount.value == 1 }
    }

    func testRecoveringFromFailureClearsFailureSummary() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        session.apply(.failed("Compilation failed"))
        XCTAssertEqual(session.failureSummary, "Compilation failed")
        session.apply(.reloaded(.milliseconds(80)))
        XCTAssertEqual(session.status, .running)
        XCTAssertNil(session.failureSummary)
        session.apply(.failed("Compilation failed"))
        session.apply(.started(url: nil))
        XCTAssertNil(session.failureSummary)
    }

    func testDismissingRunningSessionStopsItsProcess() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { session.status == .running } }
        store.dismiss(session)
        XCTAssertTrue(store.sessions.isEmpty)
        try await eventually { handle.stopCount.value == 1 }
    }

    func testConcurrentStartsOfSameTupleKeepOneSession() async throws {
        let first = FakeRunHandle()
        let second = FakeRunHandle()
        let provider = FakeProvider(handles: [first, second])
        let store = SessionStore()
        async let a = store.start(project: project, target: dev, device: iPhone, provider: provider)
        async let b = store.start(project: project, target: dev, device: iPhone, provider: provider)
        let sessions = try await [a, b]
        XCTAssertEqual(store.sessions.count, 1)
        XCTAssertEqual(first.stopCount.value + second.stopCount.value, 1)
        XCTAssertTrue(sessions.contains { $0 === store.sessions.first })
    }

    func testRunningSameTupleReplacesSession() async throws {
        let first = FakeRunHandle()
        let second = FakeRunHandle()
        let provider = FakeProvider(handles: [first, second])
        let store = SessionStore()
        let original = try await store.start(project: project, target: dev, device: iPhone, provider: provider)
        let replacement = try await store.start(project: project, target: dev, device: iPhone, provider: provider)
        XCTAssertEqual(first.stopCount.value, 1)
        XCTAssertEqual(store.sessions.count, 1)
        XCTAssertTrue(store.sessions.first === replacement)
        XCTAssertFalse(store.sessions.contains { $0 === original })
    }

    func testDifferentDevicesRunInParallel() async throws {
        let provider = FakeProvider(handles: [FakeRunHandle(), FakeRunHandle()])
        let store = SessionStore()
        _ = try await store.start(project: project, target: dev, device: iPhone, provider: provider)
        _ = try await store.start(project: project, target: dev, device: chrome, provider: provider)
        XCTAssertEqual(store.sessions.count, 2)
    }

    func testLogIsBounded() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        for index in 0..<(SessionLog.capacity + 10) {
            session.apply(.log("line \(index)"))
        }
        XCTAssertEqual(session.log.lines.count, SessionLog.capacity)
        XCTAssertEqual(session.log.lines.elements.first, "line 10")
    }

    func testRunningSameDeviceWithDifferentStateReplacesSession() async throws {
        let first = FakeRunHandle()
        let second = FakeRunHandle()
        let provider = FakeProvider(handles: [first, second])
        let store = SessionStore()
        let offline = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator, state: .offline)
        _ = try await store.start(project: project, target: dev, device: offline, provider: provider)
        _ = try await store.start(project: project, target: dev, device: iPhone, provider: provider)
        XCTAssertEqual(first.stopCount.value, 1)
        XCTAssertEqual(store.sessions.count, 1)
    }
}
