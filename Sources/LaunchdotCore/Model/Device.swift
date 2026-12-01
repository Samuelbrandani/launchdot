public enum DevicePlatform: String, Codable, Sendable {
    case ios
    case android
    case web
    case macos
    case linux
    case windows
    case unknown
}

public enum DeviceKind: String, Codable, Sendable {
    case physical
    case emulator
    case simulator
    case browser
}

public struct Device: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let platform: DevicePlatform
    public let kind: DeviceKind

    public init(id: String, name: String, platform: DevicePlatform, kind: DeviceKind) {
        self.id = id
        self.name = name
        self.platform = platform
        self.kind = kind
    }
}
