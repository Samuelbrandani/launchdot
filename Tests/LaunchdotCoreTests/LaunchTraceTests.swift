import XCTest
@testable import LaunchdotCore

final class LaunchTraceTests: XCTestCase {
    func testFinishEndsTheIntervalBeganEarlierExactlyOnce() {
        let before = Signposts.statistics(.launch)
        LaunchTrace.begin()
        LaunchTrace.finish()
        LaunchTrace.finish()
        XCTAssertEqual(Signposts.statistics(.launch).subtracting(before).count, 1)
    }

    func testFinishWithoutBeginRecordsNothing() {
        let before = Signposts.statistics(.launch)
        LaunchTrace.finish()
        XCTAssertEqual(Signposts.statistics(.launch).subtracting(before).count, 0)
    }
}
