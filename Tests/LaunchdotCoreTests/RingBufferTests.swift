import XCTest
@testable import LaunchdotCore

final class RingBufferTests: XCTestCase {
    func testKeepsInsertionOrderBelowCapacity() {
        var buffer = RingBuffer<Int>(capacity: 3)
        buffer.append(1)
        buffer.append(2)
        XCTAssertEqual(buffer.elements, [1, 2])
        XCTAssertEqual(buffer.count, 2)
    }

    func testDropsOldestWhenFull() {
        var buffer = RingBuffer<Int>(capacity: 3)
        buffer.append(contentsOf: [1, 2, 3, 4, 5])
        XCTAssertEqual(buffer.elements, [3, 4, 5])
        XCTAssertEqual(buffer.count, 3)
    }

    func testSuffixReturnsNewest() {
        var buffer = RingBuffer<Int>(capacity: 4)
        buffer.append(contentsOf: [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(buffer.suffix(2), [5, 6])
    }

    func testEmptyBuffer() {
        let buffer = RingBuffer<String>(capacity: 2)
        XCTAssertEqual(buffer.elements, [])
        XCTAssertEqual(buffer.suffix(5), [])
    }
}
