import XCTest
@testable import LaunchdotUI

final class MotionTokensTests: XCTestCase {
    func testHoverExpansionSettlesWithinTheSpecBudget() {
        XCTAssertLessThanOrEqual(MotionSpring.expand.token.settlingDuration, MotionBudget.hoverExpansion)
    }

    func testCollapseIsAsQuickAsTheExpansionBudgetAllows() {
        XCTAssertLessThanOrEqual(MotionSpring.collapse.token.settlingDuration, MotionBudget.hoverExpansion * 1.5)
    }

    func testGlowCycleMatchesTheBrandSheetKeyframes() {
        XCTAssertEqual(MotionDuration.glowCycle.seconds, 4)
        XCTAssertEqual(MotionCurve.glow.points, CurvePoints(x1: 0.42, y1: 0, x2: 0.58, y2: 1))
    }

    func testEveryDurationIsPositiveAndFinite() {
        for duration in MotionDuration.allCases {
            XCTAssertGreaterThan(duration.seconds, 0, "\(duration)")
            XCTAssertTrue(duration.seconds.isFinite, "\(duration)")
        }
    }

    func testPressIsFasterThanACrossfadeWhichIsFasterThanAPhaseChange() {
        XCTAssertLessThan(MotionDuration.press.seconds, MotionDuration.crossfade.seconds)
        XCTAssertLessThan(MotionDuration.crossfade.seconds, MotionDuration.phaseMorph.seconds)
    }

    func testEverySpringSettles() {
        for spring in MotionSpring.allCases {
            XCTAssertLessThan(spring.token.settlingDuration, 1, "\(spring)")
        }
    }
}
