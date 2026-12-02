import XCTest
@testable import LaunchdotCore

@MainActor
final class SessionLogWindowTests: XCTestCase {
    private func makeLog(count: Int) -> SessionLog {
        let log = SessionLog()
        log.append(contentsOf: (0..<count).map { "l\($0)" })
        return log
    }

    func testWindowWithoutCursorReturnsNewestLines() {
        let window = makeLog(count: 10).window(after: nil, limit: 3)
        XCTAssertEqual(window, LogWindow(lines: ["l7", "l8", "l9"], cursor: 10))
    }

    func testWindowAfterCursorReturnsOnlyNewerLines() {
        let log = makeLog(count: 10)
        XCTAssertEqual(log.window(after: 7, limit: 100), LogWindow(lines: ["l7", "l8", "l9"], cursor: 10))
        XCTAssertEqual(log.window(after: 10, limit: 100), LogWindow(lines: [], cursor: 10))
    }

    func testCursorOlderThanTheBufferReturnsOldestAvailable() {
        let log = makeLog(count: SessionLog.capacity + 5)
        let window = log.window(after: 2, limit: 3)
        XCTAssertEqual(window.lines, ["l\(SessionLog.capacity + 2)", "l\(SessionLog.capacity + 3)", "l\(SessionLog.capacity + 4)"])
        XCTAssertEqual(window.cursor, SessionLog.capacity + 5)
        XCTAssertEqual(log.window(after: 2, limit: SessionLog.capacity * 2).lines.first, "l5")
    }

    func testCursorInTheFutureReturnsNothing() {
        XCTAssertEqual(makeLog(count: 3).window(after: 99, limit: 10), LogWindow(lines: [], cursor: 3))
    }
}
