import Combine
import LaunchdotCore

@MainActor
public final class ChromeSettings: ObservableObject {
    @Published public private(set) var visibility: ChromeVisibility
    private let preferences: PreferencesStore

    public init(preferences: PreferencesStore) {
        self.preferences = preferences
        visibility = ChromePreferences.read(from: preferences)
    }

    @discardableResult
    public func setShowDot(_ value: Bool) -> Bool {
        guard let next = visibility.settingShowDot(value) else { return false }
        commit(next)
        return true
    }

    @discardableResult
    public func setShowStatusItem(_ value: Bool) -> Bool {
        guard let next = visibility.settingShowStatusItem(value) else { return false }
        commit(next)
        return true
    }

    public func toggleDot() {
        setShowDot(!visibility.showDot)
    }

    private func commit(_ next: ChromeVisibility) {
        guard next != visibility else { return }
        visibility = next
        ChromePreferences.write(next, to: preferences)
    }
}
