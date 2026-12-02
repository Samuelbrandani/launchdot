import Foundation

public struct ChromeVisibility: Equatable, Sendable {
    public let showDot: Bool
    public let showStatusItem: Bool

    public init(showDot: Bool, showStatusItem: Bool) {
        let bothOff = !showDot && !showStatusItem
        self.showDot = bothOff ? true : showDot
        self.showStatusItem = showStatusItem
    }

    public var canToggleDot: Bool {
        showDot ? showStatusItem : true
    }

    public var canToggleStatusItem: Bool {
        showStatusItem ? showDot : true
    }

    public func settingShowDot(_ value: Bool) -> ChromeVisibility? {
        guard value || showStatusItem else { return nil }
        return ChromeVisibility(showDot: value, showStatusItem: showStatusItem)
    }

    public func settingShowStatusItem(_ value: Bool) -> ChromeVisibility? {
        guard value || showDot else { return nil }
        return ChromeVisibility(showDot: showDot, showStatusItem: value)
    }
}

private enum ChromePreferenceName: String {
    case showDot = "chrome.showDot"
    case showStatusItem = "chrome.showStatusItem"
}

public enum ChromePreferences {
    public static let showDot = PreferenceKey<Bool>(name: ChromePreferenceName.showDot.rawValue, defaultValue: true)
    public static let showStatusItem = PreferenceKey<Bool>(name: ChromePreferenceName.showStatusItem.rawValue, defaultValue: false)

    public static func read(from store: PreferencesStore) -> ChromeVisibility {
        ChromeVisibility(
            showDot: store.value(for: showDot),
            showStatusItem: store.value(for: showStatusItem)
        )
    }

    public static func write(_ visibility: ChromeVisibility, to store: PreferencesStore) {
        store.set(visibility.showDot, for: showDot)
        store.set(visibility.showStatusItem, for: showStatusItem)
    }
}
