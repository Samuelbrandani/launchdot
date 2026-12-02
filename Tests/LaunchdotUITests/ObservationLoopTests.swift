import XCTest
import Observation
@testable import LaunchdotUI

@MainActor
@Observable
private final class Counter {
    var value = 0
}

@MainActor
final class ObservationLoopTests: XCTestCase {
    private func settle() async {
        for _ in 0..<10 { await Task.yield() }
    }

    func testDeliversTheInitialValueAndEachChange() async {
        let counter = Counter()
        var received: [Int] = []
        let loop = ObservationLoop(read: { counter.value }) { received.append($0) }
        loop.start()
        counter.value = 1
        await settle()
        counter.value = 2
        await settle()
        XCTAssertEqual(received, [0, 1, 2])
    }

    func testStopEndsDelivery() async {
        let counter = Counter()
        var received: [Int] = []
        let loop = ObservationLoop(read: { counter.value }) { received.append($0) }
        loop.start()
        loop.stop()
        counter.value = 1
        await settle()
        XCTAssertEqual(received, [0])
        XCTAssertFalse(loop.isRunning)
    }

    func testRestartingWithoutAChangeKeepsASingleChain() async {
        let counter = Counter()
        var received: [Int] = []
        let loop = ObservationLoop(read: { counter.value }) { received.append($0) }
        loop.start()
        for _ in 0..<3 {
            loop.stop()
            loop.start()
        }
        received.removeAll()
        counter.value = 1
        await settle()
        counter.value = 2
        await settle()
        XCTAssertEqual(received, [1, 2])
    }
}
