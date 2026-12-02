import Foundation

public struct LastSelection: Codable, Hashable, Sendable {
    public let targetName: String
    public let deviceId: String

    public init(targetName: String, deviceId: String) {
        self.targetName = targetName
        self.deviceId = deviceId
    }
}

public enum CorePreferences {
    public static let scanRoots = PreferenceKey<[URL]>(name: "core.scanRoots", defaultValue: [])
    public static let extraProjects = PreferenceKey<[URL]>(name: "core.extraProjects", defaultValue: [])
    public static let scanDepth = PreferenceKey<Int>(name: "core.scanDepth", defaultValue: 4)
    public static let lastSelection = PreferenceKey<[String: LastSelection]>(name: "core.lastSelection", defaultValue: [:])
    public static let projectOverrides = PreferenceKey<ProjectOverrides>(name: "core.projectOverrides", defaultValue: .empty)
}

extension PreferencesStore {
    public func lastSelection(forProject projectID: String) -> LastSelection? {
        value(for: CorePreferences.lastSelection)[projectID]
    }

    public func setLastSelection(_ selection: LastSelection, forProject projectID: String) {
        var selections = value(for: CorePreferences.lastSelection)
        selections[projectID] = selection
        set(selections, for: CorePreferences.lastSelection)
    }
}
