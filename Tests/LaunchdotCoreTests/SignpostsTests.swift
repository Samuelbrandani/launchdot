import XCTest
@testable import LaunchdotCore

final class SignpostsTests: XCTestCase {
    private struct Failure: Error {}

    func testStaticNamesMatchRawValues() {
        for name in SignpostName.allCases {
            XCTAssertEqual("\(name.staticName)", name.rawValue)
        }
    }

    func testIntervalRecordsCountAndDuration() async {
        let before = Signposts.statistics(.hoverToPill)
        let value = await Signposts.interval(.hoverToPill) {
            try? await Task.sleep(for: .milliseconds(20))
            return 42
        }
        let delta = Signposts.statistics(.hoverToPill).subtracting(before)
        XCTAssertEqual(value, 42)
        XCTAssertEqual(delta.count, 1)
        XCTAssertGreaterThanOrEqual(delta.totalNanoseconds, 19_000_000)
    }

    func testIntervalRecordsEvenWhenBodyThrows() async {
        let before = Signposts.statistics(.reloadRoundTrip)
        do {
            try await Signposts.interval(.reloadRoundTrip) { () async throws -> Void in throw Failure() }
            XCTFail("Expected the body error to propagate")
        } catch {
            XCTAssertTrue(error is Failure)
        }
        XCTAssertEqual(Signposts.statistics(.reloadRoundTrip).subtracting(before).count, 1)
    }

    func testIntervalSyncReturnsValueAndRecords() {
        let before = Signposts.statistics(.processScan)
        let value = Signposts.intervalSync(.processScan) { 7 }
        XCTAssertEqual(value, 7)
        XCTAssertEqual(Signposts.statistics(.processScan).subtracting(before).count, 1)
    }

    func testBeginAndEndSpanSeparateCalls() async throws {
        let before = Signposts.statistics(.launch)
        let token = Signposts.begin(.launch)
        try await Task.sleep(for: .milliseconds(10))
        Signposts.end(token)
        let delta = Signposts.statistics(.launch).subtracting(before)
        XCTAssertEqual(delta.count, 1)
        XCTAssertGreaterThanOrEqual(delta.totalNanoseconds, 9_000_000)
    }

    func testConcurrentIntervalsAreAllCounted() async {
        let before = Signposts.statistics(.projectScan)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<100 {
                group.addTask { Signposts.intervalSync(.projectScan) {} }
            }
        }
        XCTAssertEqual(Signposts.statistics(.projectScan).subtracting(before).count, 100)
    }

    func testSnapshotListsEveryNameOnceInDeclarationOrder() {
        XCTAssertEqual(Signposts.snapshot().map(\.name), SignpostName.allCases)
    }

    func testMeanNanoseconds() {
        let statistics = IntervalStatistics(count: 2, totalNanoseconds: 30, maxNanoseconds: 20)
        XCTAssertEqual(statistics.meanNanoseconds, 15)
        XCTAssertEqual(IntervalStatistics.empty.meanNanoseconds, 0)
    }
}
