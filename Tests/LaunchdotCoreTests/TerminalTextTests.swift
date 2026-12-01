import XCTest
@testable import LaunchdotCore

final class TerminalTextTests: XCTestCase {
    func testPlainTextIsUnchanged() {
        XCTAssertEqual(TerminalText.clean("Logs for your project"), "Logs for your project")
    }

    func testStripsColorCodes() {
        XCTAssertEqual(TerminalText.clean("\u{1B}[32m➜\u{1B}[39m  \u{1B}[1mLocal\u{1B}[22m:   \u{1B}[36mhttp://localhost:\u{1B}[1m5173\u{1B}[22m/\u{1B}[39m"), "➜  Local:   http://localhost:5173/")
    }

    func testStripsCursorAndEraseSequences() {
        XCTAssertEqual(TerminalText.clean("\u{1B}[2K\u{1B}[1Gready"), "ready")
        XCTAssertEqual(TerminalText.clean("\u{1B}[?25l\u{1B}[?25h"), "")
    }

    func testStripsOperatingSystemCommands() {
        XCTAssertEqual(TerminalText.clean("\u{1B}]0;title\u{07}text"), "text")
        XCTAssertEqual(TerminalText.clean("\u{1B}]8;;http://x\u{1B}\\link"), "link")
    }

    func testKeepsOnlyTextAfterLastCarriageReturn() {
        XCTAssertEqual(TerminalText.clean("10%\r50%\r100%"), "100%")
    }

    func testEmptyStaysEmpty() {
        XCTAssertEqual(TerminalText.clean(""), "")
    }
}
