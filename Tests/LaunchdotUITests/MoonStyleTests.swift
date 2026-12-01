import XCTest
@testable import LaunchdotUI

final class MoonStyleTests: XCTestCase {
    func testNewMoonHasNoLitArea() {
        let style = MoonStyle.resolve(.new)
        XCTAssertEqual(style.illumination, 0)
        XCTAssertFalse(style.pulses)
    }

    func testIndeterminateWaxingUsesDefaultCrescentAndPulses() {
        let style = MoonStyle.resolve(.waxing(progress: nil))
        XCTAssertEqual(style.illumination, MoonStyle.indeterminateIllumination)
        XCTAssertEqual(style.tone, .wax)
        XCTAssertTrue(style.pulses)
    }

    func testWaxingProgressIsClampedToVisibleRange() {
        XCTAssertEqual(MoonStyle.resolve(.waxing(progress: 0)).illumination, MoonStyle.minimumWaxing)
        XCTAssertEqual(MoonStyle.resolve(.waxing(progress: 1)).illumination, MoonStyle.maximumWaxing)
        XCTAssertEqual(MoonStyle.resolve(.waxing(progress: 0.5)).illumination, 0.5)
    }

    func testFullAndBloodAreFullyLitWithTheirTone() {
        XCTAssertEqual(MoonStyle.resolve(.full), MoonStyle(illumination: 1, tone: .moonlight, pulses: false))
        XCTAssertEqual(MoonStyle.resolve(.blood), MoonStyle(illumination: 1, tone: .eclipse, pulses: false))
    }
}
