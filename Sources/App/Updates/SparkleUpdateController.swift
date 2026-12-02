import AppKit
import LaunchdotCore
import LaunchdotUI
import Observation
import Sparkle

private enum SparkleInfoKey: String {
    case publicEDKey = "SUPublicEDKey"
}

@MainActor
@Observable
public final class SparkleUpdateController: UpdateControlling {
    public private(set) var canCheckForUpdates: Bool

    @ObservationIgnored private let delegate: SparkleDelegate
    @ObservationIgnored private let standardController: SPUStandardUpdaterController
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?

    public init(preferences: PreferencesStore) {
        let delegate = SparkleDelegate(preferences: preferences)
        let controller = SPUStandardUpdaterController(
            startingUpdater: Self.hasPublicKey(in: .main),
            updaterDelegate: delegate,
            userDriverDelegate: delegate
        )
        self.delegate = delegate
        self.standardController = controller
        self.canCheckForUpdates = controller.updater.canCheckForUpdates
        canCheckObservation = controller.updater.observe(\.canCheckForUpdates) { [weak self] updater, _ in
            let value = updater.canCheckForUpdates
            Task { @MainActor in
                self?.canCheckForUpdates = value
            }
        }
    }

    public var automaticallyChecksForUpdates: Bool {
        get { standardController.updater.automaticallyChecksForUpdates }
        set { standardController.updater.automaticallyChecksForUpdates = newValue }
    }

    public func checkForUpdates() {
        standardController.checkForUpdates(nil)
    }

    static func hasPublicKey(in bundle: Bundle) -> Bool {
        let value = bundle.object(forInfoDictionaryKey: SparkleInfoKey.publicEDKey.rawValue) as? String
        return !(value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
