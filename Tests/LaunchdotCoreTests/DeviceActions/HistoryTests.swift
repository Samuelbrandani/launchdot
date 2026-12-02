import XCTest
@testable import LaunchdotCore

final class HistoryTests: XCTestCase {
    private func makeStore() -> (DeviceHistoryStore, PreferencesStore) {
        let suite = "launchdot.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let preferences = PreferencesStore(defaults: defaults)
        return (DeviceHistoryStore(preferences: preferences), preferences)
    }

    func testDeepLinksAreMostRecentFirstWithoutDuplicates() {
        var history = ProjectActionHistory.empty
        history.record(deepLink: URL(string: "app://a")!)
        history.record(deepLink: URL(string: "app://b")!)
        history.record(deepLink: URL(string: "app://a")!)
        XCTAssertEqual(history.deepLinks.map(\.absoluteString), ["app://a", "app://b"])
    }

    func testHistoryIsCapped() {
        var history = ProjectActionHistory.empty
        for index in 0..<(ProjectActionHistory.limit + 5) {
            history.record(deepLink: URL(string: "app://item\(index)")!)
        }
        XCTAssertEqual(history.deepLinks.count, ProjectActionHistory.limit)
        XCTAssertEqual(history.deepLinks.first?.absoluteString, "app://item24")
    }

    func testLocationsAreDeduplicatedByCoordinates() throws {
        var history = ProjectActionHistory.empty
        let sampa = try XCTUnwrap(SavedLocation(latitudeText: "-23.5505", longitudeText: "-46.6333"))
        let sf = try XCTUnwrap(SavedLocation(latitudeText: "37.7749", longitudeText: "-122.4194"))
        history.record(location: sampa)
        history.record(location: sf)
        history.record(location: sampa)
        XCTAssertEqual(history.locations, [sampa, sf])
    }

    func testLocationParsing() {
        XCTAssertEqual(SavedLocation(latitudeText: " 37,7749 ", longitudeText: "-122.4194")?.latitude, 37.7749)
        XCTAssertNil(SavedLocation(latitudeText: "91", longitudeText: "0"))
        XCTAssertNil(SavedLocation(latitudeText: "0", longitudeText: "181"))
        XCTAssertNil(SavedLocation(latitudeText: "abc", longitudeText: "0"))
        XCTAssertNil(SavedLocation(latitudeText: "nan", longitudeText: "0"))
        XCTAssertNil(SavedLocation(latitudeText: "", longitudeText: ""))
    }

    func testLocationDisplayText() throws {
        let location = try XCTUnwrap(SavedLocation(latitudeText: "-23.5505", longitudeText: "-46.6333"))
        XCTAssertEqual(location.displayText, "-23.550500, -46.633300")
    }

    func testDeepLinkParsing() {
        XCTAssertEqual(DeepLinkInput.parse("  isaatende://agenda/42 ")?.absoluteString, "isaatende://agenda/42")
        XCTAssertEqual(DeepLinkInput.parse("https://isa.example/a?b=1")?.scheme, "https")
        XCTAssertNil(DeepLinkInput.parse(""))
        XCTAssertNil(DeepLinkInput.parse("agenda"))
    }

    func testStoreKeepsHistoryPerProject() {
        let (store, _) = makeStore()
        store.recordDeepLink(URL(string: "app://one")!, projectID: "/work/a")
        store.recordDeepLink(URL(string: "app://two")!, projectID: "/work/b")
        XCTAssertEqual(store.history(for: "/work/a").deepLinks.map(\.absoluteString), ["app://one"])
        XCTAssertEqual(store.history(for: "/work/b").deepLinks.map(\.absoluteString), ["app://two"])
        XCTAssertEqual(store.history(for: "/work/c"), .empty)
    }

    func testStoreUsesTheGlobalBucketWithoutAProject() {
        let (store, _) = makeStore()
        store.recordDeepLink(URL(string: "app://global")!, projectID: nil)
        XCTAssertEqual(store.history(for: nil).deepLinks.map(\.absoluteString), ["app://global"])
        XCTAssertEqual(store.history(for: DeviceHistoryStore.globalKey).deepLinks.count, 1)
    }

    func testStorePersistsAcrossInstances() throws {
        let (store, preferences) = makeStore()
        let location = try XCTUnwrap(SavedLocation(latitudeText: "10", longitudeText: "20"))
        store.recordLocation(location, projectID: "/work/a")
        let reopened = DeviceHistoryStore(preferences: preferences)
        XCTAssertEqual(reopened.history(for: "/work/a").locations, [location])
    }

    func testOutputDirectoryDefaultsToTheDesktop() {
        let (_, preferences) = makeStore()
        let directory = preferences.value(for: DevicePreferences.outputDirectory)
        XCTAssertEqual(directory.lastPathComponent, "Desktop")
        let chosen = URL(fileURLWithPath: "/Users/dev/Captures", isDirectory: true)
        preferences.set(chosen, for: DevicePreferences.outputDirectory)
        XCTAssertEqual(preferences.value(for: DevicePreferences.outputDirectory), chosen)
    }
}
