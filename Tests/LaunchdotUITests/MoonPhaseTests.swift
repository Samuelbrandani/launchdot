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

    func testBuildingCarriesItsProgress() {
        let phase = MoonPhase.aggregate(samples: [MoonPhaseSample(status: .building, progress: 0.4)])
        XCTAssertEqual(phase, .waxing(progress: 0.4))
    }

    func testSlowestKnownBuildWins() {
        let phase = MoonPhase.aggregate(samples: [
            MoonPhaseSample(status: .building, progress: 0.7),
            MoonPhaseSample(status: .building, progress: 0.4)
        ])
        XCTAssertEqual(phase, .waxing(progress: 0.4))
    }

    func testAnIndeterminateBuildMakesTheAggregateIndeterminate() {
        let phase = MoonPhase.aggregate(samples: [
            MoonPhaseSample(status: .building, progress: 0.4),
            MoonPhaseSample(status: .reloading, progress: nil)
        ])
        XCTAssertEqual(phase, .waxing(progress: nil))
    }

    func testProgressIsIgnoredOutsideBuilding() {
        XCTAssertEqual(MoonPhase.aggregate(samples: [MoonPhaseSample(status: .running, progress: 0.5)]), .full)
        XCTAssertEqual(MoonPhase.aggregate(samples: [MoonPhaseSample(status: .starting, progress: 0.3)]), .waxing(progress: nil))
    }

    func testFailureStillBeatsAProgressingBuild() {
        let phase = MoonPhase.aggregate(samples: [
            MoonPhaseSample(status: .building, progress: 0.6),
            MoonPhaseSample(status: .failed, progress: nil)
        ])
        XCTAssertEqual(phase, .blood)
    }
}
