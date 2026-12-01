import XCTest
@testable import LaunchdotCore

final class PreferencesStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults = UserDefaults.standard

    override func setUp() {
        super.setUp()
        suiteName = "launchdot-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName) ?? .standard
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private enum Mode: String, Codable, Sendable {
        case compact
        case wide
    }

    func testReturnsDefaultWhenNothingStored() {
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.value(for: PreferenceKey(name: "t.depth", defaultValue: 4)), 4)
        XCTAssertEqual(store.value(for: PreferenceKey("t.flag", default: true)), true)
    }

    func testRoundTripsScalarsAndStructures() {
        let store = PreferencesStore(defaults: defaults)
        let number = PreferenceKey(name: "t.number", defaultValue: 0)
        let text = PreferenceKey(name: "t.text", defaultValue: "")
        let flag = PreferenceKey(name: "t.flag", defaultValue: false)
        let modes = PreferenceKey<Set<Mode>>(name: "t.modes", defaultValue: [])
        let byMode = PreferenceKey<[Mode: Int]>(name: "t.byMode", defaultValue: [:])

        store.set(7, for: number)
        store.set("hello", for: text)
        store.set(true, for: flag)
        store.set([Mode.wide], for: modes)
        store.set([Mode.compact: 1, Mode.wide: 2], for: byMode)

        XCTAssertEqual(store.value(for: number), 7)
        XCTAssertEqual(store.value(for: text), "hello")
        XCTAssertTrue(store.value(for: flag))
        XCTAssertEqual(store.value(for: modes), [.wide])
        XCTAssertEqual(store.value(for: byMode), [.compact: 1, .wide: 2])
    }

    func testValuesSurviveANewStoreOnTheSameDefaults() {
        let key = PreferenceKey(name: "t.persist", defaultValue: 0)
        PreferencesStore(defaults: defaults).set(42, for: key)
        XCTAssertEqual(PreferencesStore(defaults: defaults).value(for: key), 42)
    }

    func testUndecodableStoredDataFallsBackToDefault() {
        defaults.set(Data("not json".utf8), forKey: "t.broken")
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.value(for: PreferenceKey(name: "t.broken", defaultValue: 9)), 9)
    }

    func testStoredValueOfAnotherTypeFallsBackToDefault() {
        let store = PreferencesStore(defaults: defaults)
        store.set("text", for: PreferenceKey(name: "t.shared", defaultValue: ""))
        XCTAssertEqual(store.value(for: PreferenceKey(name: "t.shared", defaultValue: 5)), 5)
    }

    func testResetRestoresDefault() {
        let store = PreferencesStore(defaults: defaults)
        let key = PreferenceKey(name: "t.reset", defaultValue: 1)
        store.set(2, for: key)
        store.reset(key)
        XCTAssertEqual(store.value(for: key), 1)
    }

    func testCorePreferenceDefaults() {
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.value(for: CorePreferences.scanRoots), [])
        XCTAssertEqual(store.value(for: CorePreferences.extraProjects), [])
        XCTAssertEqual(store.value(for: CorePreferences.scanDepth), 4)
        XCTAssertEqual(store.value(for: CorePreferences.lastSelection), [:])
    }

    func testScanRootsRoundTripAsURLs() {
        let store = PreferencesStore(defaults: defaults)
        let roots = [URL(fileURLWithPath: "/Users/dev/workspace"), URL(fileURLWithPath: "/Volumes/Work")]
        store.set(roots, for: CorePreferences.scanRoots)
        XCTAssertEqual(store.value(for: CorePreferences.scanRoots), roots)
    }

    func testLastSelectionPerProject() {
        let store = PreferencesStore(defaults: defaults)
        XCTAssertNil(store.lastSelection(forProject: "/p/a"))

        store.setLastSelection(LastSelection(targetName: "dev", deviceId: "ABC"), forProject: "/p/a")
        store.setLastSelection(LastSelection(targetName: "prod", deviceId: "XYZ"), forProject: "/p/b")
        store.setLastSelection(LastSelection(targetName: "stage", deviceId: "ABC"), forProject: "/p/a")

        XCTAssertEqual(store.lastSelection(forProject: "/p/a"), LastSelection(targetName: "stage", deviceId: "ABC"))
        XCTAssertEqual(store.lastSelection(forProject: "/p/b"), LastSelection(targetName: "prod", deviceId: "XYZ"))
    }
}
