import XCTest
import QuartzCore
@testable import LaunchdotUI

@MainActor
final class MoonLayerMotionTests: XCTestCase {
    private func makeLayer() -> MoonLayer {
        let layer = MoonLayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 30, height: 30)
        layer.layoutIfNeeded()
        return layer
    }

    private func render(_ phase: MoonPhase, visible: Bool = true, highlighted: Bool = false, reduce: Bool = false) -> MoonRender {
        MoonRender(phase: phase, motion: MoonMotionContext(edge: .right, isVisible: visible, isHighlighted: highlighted, reduceMotion: reduce))
    }

    func testIdleMoonSchedulesNothingThatRepeats() {
        let layer = makeLayer()
        layer.render(render(.new))
        XCTAssertFalse(layer.hasRepeatingAnimation)
        layer.render(render(.waxing(progress: nil)))
        layer.render(render(.new))
        XCTAssertFalse(layer.hasRepeatingAnimation)
        layer.render(render(.new, highlighted: true))
        XCTAssertFalse(layer.hasRepeatingAnimation)
    }

    func testBuildingOnAVisibleDisplayBreathes() {
        let layer = makeLayer()
        layer.render(render(.new))
        layer.render(render(.waxing(progress: 0.4)))
        XCTAssertTrue(layer.hasRepeatingAnimation)
        XCTAssertTrue(layer.scheduledAnimations.contains(.glowBreath))
        XCTAssertTrue(layer.scheduledAnimations.contains(.litPath))
    }

    func testBuildingOnAHiddenDisplayDoesNotBreathe() {
        let layer = makeLayer()
        layer.render(render(.new, visible: false))
        layer.render(render(.waxing(progress: nil), visible: false))
        XCTAssertFalse(layer.hasRepeatingAnimation)
    }

    func testFinishingABuildStopsTheBreath() {
        let layer = makeLayer()
        layer.render(render(.new))
        layer.render(render(.waxing(progress: nil)))
        layer.render(render(.full))
        XCTAssertFalse(layer.hasRepeatingAnimation)
        XCTAssertTrue(layer.scheduledAnimations.contains(.craterOpacity))
    }

    func testFailurePulseIsFinite() {
        let layer = makeLayer()
        layer.render(render(.full))
        layer.render(render(.blood))
        XCTAssertTrue(layer.scheduledAnimations.contains(.failureScale))
        XCTAssertTrue(layer.scheduledAnimations.contains(.failureFlash))
        XCTAssertFalse(layer.hasRepeatingAnimation)
    }

    func testReduceMotionNeverRepeatsOrPulses() {
        let layer = makeLayer()
        layer.render(render(.new, reduce: true))
        layer.render(render(.waxing(progress: nil), reduce: true))
        XCTAssertFalse(layer.hasRepeatingAnimation)
        layer.render(render(.blood, reduce: true))
        XCTAssertFalse(layer.scheduledAnimations.contains(.failureScale))
    }

    func testRepeatingTheSameRenderKeepsAnInFlightMorph() {
        let layer = makeLayer()
        layer.render(render(.new))
        layer.render(render(.full))
        layer.render(render(.full))
        XCTAssertTrue(layer.scheduledAnimations.contains(.litPath))
    }

    func testGlowFollowsTheBrandSheet() {
        XCTAssertEqual(MoonGlow.restingOpacity, 0.55)
        XCTAssertEqual(MoonGlow.peakOpacity, 0.85)
        XCTAssertEqual(MoonGlow.peakAlpha, 0.18)
        XCTAssertEqual(MoonGlow.tint(for: .moonlight), MoonPalette.halo)
        XCTAssertEqual(MoonGlow.tint(for: .wax), Palette.wax)
        XCTAssertEqual(MoonGlow.tint(for: .eclipse), Palette.eclipse)
    }
}
