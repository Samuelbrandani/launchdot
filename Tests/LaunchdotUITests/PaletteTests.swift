import XCTest
@testable import LaunchdotUI

final class PaletteTests: XCTestCase {
    func testHexValuesMatchTheVisualIdentity() {
        XCTAssertEqual(Palette.night.hex, 0x08090D)
        XCTAssertEqual(Palette.moonlight.hex, 0xECEAE4)
        XCTAssertEqual(Palette.wax.hex, 0xF2B544)
        XCTAssertEqual(Palette.eclipse.hex, 0xB8322F)
        XCTAssertEqual(Palette.muted.hex, 0x8B8E98)
    }

    func testComponentsAreNormalized() {
        XCTAssertEqual(Palette.wax.red, Double(0xF2) / 255, accuracy: 0.0001)
        XCTAssertEqual(Palette.wax.green, Double(0xB5) / 255, accuracy: 0.0001)
        XCTAssertEqual(Palette.wax.blue, Double(0x44) / 255, accuracy: 0.0001)
    }

    func testHexRoundTrip() {
        XCTAssertEqual(HexColor(hex: 0x123456).hex, 0x123456)
    }

    func testStarAndLineColorsMatchTheBrandSheet() {
        XCTAssertEqual(Palette.faint.hex, 0x5A5E6A)
        XCTAssertEqual(Palette.line.hex, 0x2A2E3A)
        XCTAssertEqual(Palette.shadow.hex, 0x000000)
    }

    func testMoonPaletteMatchesTheBrandSheet() {
        XCTAssertEqual(MoonPalette.newMoonFill.hex, 0x141722)
        XCTAssertEqual(MoonPalette.newMoonRim.hex, 0x3A3F4D)
        XCTAssertEqual(MoonPalette.crater.hex, 0xCFC9BC)
        XCTAssertEqual(MoonPalette.halo.hex, 0xE9E4D8)
        XCTAssertEqual(MoonPalette.litHighlight.hex, 0xFBF9F4)
        XCTAssertEqual(MoonPalette.litMid.hex, 0xE4DFD3)
        XCTAssertEqual(MoonPalette.litShade.hex, 0xBDB7AA)
        XCTAssertEqual(MoonPalette.bloodRim.hex, 0xE5484D)
        XCTAssertEqual(MoonPalette.bloodCrater.hex, 0x8E2523)
    }

    func testSurfacePaletteMatchesTheProductBoard() {
        XCTAssertEqual(SurfacePalette.chrome.hex, 0x161A1F)
        XCTAssertEqual(SurfacePalette.chromeBorder.hex, 0x2E343C)
        XCTAssertEqual(SurfacePalette.control.hex, 0x262C34)
        XCTAssertEqual(SurfacePalette.controlBorder.hex, 0x333A43)
        XCTAssertEqual(SurfacePalette.row.hex, 0x1F242B)
        XCTAssertEqual(SurfaceOpacity.pill, 0.96)
        XCTAssertEqual(SurfaceOpacity.panel, 0.97)
    }

    func testShadowTokensMatchTheProductBoard() {
        XCTAssertEqual(ShadowToken.pill, ShadowToken(offsetY: 12, blur: 32, opacity: 0.45))
        XCTAssertEqual(ShadowToken.panel, ShadowToken(offsetY: 24, blur: 60, opacity: 0.5))
        XCTAssertEqual(ShadowToken.pill.verticalReach, 44)
        XCTAssertEqual(ShadowToken.panel.verticalReach, 84)
    }

    func testRadiiMatchTheProductBoard() {
        XCTAssertEqual(Radius.pill, 26)
        XCTAssertEqual(Radius.panel, 18)
        XCTAssertEqual(Radius.control, 10)
        XCTAssertEqual(Radius.field, 9)
        XCTAssertEqual(Radius.primaryButton, 11)
        XCTAssertEqual(Radius.row, 10)
    }

    func testAlphaVariantsKeepTheHue() {
        let faded = Palette.eclipse.nsColor(alpha: 0.28)
        XCTAssertEqual(faded.alphaComponent, 0.28, accuracy: 0.0001)
        XCTAssertEqual(faded.redComponent, Palette.eclipse.red, accuracy: 0.0001)
    }
}
