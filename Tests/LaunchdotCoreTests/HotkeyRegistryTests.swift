import XCTest
@testable import LaunchdotCore

@MainActor
private final class FakeRegistrar: HotkeyRegistrar {
    var registered: [UInt32: Shortcut] = [:]
    var failures: [UInt32: Int32] = [:]
    var unregisteredIDs: [UInt32] = []

    func register(id: UInt32, shortcut: Shortcut) -> Int32 {
        if let status = failures[id] { return status }
        registered[id] = shortcut
        return 0
    }

    func unregister(id: UInt32) {
        registered[id] = nil
        unregisteredIDs.append(id)
    }
}

@MainActor
final class HotkeyRegistryTests: XCTestCase {
    private let open = Shortcut.defaultOpenPanel
    private let reload = Shortcut(keyCode: 15, modifiers: [.command, .option])

    func testRegistersEachValidBinding() {
        let registrar = FakeRegistrar()
        let registry = HotkeyRegistry(registrar: registrar)
        let issues = registry.apply([.openPanel: open, .reloadActive: reload])
        XCTAssertTrue(issues.isEmpty)
        XCTAssertEqual(registrar.registered[ShortcutAction.openPanel.hotkeyID], open)
        XCTAssertEqual(registrar.registered[ShortcutAction.reloadActive.hotkeyID], reload)
    }

    func testDuplicateShortcutIsReportedAndSkipped() {
        let registrar = FakeRegistrar()
        let registry = HotkeyRegistry(registrar: registrar)
        let issues = registry.apply([.openPanel: open, .runLast: open])
        XCTAssertEqual(issues, [.runLast: .duplicate(of: .openPanel)])
        XCTAssertEqual(registrar.registered.count, 1)
        XCTAssertNotNil(registrar.registered[ShortcutAction.openPanel.hotkeyID])
    }

    func testInvalidShortcutIsReported() {
        let registrar = FakeRegistrar()
        let registry = HotkeyRegistry(registrar: registrar)
        let bare = Shortcut(keyCode: KeyCode.l, modifiers: 0)
        let issues = registry.apply([.restartActive: bare])
        XCTAssertEqual(issues, [.restartActive: .invalid])
        XCTAssertTrue(registrar.registered.isEmpty)
    }

    func testRegistrationFailureIsSurfaced() {
        let registrar = FakeRegistrar()
        registrar.failures[ShortcutAction.openPanel.hotkeyID] = HotkeyIssue.hotKeyExistsStatus
        let registry = HotkeyRegistry(registrar: registrar)
        let issues = registry.apply([.openPanel: open])
        XCTAssertEqual(issues, [.openPanel: .registrationFailed(status: HotkeyIssue.hotKeyExistsStatus)])
    }

    func testApplyReplacesPreviousRegistrations() {
        let registrar = FakeRegistrar()
        let registry = HotkeyRegistry(registrar: registrar)
        _ = registry.apply([.openPanel: open, .reloadActive: reload])
        _ = registry.apply([.openPanel: open])
        XCTAssertEqual(registrar.registered.count, 1)
        XCTAssertNil(registrar.registered[ShortcutAction.reloadActive.hotkeyID])
        XCTAssertTrue(registrar.unregisteredIDs.contains(ShortcutAction.reloadActive.hotkeyID))
    }

    func testIssueMessages() {
        XCTAssertEqual(HotkeyIssue.invalid.message, "Use at least one of ⌘, ⌥ or ⌃, or a function key.")
        XCTAssertEqual(HotkeyIssue.duplicate(of: .openPanel).message, "Already used by “Open panel”.")
        XCTAssertEqual(
            HotkeyIssue.registrationFailed(status: HotkeyIssue.hotKeyExistsStatus).message,
            "Already in use by another app or the system."
        )
        XCTAssertEqual(HotkeyIssue.registrationFailed(status: -50).message, "Could not register (error -50).")
    }
}
