import XCTest
@testable import LaunchdotCore

@MainActor
final class BoundedShutdownTests: XCTestCase {
    func testStepsRunInOrderAndComplete() {
        let order = LockedValue<[String]>([])
        let outcome = BoundedShutdown.run(budget: .seconds(2), steps: [
            {
                try? await Task.sleep(for: .milliseconds(50))
                order.mutate { $0.append("control") }
            },
            { order.mutate { $0.append("daemons") } }
        ])
        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(order.value, ["control", "daemons"])
    }

    func testAHangingStepIsAbandonedAtTheDeadline() {
        let reachedSecondStep = LockedValue(false)
        let started = ContinuousClock.now
        let outcome = BoundedShutdown.run(budget: .milliseconds(200), steps: [
            { try? await Task.sleep(for: .seconds(5)) },
            { reachedSecondStep.mutate { $0 = true } }
        ])
        let elapsed = ContinuousClock.now - started
        XCTAssertEqual(outcome, .timedOut)
        XCTAssertGreaterThanOrEqual(elapsed, .milliseconds(200))
        XCTAssertLessThan(elapsed, .seconds(1))
        XCTAssertFalse(reachedSecondStep.value)
    }

    func testAStepMayHopToTheMainActor() {
        let hopped = LockedValue(false)
        let outcome = BoundedShutdown.run(budget: .seconds(2), steps: [
            { await MainActor.run { hopped.mutate { $0 = true } } }
        ])
        XCTAssertEqual(outcome, .completed)
        XCTAssertTrue(hopped.value)
    }

    func testNoStepsCompletesAtOnce() {
        XCTAssertEqual(BoundedShutdown.run(budget: .seconds(1), steps: []), .completed)
    }
}
