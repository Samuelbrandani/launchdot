import XCTest
@testable import LaunchdotCore

final class LogTailCursorTests: XCTestCase {
    private func buffer(_ range: Range<Int>, capacity: Int = 5_000) -> RingBuffer<String> {
        var ring = RingBuffer<String>(capacity: capacity)
        ring.append(contentsOf: range.map { "l\($0)" })
        return ring
    }

    private func texts(_ update: LogTailUpdate?) -> [String] {
        update?.lines.map(\.text) ?? []
    }

    func testFirstUpdateReplacesWithTheLastLimitLines() {
        var cursor = LogTailCursor()
        let update = cursor.update(buffer: buffer(0..<700), total: 700)
        XCTAssertEqual(update?.replace, true)
        XCTAssertEqual(update?.lines.count, 500)
        XCTAssertEqual(update?.lines.last?.text, "l699")
        XCTAssertEqual(update?.lines.first?.text, "l200")
    }

    func testNoChangeProducesNoUpdate() {
        var cursor = LogTailCursor()
        _ = cursor.update(buffer: buffer(0..<3), total: 3)
        XCTAssertNil(cursor.update(buffer: buffer(0..<3), total: 3))
    }

    func testAppendReturnsOnlyNewLines() {
        var cursor = LogTailCursor()
        _ = cursor.update(buffer: buffer(0..<3), total: 3)
        let update = cursor.update(buffer: buffer(0..<5), total: 5)
        XCTAssertEqual(update?.replace, false)
        XCTAssertEqual(update?.dropFromFront, 0)
        XCTAssertEqual(texts(update), ["l3", "l4"])
    }

    func testAppendBeyondLimitAsksToDropFromFront() {
        var cursor = LogTailCursor(visibleLimit: 5)
        _ = cursor.update(buffer: buffer(0..<5), total: 5)
        let update = cursor.update(buffer: buffer(0..<8), total: 8)
        XCTAssertEqual(update?.dropFromFront, 3)
        XCTAssertEqual(texts(update), ["l5", "l6", "l7"])
    }

    func testRingOverflowBetweenReadsForcesReplace() {
        var cursor = LogTailCursor(visibleLimit: 5)
        _ = cursor.update(buffer: buffer(0..<3, capacity: 5), total: 3)
        let update = cursor.update(buffer: buffer(0..<13, capacity: 5), total: 13)
        XCTAssertEqual(update?.replace, true)
        XCTAssertEqual(texts(update), ["l8", "l9", "l10", "l11", "l12"])
    }

    func testAdoptFilterReplacesAndFiltersCaseInsensitively() {
        var cursor = LogTailCursor()
        _ = cursor.update(buffer: buffer(0..<3), total: 3)
        var ring = RingBuffer<String>(capacity: 100)
        ring.append(contentsOf: ["Error one", "fine", "another ERROR"])
        let rendered = LogTailCursor.render(ring.elements, filter: "error", limit: 500)
        let update = cursor.adopt(filter: "error", rendered: rendered, total: 3)
        XCTAssertEqual(update.replace, true)
        XCTAssertEqual(texts(update), ["Error one", "another ERROR"])
    }

    func testFilterAppliesToAppendedLinesAfterAdopt() {
        var cursor = LogTailCursor()
        var ring = RingBuffer<String>(capacity: 100)
        ring.append(contentsOf: ["a error", "b"])
        _ = cursor.adopt(filter: "error", rendered: LogTailCursor.render(ring.elements, filter: "error", limit: 500), total: 2)
        ring.append(contentsOf: ["c", "d error"])
        XCTAssertEqual(texts(cursor.update(buffer: ring, total: 4)), ["d error"])
    }

    func testAppendWithNoMatchingLinesProducesNoUpdateButAdvances() {
        var cursor = LogTailCursor()
        var ring = RingBuffer<String>(capacity: 100)
        ring.append(contentsOf: ["x error"])
        _ = cursor.adopt(filter: "error", rendered: LogTailCursor.render(ring.elements, filter: "error", limit: 500), total: 1)
        ring.append(contentsOf: ["plain"])
        XCTAssertNil(cursor.update(buffer: ring, total: 2))
        XCTAssertNil(cursor.update(buffer: ring, total: 2))
    }

    func testLinesCarrySeverity() {
        var cursor = LogTailCursor()
        var ring = RingBuffer<String>(capacity: 10)
        ring.append(contentsOf: ["ok", "Error: bad"])
        let update = cursor.update(buffer: ring, total: 2)
        XCTAssertEqual(update?.lines.map(\.severity), [.normal, .error])
    }

    func testSetFilterForcesReplaceWithFilteredLines() {
        var cursor = LogTailCursor()
        cursor.setFilter("error")
        var ring = RingBuffer<String>(capacity: 10)
        ring.append(contentsOf: ["a error", "b"])
        XCTAssertEqual(texts(cursor.update(buffer: ring, total: 2)), ["a error"])
    }

    func testResetKeepsTheFilter() {
        var cursor = LogTailCursor()
        cursor.setFilter("error")
        var ring = RingBuffer<String>(capacity: 10)
        ring.append(contentsOf: ["a error", "b"])
        _ = cursor.update(buffer: ring, total: 2)
        cursor.reset()
        XCTAssertEqual(texts(cursor.update(buffer: ring, total: 2)), ["a error"])
    }

    func testResetForcesReplace() {
        var cursor = LogTailCursor()
        _ = cursor.update(buffer: buffer(0..<3), total: 3)
        cursor.reset()
        XCTAssertEqual(cursor.update(buffer: buffer(0..<3), total: 3)?.replace, true)
    }
}
