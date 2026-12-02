import XCTest
@testable import LaunchdotCore

final class ShellQuotingTests: XCTestCase {
    func testPlainValueIsWrapped() {
        XCTAssertEqual(ShellQuoting.singleQuoted("myapp://home"), "'myapp://home'")
    }

    func testAmpersandSurvivesInsideQuotes() {
        XCTAssertEqual(ShellQuoting.singleQuoted("https://x.com/a?b=1&c=2"), "'https://x.com/a?b=1&c=2'")
    }

    func testEmbeddedSingleQuoteIsEscaped() {
        XCTAssertEqual(ShellQuoting.singleQuoted("a'b"), #"'a'\''b'"#)
    }

    func testCoordinateFormattingIsLocaleIndependent() {
        XCTAssertEqual(CoordinateFormatting.string(37.7749), "37.774900")
        XCTAssertEqual(CoordinateFormatting.string(-122.4194), "-122.419400")
    }
}
