import XCTest
import LaunchdotCore
@testable import LaunchdotUI

final class MoonPhaseTests: XCTestCase {
    func testNoSessionsIsNewMoon() {
        XCTAssertEqual(MoonPhase.aggregate([]), .new)
    }

    func testStoppedOnlyIsNewMoon() {
        XCTAssertEqual(MoonPhase.aggregate([.stopped, .stopped]), .new)
    }

    func testRunningIsFullMoon() {
        XCTAssertEqual(MoonPhase.aggregate([.stopped, .running]), .full)
    }

    func testBuildingStatesAreWaxingAndBeatRunning() {
        XCTAssertEqual(MoonPhase.aggregate([.running, .building]), .waxing(progress: nil))
        XCTAssertEqual(MoonPhase.aggregate([.running, .reloading]), .waxing(progress: nil))
        XCTAssertEqual(MoonPhase.aggregate([.starting]), .waxing(progress: nil))
    }

    func testFailedBeatsEverything() {
        XCTAssertEqual(MoonPhase.aggregate([.running, .building, .failed, .stopped]), .blood)
    }

    func testSingleFailedIsBloodMoon() {
        XCTAssertEqual(MoonPhase.aggregate([.failed]), .blood)
    }
}
