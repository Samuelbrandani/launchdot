import Foundation

public final class PreferencesStore: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func value<Value: Codable & Sendable>(for key: PreferenceKey<Value>) -> Value {
        guard let data = defaults.data(forKey: key.name),
              let stored = try? JSONDecoder().decode(Value.self, from: data)
        else { return key.defaultValue }
        return stored
    }

    public func set<Value: Codable & Sendable>(_ value: Value, for key: PreferenceKey<Value>) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        defaults.set(data, forKey: key.name)
    }

    public func reset<Value: Codable & Sendable>(_ key: PreferenceKey<Value>) {
        defaults.removeObject(forKey: key.name)
    }
}
