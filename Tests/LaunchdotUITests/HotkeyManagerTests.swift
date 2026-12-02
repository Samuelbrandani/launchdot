import XCTest
import LaunchdotCore
@testable import LaunchdotUI

@MainActor
private final class RecordingRegistrar: HotkeyRegistrar {
    var registered: [UInt32: Shortcut] = [:]

    func register(id: UInt32, shortcut: Shortcut) -> Int32 {
        registered[id] = shortcut
        return 0
    }

    func unregister(id: UInt32) {
        registered[id] = nil
    }
}

@MainActor
final class HotkeyManagerTests: XCTestCase {
    private let reload = Shortcut(keyCode: 15, modifiers: [.command, .option])
    private var openCount = 0

    private func makeManager() -> (HotkeyManager, RecordingRegistrar, PreferencesStore) {
        let preferences = PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!)
        let model = AppModel(
            sessions: SessionStore(),
            preferences: preferences,
            projects: [],
            devices: [],
            makeProvider: { FakeProvider(handles: []) }
        )
        let commands = AppCommands(model: model)
        commands.openPanelHandler = { [unowned self] in self.openCount += 1 }
        let registrar = RecordingRegistrar()
        let manager = HotkeyManager(preferences: preferences, commands: commands, registrar: registrar)
        return (manager, registrar, preferences)
    }

    func testRegistersPersistedBindingsOnInit() {
        let (_, registrar, _) = makeManager()
        XCTAssertEqual(registrar.registered, [ShortcutAction.openPanel.hotkeyID: .defaultOpenPanel])
    }

    func testSuspendUnregistersEverything() {
        let (manager, registrar, _) = makeManager()
        manager.suspend()
        XCTAssertTrue(manager.isSuspended)
        XCTAssertTrue(registrar.registered.isEmpty)
    }

    func testApplyWhileSuspendedUpdatesIssuesButRegistersNothing() {
        let (manager, registrar, _) = makeManager()
        manager.suspend()
        manager.apply([.openPanel: .defaultOpenPanel, .runLast: .defaultOpenPanel])
        XCTAssertEqual(manager.issues, [.runLast: .duplicate(of: .openPanel)])
        XCTAssertTrue(registrar.registered.isEmpty)
    }

    func testResumeReregistersPersistedBindings() {
        let (manager, registrar, preferences) = makeManager()
        manager.suspend()
        preferences.set([.openPanel: .defaultOpenPanel, .reloadActive: reload], for: ShortcutPreferences.bindings)
        manager.resume()
        XCTAssertFalse(manager.isSuspended)
        XCTAssertEqual(registrar.registered, [
            ShortcutAction.openPanel.hotkeyID: .defaultOpenPanel,
            ShortcutAction.reloadActive.hotkeyID: reload,
        ])
    }

    func testHandleDoesNothingWhileSuspended() {
        let (manager, _, _) = makeManager()
        manager.suspend()
        manager.handle(hotkeyID: ShortcutAction.openPanel.hotkeyID)
        XCTAssertEqual(openCount, 0)
        manager.resume()
        manager.handle(hotkeyID: ShortcutAction.openPanel.hotkeyID)
        XCTAssertEqual(openCount, 1)
    }
}
