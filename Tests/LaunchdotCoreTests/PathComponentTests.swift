import XCTest
@testable import LaunchdotCore

final class PathComponentTests: XCTestCase {
    func testPlainNameIsUnchanged() {
        XCTAssertEqual(PathComponent.sanitized("isa-atende"), "isa-atende")
    }

    func testSeparatorsAreReplaced() {
        XCTAssertEqual(PathComponent.sanitized("a/b:c"), "a_b_c")
    }

    func testLeadingDotIsReplaced() {
        XCTAssertEqual(PathComponent.sanitized(".hidden"), "_hidden")
    }

    func testEmptyNameBecomesPlaceholder() {
        XCTAssertEqual(PathComponent.sanitized("  "), "_")
    }
}
