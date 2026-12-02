import XCTest
@testable import LaunchdotCore

final class ChromePreferencesTests: XCTestCase {
    private func makeStore() throws -> (PreferencesStore, () -> Void) {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return (PreferencesStore(defaults: defaults), { defaults.removePersistentDomain(forName: suite) })
    }

    func testDefaultsShowDotOnly() throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        XCTAssertEqual(ChromePreferences.read(from: store), ChromeVisibility(showDot: true, showStatusItem: false))
    }

    func testBothDisabledNormalizesToDotVisible() {
        let visibility = ChromeVisibility(showDot: false, showStatusItem: false)
        XCTAssertTrue(visibility.showDot)
        XCTAssertFalse(visibility.showStatusItem)
    }

    func testCannotHideDotWhenStatusItemHidden() {
        let visibility = ChromeVisibility(showDot: true, showStatusItem: false)
        XCTAssertNil(visibility.settingShowDot(false))
        XCTAssertFalse(visibility.canToggleDot)
    }

    func testCannotHideStatusItemWhenDotHidden() {
        let visibility = ChromeVisibility(showDot: false, showStatusItem: true)
        XCTAssertNil(visibility.settingShowStatusItem(false))
        XCTAssertFalse(visibility.canToggleStatusItem)
    }

    func testCanHideDotWhenStatusItemVisible() {
        let visibility = ChromeVisibility(showDot: true, showStatusItem: true)
        XCTAssertEqual(visibility.settingShowDot(false), ChromeVisibility(showDot: false, showStatusItem: true))
        XCTAssertEqual(visibility.settingShowStatusItem(false), ChromeVisibility(showDot: true, showStatusItem: false))
        XCTAssertTrue(visibility.canToggleDot)
        XCTAssertTrue(visibility.canToggleStatusItem)
    }

    func testWriteThenReadRoundTrips() throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let visibility = ChromeVisibility(showDot: false, showStatusItem: true)
        ChromePreferences.write(visibility, to: store)
        XCTAssertEqual(ChromePreferences.read(from: store), visibility)
    }

    func testPersistedInvalidStateIsRepairedOnRead() throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        store.set(false, for: ChromePreferences.showDot)
        store.set(false, for: ChromePreferences.showStatusItem)
        XCTAssertEqual(ChromePreferences.read(from: store), ChromeVisibility(showDot: true, showStatusItem: false))
    }
}
