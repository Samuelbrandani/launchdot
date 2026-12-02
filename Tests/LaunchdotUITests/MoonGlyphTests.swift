import XCTest
import LaunchdotCore
@testable import LaunchdotUI

final class MoonGlyphTests: XCTestCase {
    func testNewMoonMapsToHalfMoon() {
        XCTAssertEqual(MoonGlyph(phase: .new), .halfMoon)
    }

    func testWaxingIgnoresProgress() {
        XCTAssertEqual(MoonGlyph(phase: .waxing(progress: nil)), .crescent)
        XCTAssertEqual(MoonGlyph(phase: .waxing(progress: 0.7)), .crescent)
    }

    func testFullMoonMapsToDisc() {
        XCTAssertEqual(MoonGlyph(phase: .full), .disc)
    }

    func testBloodMoonMapsToAlert() {
        XCTAssertEqual(MoonGlyph(phase: .blood), .alert)
    }

    func testOnlyAlertIsNotATemplate() {
        XCTAssertTrue(MoonGlyph.halfMoon.isTemplate)
        XCTAssertTrue(MoonGlyph.crescent.isTemplate)
        XCTAssertTrue(MoonGlyph.disc.isTemplate)
        XCTAssertFalse(MoonGlyph.alert.isTemplate)
    }

    func testFailedSessionDrivesAlertGlyph() {
        let phase = MoonPhase.aggregate([.running, .failed])
        XCTAssertEqual(MoonGlyph(phase: phase), .alert)
    }
}
