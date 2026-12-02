import XCTest
import AppKit
@testable import LaunchdotUI

@MainActor
final class MoonStatusImageTests: XCTestCase {
    private func alpha(_ image: NSImage, x: Int, y: Int) throws -> CGFloat {
        let side = Int(MoonStatusImage.side)
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(rep.colorAt(x: x, y: side - 1 - y)).alphaComponent
    }

    func testImagesFitTheStatusBar() {
        XCTAssertEqual(MoonStatusImage.image(for: .halfMoon).size, NSSize(width: 18, height: 18))
    }

    func testIdleIsTheHalfMoonAloneWithNoOutline() throws {
        let image = MoonStatusImage.image(for: .halfMoon)
        XCTAssertGreaterThan(try alpha(image, x: 8, y: 9), 0.9)
        XCTAssertEqual(try alpha(image, x: 15, y: 9), 0, accuracy: 0.01)
        XCTAssertEqual(try alpha(image, x: 3, y: 9), 0, accuracy: 0.01)
    }

    func testBuildingIsTheBrandCrescentLitOnTheRight() throws {
        let image = MoonStatusImage.image(for: .crescent)
        XCTAssertGreaterThan(try alpha(image, x: 15, y: 9), 0.9)
        XCTAssertLessThan(try alpha(image, x: 6, y: 9), 0.01)
    }

    func testOnlyTheAlertIsInColor() {
        XCTAssertTrue(MoonStatusImage.image(for: .halfMoon).isTemplate)
        XCTAssertTrue(MoonStatusImage.image(for: .crescent).isTemplate)
        XCTAssertTrue(MoonStatusImage.image(for: .disc).isTemplate)
        XCTAssertFalse(MoonStatusImage.image(for: .alert).isTemplate)
    }

    func testImagesAreCachedSoPhaseChangesDoNotRedraw() {
        XCTAssertTrue(MoonStatusImage.image(for: .disc) === MoonStatusImage.image(for: .disc))
    }

    func testEveryGlyphIsDescribedForVoiceOver() {
        for glyph in [MoonGlyph.halfMoon, .crescent, .disc, .alert] {
            XCTAssertFalse(MoonStatusImage.image(for: glyph).accessibilityDescription?.isEmpty ?? true)
        }
    }
}
