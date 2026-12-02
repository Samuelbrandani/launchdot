import LaunchdotCore
import Observation

@MainActor
@Observable
public final class HotkeyManager {
    public private(set) var issues: [ShortcutAction: HotkeyIssue] = [:]
    @ObservationIgnored private let commands: AppCommands
    @ObservationIgnored private let registry: HotkeyRegistry

    public convenience init(model: AppModel) {
        self.init(model: model, commands: AppCommands(model: model))
    }

    public init(model: AppModel, commands: AppCommands) {
        self.commands = commands
        let registrar = CarbonHotkeyRegistrar()
        registry = HotkeyRegistry(registrar: registrar)
        registrar.onPressed = { [weak self] hotkeyID in
            self?.handle(hotkeyID: hotkeyID)
        }
        apply(model.preferences.value(for: ShortcutPreferences.bindings))
    }

    public func apply(_ bindings: [ShortcutAction: Shortcut]) {
        issues = registry.apply(bindings)
    }

    private func handle(hotkeyID: UInt32) {
        guard let action = ShortcutAction(hotkeyID: hotkeyID) else { return }
        commands.perform(action)
    }
}
