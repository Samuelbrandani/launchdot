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
}
