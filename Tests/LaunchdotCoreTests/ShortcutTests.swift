import Carbon.HIToolbox
import XCTest
@testable import LaunchdotCore

final class ShortcutTests: XCTestCase {
    func testModifierMasksMatchCarbon() {
        XCTAssertEqual(ShortcutModifiers.command.rawValue, UInt32(cmdKey))
        XCTAssertEqual(ShortcutModifiers.shift.rawValue, UInt32(shiftKey))
        XCTAssertEqual(ShortcutModifiers.option.rawValue, UInt32(optionKey))
        XCTAssertEqual(ShortcutModifiers.control.rawValue, UInt32(controlKey))
    }

    func testDefaultOpenPanelIsOptionCommandL() {
        let shortcut = Shortcut.defaultOpenPanel
        XCTAssertEqual(shortcut.keyCode, UInt32(kVK_ANSI_L))
        XCTAssertEqual(shortcut.modifierSet, [.command, .option])
    }

    func testDefaultBindingsOnlyAssignOpenPanel() {
        let defaults = ShortcutPreferences.bindings.defaultValue
        XCTAssertEqual(defaults, [.openPanel: .defaultOpenPanel])
        XCTAssertNil(defaults[.reloadActive])
        XCTAssertNil(defaults[.restartActive])
        XCTAssertNil(defaults[.runLast])
    }

    func testBindingsRoundTripThroughJSON() throws {
        let bindings: [ShortcutAction: Shortcut] = [
            .openPanel: .defaultOpenPanel,
            .reloadActive: Shortcut(keyCode: 15, modifiers: [.command, .shift])
        ]
        let data = try JSONEncoder().encode(bindings)
        let decoded = try JSONDecoder().decode([ShortcutAction: Shortcut].self, from: data)
        XCTAssertEqual(decoded, bindings)
    }

    func testBindingsPersistThroughPreferencesStore() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.value(for: ShortcutPreferences.bindings), [.openPanel: .defaultOpenPanel])

        let custom: [ShortcutAction: Shortcut] = [.runLast: Shortcut(keyCode: 15, modifiers: [.control, .option])]
        store.set(custom, for: ShortcutPreferences.bindings)
        XCTAssertEqual(store.value(for: ShortcutPreferences.bindings), custom)
    }

    func testHotkeyIDsAreUniqueAndReversible() {
        let ids = ShortcutAction.allCases.map(\.hotkeyID)
        XCTAssertEqual(Set(ids).count, ShortcutAction.allCases.count)
        for action in ShortcutAction.allCases {
            XCTAssertEqual(ShortcutAction(hotkeyID: action.hotkeyID), action)
        }
        XCTAssertNil(ShortcutAction(hotkeyID: 999))
    }
}
