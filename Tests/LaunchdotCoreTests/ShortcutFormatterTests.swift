import XCTest
@testable import LaunchdotCore

final class ShortcutFormatterTests: XCTestCase {
    func testFormatsDefaultShortcut() {
        XCTAssertEqual(ShortcutFormatter.string(for: .defaultOpenPanel), "⌥⌘L")
    }

    func testModifierOrderIsControlOptionShiftCommand() {
        let shortcut = Shortcut(keyCode: 99, modifiers: [.command, .shift, .option, .control])
        XCTAssertEqual(ShortcutFormatter.string(for: shortcut), "⌃⌥⇧⌘F3")
    }

    func testNamedKeys() {
        XCTAssertEqual(ShortcutFormatter.string(for: Shortcut(keyCode: 49, modifiers: [.command])), "⌘Space")
        XCTAssertEqual(ShortcutFormatter.string(for: Shortcut(keyCode: 126, modifiers: [.option])), "⌥↑")
    }

    func testUnknownKeyFallsBackToCode() {
        XCTAssertEqual(ShortcutFormatter.string(for: Shortcut(keyCode: 200, modifiers: [.command])), "⌘Key 200")
    }

    func testShiftAloneIsInvalid() {
        XCTAssertFalse(Shortcut(keyCode: KeyCode.l, modifiers: [.shift]).isValidGlobalBinding)
    }

    func testCommandOptionOrControlMakesBindingValid() {
        XCTAssertTrue(Shortcut(keyCode: KeyCode.l, modifiers: [.command]).isValidGlobalBinding)
        XCTAssertTrue(Shortcut(keyCode: KeyCode.l, modifiers: [.option]).isValidGlobalBinding)
        XCTAssertTrue(Shortcut(keyCode: KeyCode.l, modifiers: [.control]).isValidGlobalBinding)
    }

    func testFunctionKeyWithoutModifiersIsValid() {
        XCTAssertTrue(Shortcut(keyCode: 111, modifiers: 0).isValidGlobalBinding)
    }

    func testPlainLetterIsInvalid() {
        XCTAssertFalse(Shortcut(keyCode: KeyCode.l, modifiers: 0).isValidGlobalBinding)
    }
}
