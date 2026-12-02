import XCTest
@testable import LaunchdotCore

@MainActor
private final class StubQuitPrompt: QuitPrompting {
    private let choice: QuitChoice

    init(choice: QuitChoice) {
        self.choice = choice
    }

    func choose(liveSessionCount: Int) -> QuitChoice {
        choice
    }
}

@MainActor
final class QuitKeepRunningTests: XCTestCase {
    private let flutterApp = Project(name: "app", root: URL(fileURLWithPath: "/tmp/app"))
    private let webApp = Project(name: "web", root: URL(fileURLWithPath: "/tmp/web"), provider: .command)
    private let dev = Target(name: "dev")
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let chrome = Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser)

    func testOnlyFlutterSessionsOutliveLaunchdot() {
        XCTAssertFalse(QuitPolicy.stops(.flutter, on: .keepRunning))
        XCTAssertTrue(QuitPolicy.stops(.command, on: .keepRunning))
        XCTAssertTrue(QuitPolicy.stops(.flutter, on: .stopSessions))
        XCTAssertTrue(QuitPolicy.stops(.command, on: .stopSessions))
    }

    func testOutcomeDependsOnWhatIsLive() {
        XCTAssertEqual(QuitPolicy.outcome(for: .keepRunning, liveProviders: [.flutter, .flutter]), .terminateNow)
        XCTAssertEqual(QuitPolicy.outcome(for: .keepRunning, liveProviders: [.flutter, .command]), .stopThenTerminate)
        XCTAssertEqual(QuitPolicy.outcome(for: .stopSessions, liveProviders: [.flutter]), .stopThenTerminate)
    }

    func testKeepRunningStopsOnlyCommandSessions() async throws {
        let store = SessionStore()
        let flutterHandle = FakeRunHandle()
        let commandHandle = FakeRunHandle()
        _ = try await store.start(project: flutterApp, target: dev, device: iPhone, provider: FakeProvider(handles: [flutterHandle]))
        _ = try await store.start(project: webApp, target: dev, device: chrome, provider: FakeProvider(handles: [commandHandle]))
        let flow = QuitFlow(sessions: store, prompt: StubQuitPrompt(choice: .keepRunning))
        let finished = LockedValue(false)
        XCTAssertEqual(flow.begin(onStopped: { finished.mutate { $0 = true } }), .stopThenTerminate)
        try await eventually { finished.value }
        XCTAssertEqual(commandHandle.stopCount.value, 1)
        XCTAssertEqual(flutterHandle.stopCount.value, 0)
    }
}
