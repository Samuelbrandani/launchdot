import Foundation

public enum UpdateChannel: String, Codable, CaseIterable, Sendable {
    case stable
    case beta
}

private enum UpdatePreferenceName: String {
    case channel = "updates.channel"
}

public enum UpdatePreferences {
    public static let channel = PreferenceKey<UpdateChannel>(
        name: UpdatePreferenceName.channel.rawValue,
        defaultValue: .stable
    )
}
