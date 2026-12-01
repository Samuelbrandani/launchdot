public struct PreferenceKey<Value: Codable & Sendable>: Sendable {
    public let name: String
    public let defaultValue: Value

    public init(name: String, defaultValue: Value) {
        self.name = name
        self.defaultValue = defaultValue
    }

    public init(_ name: String, default defaultValue: Value) {
        self.init(name: name, defaultValue: defaultValue)
    }
}
