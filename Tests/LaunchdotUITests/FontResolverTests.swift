import XCTest
@testable import LaunchdotUI

final class FontResolverTests: XCTestCase {
    func testUsesBundledFamilyWhenInstalled() {
        let resolution = FontResolver.resolve(.display, installedFamilies: ["Space Grotesk", "Inter"])
        XCTAssertEqual(resolution, .bundled(family: "Space Grotesk"))
    }

    func testFallsBackToStandardSystemFont() {
        XCTAssertEqual(FontResolver.resolve(.interface, installedFamilies: []), .system(.standard))
        XCTAssertEqual(FontResolver.resolve(.display, installedFamilies: ["Inter"]), .system(.standard))
    }

    func testMonoFallsBackToMonospacedSystemFont() {
        XCTAssertEqual(FontResolver.resolve(.mono, installedFamilies: ["Inter"]), .system(.monospaced))
    }
}
