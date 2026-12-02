import XCTest
@testable import LaunchdotCore

@MainActor
private final class FakeQuitPrompt: QuitPrompting {
    private let choice: QuitChoice
    private(set) var askedCounts: [Int] = []

    init(choice: QuitChoice) {
        self.choice = choice
    }

    func choose(liveSessionCount: Int) -> QuitChoice {
        askedCounts.append(liveSessionCount)
        return choice
    }
}

@MainActor
final class QuitFlowTests: XCTestCase {
    private let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
    private let dev = Target(name: "dev")
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let pixel = Device(id: "pixel-1", name: "Pixel 9", platform: .android, kind: .physical)

    private func start(_ handle: FakeRunHandle, on device: Device, in store: SessionStore) async throws -> RunSession {
        try await store.start(project: project, target: dev, device: device, provider: FakeProvider(handles: [handle]))
    }

    func testNoLiveSessionsTerminatesNow() {
        XCTAssertEqual(QuitPolicy.decision(liveSessionCount: 0), .terminateNow)
    }

    func testLiveSessionsAsk() {
        XCTAssertEqual(QuitPolicy.decision(liveSessionCount: 2), .ask(liveSessionCount: 2))
    }

    func testChoiceMapsToOutcome() {
        XCTAssertEqual(QuitPolicy.outcome(for: .stopSessions), .stopThenTerminate)
        XCTAssertEqual(QuitPolicy.outcome(for: .keepRunning), .terminateNow)
    }

    func testStopAllStopsOnlyLiveSessions() async throws {
        let store = SessionStore()
        let live = FakeRunHandle()
        let ended = FakeRunHandle()
        let running = try await start(live, on: iPhone, in: store)
        let finished = try await start(ended, on: pixel, in: store)
        ended.emit(.exited(0))
        try await eventually { await MainActor.run { finished.status == .stopped } }
        await store.stopAll()
        XCTAssertEqual(live.stopCount.value, 1)
        XCTAssertEqual(ended.stopCount.value, 0)
        try await eventually { await MainActor.run { running.status == .stopped } }
    }

    func testFlowWithoutLiveSessionsDoesNotAsk() {
        let prompt = FakeQuitPrompt(choice: .stopSessions)
        let flow = QuitFlow(sessions: SessionStore(), prompt: prompt)
        XCTAssertEqual(flow.begin(onStopped: {}), .terminateNow)
        XCTAssertEqual(prompt.askedCounts, [])
    }

    func testKeepRunningTerminatesWithoutStopping() async throws {
        let store = SessionStore()
        let handle = FakeRunHandle()
        _ = try await start(handle, on: iPhone, in: store)
        let prompt = FakeQuitPrompt(choice: .keepRunning)
        let flow = QuitFlow(sessions: store, prompt: prompt)
        XCTAssertEqual(flow.begin(onStopped: {}), .terminateNow)
        XCTAssertEqual(prompt.askedCounts, [1])
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(handle.stopCount.value, 0)
    }

    func testStopSessionsStopsEverySessionThenFinishes() async throws {
        let store = SessionStore()
        let first = FakeRunHandle()
        let second = FakeRunHandle()
        _ = try await start(first, on: iPhone, in: store)
        _ = try await start(second, on: pixel, in: store)
        let prompt = FakeQuitPrompt(choice: .stopSessions)
        let flow = QuitFlow(sessions: store, prompt: prompt)
        let finished = LockedValue(false)
        XCTAssertEqual(flow.begin(onStopped: { finished.mutate { $0 = true } }), .stopThenTerminate)
        XCTAssertEqual(prompt.askedCounts, [2])
        try await eventually { finished.value }
        XCTAssertEqual(first.stopCount.value, 1)
        XCTAssertEqual(second.stopCount.value, 1)
    }
}
