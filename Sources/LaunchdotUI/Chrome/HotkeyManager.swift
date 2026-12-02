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

    public convenience init(model: AppModel, commands: AppCommands) {
        let registrar = CarbonHotkeyRegistrar()
        self.init(preferences: model.preferences, commands: commands, registrar: registrar)
        registrar.onPressed = { [weak self] hotkeyID in
            self?.handle(hotkeyID: hotkeyID)
        }
    }

    init(preferences: PreferencesStore, commands: AppCommands, registrar: any HotkeyRegistrar) {
        self.commands = commands
        self.preferences = preferences
        registry = HotkeyRegistry(registrar: registrar)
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

    func handle(hotkeyID: UInt32) {
        guard !isSuspended, let action = ShortcutAction(hotkeyID: hotkeyID) else { return }
        commands.perform(action)
    }
}
