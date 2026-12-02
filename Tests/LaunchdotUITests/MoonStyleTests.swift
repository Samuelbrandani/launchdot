import XCTest
@testable import LaunchdotUI

final class MoonStyleTests: XCTestCase {
    func testNewMoonIsTheBrandSheetIdle() {
        let style = MoonStyle.resolve(.new)
        XCTAssertEqual(style.illumination, 0)
        XCTAssertEqual(style.disk, MoonDisk(fill: MoonPalette.newMoonFill, rim: MoonPalette.newMoonRim))
        XCTAssertEqual(style.craters, MoonCraters.none)
        XCTAssertFalse(style.glowsWhileActive)
    }

    func testIndeterminateWaxingIsTheBrandSheetCrescent() {
        let style = MoonStyle.resolve(.waxing(progress: nil))
        XCTAssertEqual(style.illumination, (1 - 18.0 / 34.0) / 2, accuracy: 0.0001)
        XCTAssertEqual(style.tone, .wax)
        XCTAssertEqual(style.disk, MoonDisk(fill: MoonPalette.newMoonFill, rim: nil))
        XCTAssertTrue(style.glowsWhileActive)
    }

    func testWaxingProgressIsClampedToVisibleRange() {
        XCTAssertEqual(MoonStyle.resolve(.waxing(progress: 0)).illumination, MoonStyle.minimumWaxing)
        XCTAssertEqual(MoonStyle.resolve(.waxing(progress: 1)).illumination, MoonStyle.maximumWaxing)
        XCTAssertEqual(MoonStyle.resolve(.waxing(progress: 0.5)).illumination, 0.5)
    }

    func testFullMoonIsFlatMoonlightWithTwoCraters() {
        let style = MoonStyle.resolve(.full)
        XCTAssertEqual(style.illumination, 1)
        XCTAssertEqual(style.tone, .moonlight)
        XCTAssertEqual(style.craters, .moonlight)
        XCTAssertNil(style.disk.rim)
        XCTAssertFalse(style.glowsWhileActive)
    }

    func testBloodMoonHasARimAndADarkCrater() {
        let style = MoonStyle.resolve(.blood)
        XCTAssertEqual(style.illumination, 1)
        XCTAssertEqual(style.tone, .eclipse)
        XCTAssertEqual(style.disk.rim, MoonPalette.bloodRim)
        XCTAssertEqual(style.craters, .eclipse)
    }

    func testToneColorsComeFromThePalette() {
        XCTAssertEqual(MoonTone.wax.color, Palette.wax)
        XCTAssertEqual(MoonTone.moonlight.color, Palette.moonlight)
        XCTAssertEqual(MoonTone.eclipse.color, Palette.eclipse)
    }

    func testCraterSetsCarryTheirInk() {
        XCTAssertEqual(MoonCraters.moonlight.color, MoonPalette.crater)
        XCTAssertEqual(MoonCraters.moonlight.opacity, 0.6)
        XCTAssertEqual(MoonCraters.moonlight.spots.count, 2)
        XCTAssertEqual(MoonCraters.eclipse.color, MoonPalette.bloodCrater)
        XCTAssertEqual(MoonCraters.eclipse.opacity, 0.7)
        XCTAssertEqual(MoonCraters.eclipse.spots.count, 1)
        XCTAssertTrue(MoonCraters.none.spots.isEmpty)
    }
}
