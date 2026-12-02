import AppKit
import LaunchdotCore
import Sparkle

final class SparkleDelegate: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    private let preferences: PreferencesStore

    init(preferences: PreferencesStore) {
        self.preferences = preferences
        super.init()
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        preferences.value(for: UpdatePreferences.channel).sparkleChannels
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        guard handleShowingUpdate else { return }
        NSApp.activate()
    }
}
