public struct Target: Hashable, Codable, Sendable {
    public let name: String
    public let flavor: String?
    public let entry: String?
    public let defines: [String: String]
    public let extraArguments: [String]
    public let webPort: Int?

    public init(
        name: String,
        flavor: String? = nil,
        entry: String? = nil,
        defines: [String: String] = [:],
        extraArguments: [String] = [],
        webPort: Int? = nil
    ) {
        self.name = name
        self.flavor = flavor
        self.entry = entry
        self.defines = defines
        self.extraArguments = extraArguments
        self.webPort = webPort
    }
}
