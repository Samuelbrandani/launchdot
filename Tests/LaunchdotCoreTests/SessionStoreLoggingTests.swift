import XCTest
@testable import LaunchdotCore

@MainActor
private final class RecordingSink: SessionNotificationSink {
    private(set) var received: [NotificationKind] = []

    func notify(_ kinds: [NotificationKind], for session: RunSession) {
        received.append(contentsOf: kinds)
    }
}

@MainActor
final class SessionStoreLoggingTests: XCTestCase {
    private let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
    private let dev = Target(name: "dev")
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)

    private func makeLogDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func fileText(_ session: RunSession) -> String {
        guard let url = session.logFileURL else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    func testLinesReachRingBufferAndFile() async throws {
        let directory = try makeLogDirectory()
        let handle = FakeRunHandle()
        let store = SessionStore(logDirectory: directory)
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.log("flutter: hello"))
        handle.emit(.progress("Running Xcode build..."))
        try await eventually { await MainActor.run { session.log.lines.count == 2 } }
        try await eventually { await MainActor.run { self.fileText(session) == "flutter: hello\nRunning Xcode build...\n" } }
        XCTAssertEqual(session.logFileURL?.deletingLastPathComponent().lastPathComponent, "demo")
        XCTAssertEqual(session.logFileURL?.lastPathComponent, "\(session.id.uuidString).log")
        await store.stop(session)
    }

    func testNoLogDirectoryMeansNoFile() async throws {
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [FakeRunHandle()]))
        XCTAssertNil(session.logFileURL)
        await store.stop(session)
    }

    func testBurstIsFullyDeliveredToBufferAndFile() async throws {
        let directory = try makeLogDirectory()
        let handle = FakeRunHandle()
        let store = SessionStore(logDirectory: directory)
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        for index in 0..<3_000 {
            handle.emit(.log("line \(index)"))
        }
        try await eventually { await MainActor.run { session.log.totalLineCount == 3_000 } }
        XCTAssertEqual(session.log.lines.elements.last, "line 2999")
        try await eventually { await MainActor.run { self.fileText(session).split(separator: "\n").count == 3_000 } }
        await store.stop(session)
    }

    func testBuildFinishedReachesSink() async throws {
        let handle = FakeRunHandle()
        let sink = RecordingSink()
        let store = SessionStore(notificationSink: sink)
        _ = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.progress("Building"))
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { sink.received == [.buildFinished] } }
    }

    func testUserStopDoesNotNotifyExit() async throws {
        let handle = FakeRunHandle()
        let sink = RecordingSink()
        let store = SessionStore(notificationSink: sink)
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { session.status == .running } }
        await store.stop(session)
        try await eventually { await MainActor.run { session.status == .stopped } }
        XCTAssertEqual(sink.received, [.buildFinished])
    }

    func testUnexpectedExitNotifiesSessionExited() async throws {
        let handle = FakeRunHandle()
        let sink = RecordingSink()
        let store = SessionStore(notificationSink: sink)
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.started(url: nil))
        handle.emit(.exited(0))
        try await eventually { await MainActor.run { session.status == .stopped } }
        XCTAssertEqual(sink.received, [.buildFinished, .sessionExited])
    }
}
