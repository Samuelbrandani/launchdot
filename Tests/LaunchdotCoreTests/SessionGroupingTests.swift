import XCTest
@testable import LaunchdotCore

@MainActor
final class SessionGroupingTests: XCTestCase {
    private let alpha = Project(name: "alpha", root: URL(fileURLWithPath: "/tmp/alpha"))
    private let beta = Project(name: "beta", root: URL(fileURLWithPath: "/tmp/beta"))
    private let dev = Target(name: "dev")
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let chrome = Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser)

    private func makeSession(_ project: Project, _ device: Device, events: [RunEvent] = []) -> RunSession {
        let session = RunSession(project: project, target: dev, device: device, handle: FakeRunHandle())
        session.applyBatch(events)
        return session
    }

    func testProjectWithTwoLiveSessionsOffersReloadAll() {
        let sessions = [makeSession(alpha, iPhone), makeSession(alpha, chrome), makeSession(beta, iPhone)]
        XCTAssertEqual(SessionGrouping.projectsOfferingReloadAll(sessions), [alpha])
    }

    func testSingleSessionPerProjectOffersNothing() {
        let sessions = [makeSession(alpha, iPhone), makeSession(beta, iPhone)]
        XCTAssertEqual(SessionGrouping.projectsOfferingReloadAll(sessions), [])
    }

    func testStoppedSessionsDoNotCount() {
        let stopped = makeSession(alpha, chrome, events: [.started(url: nil), .exited(0)])
        XCTAssertEqual(SessionGrouping.projectsOfferingReloadAll([makeSession(alpha, iPhone), stopped]), [])
    }

    func testReloadableSessionsAreRunningOnesOfTheProject() {
        let running = makeSession(alpha, iPhone, events: [.started(url: nil)])
        let building = makeSession(alpha, chrome, events: [.progress("Building")])
        let other = makeSession(beta, iPhone, events: [.started(url: nil)])
        XCTAssertEqual(SessionGrouping.reloadableSessions(of: alpha, in: [running, building, other]).map(\.id), [running.id])
    }

    func testReloadAllReloadsEveryRunningSessionOfTheProject() async throws {
        let first = FakeRunHandle()
        let second = FakeRunHandle()
        let third = FakeRunHandle()
        let provider = FakeProvider(handles: [first, second, third])
        let store = SessionStore()
        let a = try await store.start(project: alpha, target: dev, device: iPhone, provider: provider)
        let b = try await store.start(project: alpha, target: dev, device: chrome, provider: provider)
        let c = try await store.start(project: beta, target: dev, device: iPhone, provider: provider)
        for handle in [first, second, third] {
            handle.emit(.started(url: nil))
        }
        try await eventually { await MainActor.run { [a, b, c].allSatisfy { $0.status == .running } } }
        await store.reloadAll(in: alpha)
        XCTAssertEqual(first.reloadCount.value, 1)
        XCTAssertEqual(second.reloadCount.value, 1)
        XCTAssertEqual(third.reloadCount.value, 0)
    }
}
