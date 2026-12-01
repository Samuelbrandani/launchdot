import XCTest
@testable import LaunchdotUI

final class DwellTrackerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testFirstObservationReportsACandidateChange() {
        var tracker = DwellTracker(dwell: 1)
        XCTAssertTrue(tracker.observe("A", now: start))
    }

    func testSameDisplayAgainDoesNotReportAChange() {
        var tracker = DwellTracker(dwell: 1)
        _ = tracker.observe("A", now: start)
        XCTAssertFalse(tracker.observe("A", now: start.addingTimeInterval(0.5)))
    }

    func testNotConfirmedBeforeTheDwellElapses() {
        var tracker = DwellTracker(dwell: 1)
        _ = tracker.observe("A", now: start)
        XCTAssertNil(tracker.confirmed(now: start.addingTimeInterval(0.99)))
    }

    func testConfirmedAfterTheDwellElapses() {
        var tracker = DwellTracker(dwell: 1)
        _ = tracker.observe("A", now: start)
        XCTAssertEqual(tracker.confirmed(now: start.addingTimeInterval(1)), "A")
    }

    func testMovingToAnotherDisplayRestartsTheClock() {
        var tracker = DwellTracker(dwell: 1)
        _ = tracker.observe("A", now: start)
        XCTAssertTrue(tracker.observe("B", now: start.addingTimeInterval(0.9)))
        XCTAssertNil(tracker.confirmed(now: start.addingTimeInterval(1.5)))
        XCTAssertEqual(tracker.confirmed(now: start.addingTimeInterval(1.9)), "B")
    }
}
