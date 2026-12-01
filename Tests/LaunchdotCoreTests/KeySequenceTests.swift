import XCTest
@testable import LaunchdotCore

final class KeySequenceTests: XCTestCase {
    func testPlainKeyIsLiteral() {
        XCTAssertEqual(KeySequence("r")?.bytes, [0x72])
        XCTAssertEqual(KeySequence("R")?.bytes, [0x52])
    }

    func testCaretCUsesControlByte() {
        XCTAssertEqual(KeySequence("^C")?.bytes, [0x03])
        XCTAssertEqual(KeySequence("^C")?.text, "\u{03}")
    }

    func testLowercaseControlLetter() {
        XCTAssertEqual(KeySequence("^d")?.bytes, [0x04])
    }

    func testOtherControlCharacters() {
        XCTAssertEqual(KeySequence("^[")?.bytes, [0x1B])
        XCTAssertEqual(KeySequence("^?")?.bytes, [0x7F])
        XCTAssertEqual(KeySequence("^M")?.bytes, [0x0D])
    }

    func testCaretWithoutControlMeaningStaysLiteral() {
        XCTAssertEqual(KeySequence("^")?.text, "^")
        XCTAssertEqual(KeySequence("^1")?.text, "^1")
        XCTAssertEqual(KeySequence("^ab")?.text, "^ab")
    }

    func testEmptyNotationIsNotAKey() {
        XCTAssertNil(KeySequence(""))
    }

    func testMultiCharacterNotationIsLiteral() {
        XCTAssertEqual(KeySequence("rr")?.text, "rr")
    }
}
