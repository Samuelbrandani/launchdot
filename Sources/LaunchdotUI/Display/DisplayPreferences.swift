import LaunchdotCore

enum DotPreferenceName: String {
    case displayPlacement = "launchdot.display.placement"
    case displayPositions = "launchdot.display.positions"
    case displayPlacementInitialized = "launchdot.display.placementInitialized"
    case displayNames = "launchdot.display.names"
    case lastProjectID = "launchdot.run.lastProjectID"
}

public enum DisplayPreferences {
    public static let placement = PreferenceKey<DisplayPlacement>(
        name: DotPreferenceName.displayPlacement.rawValue,
        defaultValue: .main
    )
    public static let positions = PreferenceKey<[String: DotPosition]>(
        name: DotPreferenceName.displayPositions.rawValue,
        defaultValue: [:]
    )
    public static let placementInitialized = PreferenceKey<Bool>(
        name: DotPreferenceName.displayPlacementInitialized.rawValue,
        defaultValue: false
    )
    public static let displayNames = PreferenceKey<[String: String]>(
        name: DotPreferenceName.displayNames.rawValue,
        defaultValue: [:]
    )
}

public enum DotPreferences {
    public static let lastProjectID = PreferenceKey<String?>(
        name: DotPreferenceName.lastProjectID.rawValue,
        defaultValue: nil
    )
}
