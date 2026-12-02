import XCTest
@testable import LaunchdotUI

final class MotionPolicyTests: XCTestCase {
    func testReduceMotionOnlyEverCrossfadesOrSnaps() {
        for intent in MotionIntent.allCases {
            let treatment = MotionPolicy.treatment(for: intent, reduceMotion: true)
            XCTAssertTrue(treatment == .crossfade || treatment == .instant, "\(intent) -> \(treatment)")
        }
    }

    func testReduceMotionDropsThePulseThePressScaleAndTheGlowLoop() {
        XCTAssertEqual(MotionPolicy.treatment(for: .failurePulse, reduceMotion: true), .instant)
        XCTAssertEqual(MotionPolicy.treatment(for: .press, reduceMotion: true), .instant)
        XCTAssertEqual(MotionPolicy.treatment(for: .glowLoop, reduceMotion: true), .instant)
    }

    func testHoverUsesTheExpandSpring() {
        XCTAssertEqual(MotionPolicy.treatment(for: .expand, reduceMotion: false), .spring(.expand))
    }

    func testPhaseChangesMorphWithTheEmphasizedCurve() {
        XCTAssertEqual(MotionPolicy.treatment(for: .phaseMorph, reduceMotion: false), .curve(.phaseMorph, .emphasized))
    }

    func testGlowLoopUsesTheBrandSheetCycle() {
        XCTAssertEqual(MotionPolicy.treatment(for: .glowLoop, reduceMotion: false), .curve(.glowCycle, .glow))
    }

    func testPresentationChangesMapToIntents() {
        XCTAssertEqual(MotionIntent.presentationChange(from: .rest, to: .pill), .expand)
        XCTAssertEqual(MotionIntent.presentationChange(from: .pill, to: .rest), .collapse)
        XCTAssertEqual(MotionIntent.presentationChange(from: .pill, to: .panel), .panelOpen)
        XCTAssertEqual(MotionIntent.presentationChange(from: .rest, to: .panel), .panelOpen)
        XCTAssertEqual(MotionIntent.presentationChange(from: .panel, to: .rest), .panelClose)
    }

    func testInstantHasNoSwiftUIAnimation() {
        XCTAssertNil(MotionTreatment.instant.animation)
        XCTAssertNotNil(MotionTreatment.crossfade.animation)
        XCTAssertNotNil(MotionTreatment.spring(.expand).animation)
    }
}
