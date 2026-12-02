import Combine
import LaunchdotCore

@MainActor
final class PreferenceField<Value: Codable & Sendable>: ObservableObject {
    @Published var value: Value {
        didSet { preferences.set(value, for: key) }
    }

    private let preferences: PreferencesStore
    private let key: PreferenceKey<Value>

    init(preferences: PreferencesStore, key: PreferenceKey<Value>) {
        self.preferences = preferences
        self.key = key
        value = preferences.value(for: key)
    }
}
