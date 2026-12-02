import XCTest
@testable import LaunchdotCore

final class EventBatcherTests: XCTestCase {
    func testLogsWaitForTheIntervalAndArriveTogether() async {
        let batcher = EventBatcher(interval: .milliseconds(50), maxEvents: 1_000)
        var iterator = batcher.batches.makeAsyncIterator()
        let start = ContinuousClock.now
        await batcher.add(.log("a"))
        await batcher.add(.log("b"))
        await batcher.add(.progress("c"))
        let batch = await iterator.next()
        XCTAssertEqual(batch, [.log("a"), .log("b"), .progress("c")])
        XCTAssertGreaterThanOrEqual(start.duration(to: .now), .milliseconds(40))
        await batcher.finish()
    }

    func testReachingMaxEventsFlushesImmediately() async {
        let batcher = EventBatcher(interval: .seconds(30), maxEvents: 3)
        var iterator = batcher.batches.makeAsyncIterator()
        for index in 0..<7 {
            await batcher.add(.log("l\(index)"))
        }
        let first = await iterator.next()
        let second = await iterator.next()
        XCTAssertEqual(first, [.log("l0"), .log("l1"), .log("l2")])
        XCTAssertEqual(second, [.log("l3"), .log("l4"), .log("l5")])
        await batcher.finish()
        let third = await iterator.next()
        XCTAssertEqual(third, [.log("l6")])
        let end = await iterator.next()
        XCTAssertNil(end)
    }

    func testUrgentEventFlushesPendingLogsWithIt() async {
        let batcher = EventBatcher(interval: .seconds(30), maxEvents: 1_000)
        var iterator = batcher.batches.makeAsyncIterator()
        await batcher.add(.log("a"))
        await batcher.add(.log("b"))
        await batcher.add(.started(url: nil))
        let batch = await iterator.next()
        XCTAssertEqual(batch, [.log("a"), .log("b"), .started(url: nil)])
        await batcher.finish()
    }

    func testFinishFlushesRemainderThenEndsStream() async {
        let batcher = EventBatcher(interval: .seconds(30), maxEvents: 1_000)
        var iterator = batcher.batches.makeAsyncIterator()
        await batcher.add(.log("tail"))
        await batcher.finish()
        let batch = await iterator.next()
        XCTAssertEqual(batch, [.log("tail")])
        let end = await iterator.next()
        XCTAssertNil(end)
    }

    func testFinishWithNothingPendingEmitsNoEmptyBatch() async {
        let batcher = EventBatcher()
        var iterator = batcher.batches.makeAsyncIterator()
        await batcher.finish()
        let end = await iterator.next()
        XCTAssertNil(end)
    }

    func testEventsAfterFinishAreDropped() async {
        let batcher = EventBatcher()
        var iterator = batcher.batches.makeAsyncIterator()
        await batcher.finish()
        await batcher.add(.log("late"))
        let end = await iterator.next()
        XCTAssertNil(end)
    }
}
