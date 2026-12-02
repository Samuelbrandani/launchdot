import LaunchdotCore

@MainActor
public struct SettingsDependencies {
    public let model: AppModel
    public let commands: AppCommands
    public let hotkeys: HotkeyManager
    public let catalog: @MainActor () -> ProjectCatalog
    public let environment: EnvironmentStore
    public let scanConfigurationChanged: @MainActor () -> Void
    public var updates: (any UpdateControlling)? = nil

    public init(
        model: AppModel,
        commands: AppCommands,
        hotkeys: HotkeyManager,
        catalog: @escaping @MainActor () -> ProjectCatalog,
        environment: EnvironmentStore,
        scanConfigurationChanged: @escaping @MainActor () -> Void
    ) {
        self.model = model
        self.commands = commands
        self.hotkeys = hotkeys
        self.catalog = catalog
        self.environment = environment
        self.scanConfigurationChanged = scanConfigurationChanged
    }
}
