import Foundation

public enum DevicePreferences {
    public static let outputDirectory = PreferenceKey<URL>(
        name: "devices.outputDirectory",
        defaultValue: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    )

    public static let history = PreferenceKey<[String: ProjectActionHistory]>(
        name: "devices.history",
        defaultValue: [:]
    )
}

public final class DeviceHistoryStore: @unchecked Sendable {
    public static let globalKey = "global"

    private let preferences: PreferencesStore
    private let lock = NSLock()

    public init(preferences: PreferencesStore) {
        self.preferences = preferences
    }

    public func history(for projectID: String?) -> ProjectActionHistory {
        lock.withLock {
            preferences.value(for: DevicePreferences.history)[Self.key(for: projectID)] ?? .empty
        }
    }

    public func recordDeepLink(_ url: URL, projectID: String?) {
        update(projectID) { $0.record(deepLink: url) }
    }

    public func recordLocation(_ location: SavedLocation, projectID: String?) {
        update(projectID) { $0.record(location: location) }
    }

    private func update(_ projectID: String?, _ change: (inout ProjectActionHistory) -> Void) {
        let key = Self.key(for: projectID)
        lock.withLock {
            var all = preferences.value(for: DevicePreferences.history)
            var entry = all[key] ?? .empty
            change(&entry)
            all[key] = entry
            preferences.set(all, for: DevicePreferences.history)
        }
    }

    private static func key(for projectID: String?) -> String {
        projectID ?? globalKey
    }
}
