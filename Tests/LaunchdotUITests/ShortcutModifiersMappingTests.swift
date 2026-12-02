import AppKit
import XCTest
import LaunchdotCore
@testable import LaunchdotUI

final class ShortcutModifiersMappingTests: XCTestCase {
    func testMapsEachEventFlag() {
        XCTAssertEqual(ShortcutModifiers(NSEvent.ModifierFlags.command), .command)
        XCTAssertEqual(ShortcutModifiers(NSEvent.ModifierFlags.shift), .shift)
        XCTAssertEqual(ShortcutModifiers(NSEvent.ModifierFlags.option), .option)
        XCTAssertEqual(ShortcutModifiers(NSEvent.ModifierFlags.control), .control)
    }

    func testIgnoresUnrelatedFlags() {
        let flags: NSEvent.ModifierFlags = [.command, .option, .capsLock, .function, .numericPad]
        XCTAssertEqual(ShortcutModifiers(flags), [.command, .option])
    }

    func testRecordedDefaultMatchesTheDefaultOpenPanelShortcut() {
        let shortcut = Shortcut(keyCode: KeyCode.l, modifiers: ShortcutModifiers([.command, .option] as NSEvent.ModifierFlags))
        XCTAssertEqual(shortcut, .defaultOpenPanel)
        XCTAssertTrue(shortcut.isValidGlobalBinding)
    }
}
