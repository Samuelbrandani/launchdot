import LaunchdotCore
import Observation

@MainActor
@Observable
public final class HotkeyManager {
    public private(set) var issues: [ShortcutAction: HotkeyIssue] = [:]
    public private(set) var isSuspended = false
    @ObservationIgnored private let commands: AppCommands
    @ObservationIgnored private let preferences: PreferencesStore
    @ObservationIgnored private let registry: HotkeyRegistry

    public convenience init(model: AppModel) {
        self.init(model: model, commands: AppCommands(model: model))
    }

    public init(model: AppModel, commands: AppCommands) {
        self.commands = commands
        preferences = model.preferences
        let registrar = CarbonHotkeyRegistrar()
        registry = HotkeyRegistry(registrar: registrar)
        registrar.onPressed = { [weak self] hotkeyID in
            self?.handle(hotkeyID: hotkeyID)
        }
        apply(preferences.value(for: ShortcutPreferences.bindings))
    }

    public func apply(_ bindings: [ShortcutAction: Shortcut]) {
        issues = registry.apply(bindings)
        if isSuspended {
            _ = registry.apply([:])
        }
    }

    public func suspend() {
        guard !isSuspended else { return }
        isSuspended = true
        _ = registry.apply([:])
    }

    public func resume() {
        guard isSuspended else { return }
        isSuspended = false
        apply(preferences.value(for: ShortcutPreferences.bindings))
    }

    private func handle(hotkeyID: UInt32) {
        guard !isSuspended, let action = ShortcutAction(hotkeyID: hotkeyID) else { return }
        commands.perform(action)
    }
}
