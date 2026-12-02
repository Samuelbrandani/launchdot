import XCTest
@testable import LaunchdotCore

@MainActor
final class SessionApplyBatchTests: XCTestCase {
    private func makeSession(id: UUID = UUID(), logFileURL: URL? = nil) -> RunSession {
        RunSession(
            id: id,
            project: Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo")),
            target: Target(name: "dev"),
            device: Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator),
            handle: FakeRunHandle(),
            logFileURL: logFileURL
        )
    }

    func testBatchAppendsLogAndProgressLinesInOrderAndCountsThem() {
        let session = makeSession()
        session.applyBatch([.log("a"), .progress("b"), .log("c")])
        XCTAssertEqual(session.log.lines.elements, ["a", "b", "c"])
        XCTAssertEqual(session.log.totalLineCount, 3)
        XCTAssertEqual(session.status, .building)
    }

    func testTotalLineCountKeepsGrowingPastCapacity() {
        let session = makeSession()
        session.applyBatch((0..<(SessionLog.capacity + 5)).map { .log("l\($0)") })
        XCTAssertEqual(session.log.lines.count, SessionLog.capacity)
        XCTAssertEqual(session.log.totalLineCount, SessionLog.capacity + 5)
    }

    func testBatchReturnsTriggeredNotifications() {
        let session = makeSession()
        let kinds = session.applyBatch([.progress("Building"), .started(url: nil), .failed("boom")])
        XCTAssertEqual(kinds, [.buildFinished, .sessionExited])
    }

    func testBuildFailureThenExitNotifiesOnce() {
        let session = makeSession()
        let kinds = session.applyBatch([.progress("Building"), .failed("Xcode"), .exited(1)])
        XCTAssertEqual(kinds, [.buildFailed])
        XCTAssertEqual(session.status, .failed)
    }

    func testUserStopSuppressesExitNotification() {
        let session = makeSession()
        session.applyBatch([.started(url: nil)])
        session.markStopRequested()
        XCTAssertEqual(session.applyBatch([.exited(0)]), [])
        XCTAssertEqual(session.status, .stopped)
    }

    func testSessionKeepsGivenIdentityAndLogFile() {
        let id = UUID()
        let file = URL(fileURLWithPath: "/tmp/x.log")
        let session = makeSession(id: id, logFileURL: file)
        XCTAssertEqual(session.id, id)
        XCTAssertEqual(session.logFileURL, file)
    }
}
