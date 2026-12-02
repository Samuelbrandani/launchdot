import XCTest
@testable import LaunchdotCore

final class SessionPreferencesTests: XCTestCase {
    private func store() -> PreferencesStore {
        PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!)
    }

    func testDefaults() {
        let preferences = store()
        XCTAssertEqual(preferences.value(for: SessionPreferences.terminalApp), .terminal)
        XCTAssertEqual(preferences.value(for: SessionPreferences.enabledNotifications), Set(NotificationKind.allCases))
    }

    func testRoundTrip() {
        let preferences = store()
        preferences.set(TerminalApp.ghostty, for: SessionPreferences.terminalApp)
        preferences.set([NotificationKind.buildFailed], for: SessionPreferences.enabledNotifications)
        XCTAssertEqual(preferences.value(for: SessionPreferences.terminalApp), .ghostty)
        XCTAssertEqual(preferences.value(for: SessionPreferences.enabledNotifications), [.buildFailed])
    }
}
