import XCTest
@testable import LaunchdotCore

final class UpdatePreferencesTests: XCTestCase {
    func testChannelDefaultsToStable() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.value(for: UpdatePreferences.channel), .stable)
    }

    func testChannelPersistsBeta() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(defaults: defaults)
        store.set(UpdateChannel.beta, for: UpdatePreferences.channel)
        XCTAssertEqual(store.value(for: UpdatePreferences.channel), .beta)
        XCTAssertEqual(UpdateChannel.allCases, [.stable, .beta])
    }
}
