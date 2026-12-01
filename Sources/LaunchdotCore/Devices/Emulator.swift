public struct Emulator: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let platform: DevicePlatform

    public init(id: String, name: String, platform: DevicePlatform) {
        self.id = id
        self.name = name
        self.platform = platform
    }
}
