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
    public let state: DeviceState

    public init(id: String, name: String, platform: DevicePlatform, kind: DeviceKind, state: DeviceState = .booted) {
        self.id = id
        self.name = name
        self.platform = platform
        self.kind = kind
        self.state = state
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, platform, kind, state
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        platform = try container.decode(DevicePlatform.self, forKey: .platform)
        kind = try container.decode(DeviceKind.self, forKey: .kind)
        state = try container.decodeIfPresent(DeviceState.self, forKey: .state) ?? .booted
    }
}
