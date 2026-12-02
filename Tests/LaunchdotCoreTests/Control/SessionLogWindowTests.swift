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
        XCTAssertEqual(window, LogWindow(lines: ["l5", "l6", "l7"], cursor: 8))
        let all = log.window(after: 2, limit: SessionLog.capacity * 2)
        XCTAssertEqual(all.lines.first, "l5")
        XCTAssertEqual(all.lines.count, SessionLog.capacity)
        XCTAssertEqual(all.cursor, SessionLog.capacity + 5)
    }

    func testMoreNewLinesThanTheLimitAfterACursorArePagedInOrder() {
        let log = makeLog(count: 10)
        let first = log.window(after: 2, limit: 3)
        XCTAssertEqual(first, LogWindow(lines: ["l2", "l3", "l4"], cursor: 5))
        let second = log.window(after: first.cursor, limit: 3)
        XCTAssertEqual(second, LogWindow(lines: ["l5", "l6", "l7"], cursor: 8))
        let third = log.window(after: second.cursor, limit: 3)
        XCTAssertEqual(third, LogWindow(lines: ["l8", "l9"], cursor: 10))
    }

    func testCursorInTheFutureReturnsNothing() {
        XCTAssertEqual(makeLog(count: 3).window(after: 99, limit: 10), LogWindow(lines: [], cursor: 3))
    }
}
