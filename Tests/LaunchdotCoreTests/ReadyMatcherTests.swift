import XCTest
@testable import LaunchdotCore

final class ReadyMatcherTests: XCTestCase {
    func testMatchesLiteralPhrase() throws {
        let matcher = try ReadyMatcher(pattern: "Logs for your project will appear below")
        XCTAssertEqual(matcher.match(in: "Logs for your project will appear below. Press Ctrl+C to exit."), ReadyMatch(url: nil))
        XCTAssertNil(matcher.match(in: "Building..."))
    }

    func testCapturesFirstGroupAsUrl() throws {
        let matcher = try ReadyMatcher(pattern: "Local:\\s+(https?://\\S+)")
        XCTAssertEqual(matcher.match(in: "➜  Local:   http://localhost:5173/"), ReadyMatch(url: URL(string: "http://localhost:5173/")))
    }

    func testAlternation() throws {
        let matcher = try ReadyMatcher(pattern: "Dev server ready|Welcome to Metro")
        XCTAssertNotNil(matcher.match(in: "Welcome to Metro v0.80"))
        XCTAssertNotNil(matcher.match(in: "Dev server ready. Press Ctrl+C to exit."))
    }

    func testCapturedGroupThatIsNotAUrlStillMatches() throws {
        let matcher = try ReadyMatcher(pattern: "port (\\d+)")
        XCTAssertEqual(matcher.match(in: "listening on port 8081"), ReadyMatch(url: URL(string: "8081")))
    }

    func testInvalidPatternThrows() {
        XCTAssertThrowsError(try ReadyMatcher(pattern: "(["))
    }
}
