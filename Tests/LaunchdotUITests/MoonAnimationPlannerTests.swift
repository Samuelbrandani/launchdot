import XCTest
@testable import LaunchdotUI

final class MoonAnimationPlannerTests: XCTestCase {
    private func render(
        _ phase: MoonPhase,
        edge: ScreenEdge = .right,
        visible: Bool = true,
        highlighted: Bool = false,
        reduce: Bool = false
    ) -> MoonRender {
        MoonRender(phase: phase, motion: MoonMotionContext(edge: edge, isVisible: visible, isHighlighted: highlighted, reduceMotion: reduce))
    }

    func testFirstRenderSnaps() {
        let plan = MoonAnimationPlanner.plan(from: nil, to: render(.full))
        XCTAssertEqual(plan.lit, .instant)
        XCTAssertEqual(plan.craters, .instant)
        XCTAssertNil(plan.pulse)
    }

    func testIdleNeverRepeats() {
        for edge in [ScreenEdge.left, .right] {
            for highlighted in [false, true] {
                for reduce in [false, true] {
                    for visible in [false, true] {
                        let idle = render(.new, edge: edge, visible: visible, highlighted: highlighted, reduce: reduce)
                        XCTAssertFalse(MoonAnimationPlanner.plan(from: nil, to: idle).repeats)
                        XCTAssertFalse(MoonAnimationPlanner.plan(from: render(.waxing(progress: nil)), to: idle).repeats)
                        XCTAssertFalse(MoonAnimationPlanner.plan(from: render(.full), to: idle).repeats)
                    }
                }
            }
        }
    }

    func testIdleWithoutHoverHasNoGlow() {
        XCTAssertEqual(MoonAnimationPlanner.plan(from: render(.full), to: render(.new)).glow, .off)
    }

    func testBuildingOnAVisibleDisplayBreathes() {
        let plan = MoonAnimationPlanner.plan(from: render(.new), to: render(.waxing(progress: nil)))
        XCTAssertEqual(plan.lit, .curve(.phaseMorph, .emphasized))
        XCTAssertEqual(plan.glow, .breathing)
        XCTAssertTrue(plan.repeats)
    }

    func testBuildingOnAHiddenDisplayStaysStill() {
        let plan = MoonAnimationPlanner.plan(from: render(.new, visible: false), to: render(.waxing(progress: nil), visible: false))
        XCTAssertEqual(plan.glow, .off)
        XCTAssertFalse(plan.repeats)
    }

    func testProgressAdvanceUsesTheProgressStep() {
        let plan = MoonAnimationPlanner.plan(from: render(.waxing(progress: 0.4)), to: render(.waxing(progress: 0.6)))
        XCTAssertEqual(plan.lit, .curve(.progressStep, .standard))
    }

    func testFailurePulsesOnceOnEntry() {
        let entering = MoonAnimationPlanner.plan(from: render(.full), to: render(.blood))
        XCTAssertEqual(entering.pulse, .curve(.failurePulse, .emphasized))
        XCTAssertFalse(entering.repeats)
        XCTAssertNil(MoonAnimationPlanner.plan(from: render(.blood), to: render(.blood, highlighted: true)).pulse)
    }

    func testFailureOnAHiddenDisplayDoesNotPulse() {
        XCTAssertNil(MoonAnimationPlanner.plan(from: render(.full, visible: false), to: render(.blood, visible: false)).pulse)
    }

    func testFullMoonFadesItsCratersIn() {
        let plan = MoonAnimationPlanner.plan(from: render(.waxing(progress: nil)), to: render(.full))
        XCTAssertEqual(plan.craters, .curve(.craterFade, .standard))
    }

    func testEdgeChangeSnaps() {
        let plan = MoonAnimationPlanner.plan(from: render(.waxing(progress: nil), edge: .left), to: render(.full, edge: .right))
        XCTAssertEqual(plan.lit, .instant)
    }

    func testReduceMotionCrossfadesAndHoldsAStillGlow() {
        let building = MoonAnimationPlanner.plan(from: render(.new, reduce: true), to: render(.waxing(progress: nil), reduce: true))
        XCTAssertEqual(building.lit, .crossfade)
        XCTAssertEqual(building.glow, .steady)
        XCTAssertFalse(building.repeats)
        XCTAssertNil(MoonAnimationPlanner.plan(from: render(.full, reduce: true), to: render(.blood, reduce: true)).pulse)
    }

    func testHoverLightsAStillGlow() {
        let plan = MoonAnimationPlanner.plan(from: render(.full), to: render(.full, highlighted: true))
        XCTAssertEqual(plan.glow, .steady)
        XCTAssertEqual(plan.glowFade, .curve(.glowFade, .standard))
        XCTAssertEqual(plan.lit, .instant)
    }
}
