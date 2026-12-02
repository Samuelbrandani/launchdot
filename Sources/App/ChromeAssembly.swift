import AppKit
import Combine
import LaunchdotCore
import LaunchdotUI
import Observation

@MainActor
final class ChromeAssembly {
    let commands: AppCommands
    let hotkeys: HotkeyManager
    let statusItem: StatusItemController
    let settings: SettingsWindowController
    private let model: AppModel
    private let dotPanel: DotPanelController
    private var visibilityCancellable: AnyCancellable?
    private var settingsObserver: NSObjectProtocol?

    init(
        model: AppModel,
        dotPanel: DotPanelController,
        catalog: @escaping @MainActor () -> ProjectCatalog,
        environment: EnvironmentStore,
        runLast: @escaping @MainActor () async -> Void,
        scanConfigurationChanged: @escaping @MainActor () -> Void,
        updates: (any UpdateControlling)?
    ) {
        self.model = model
        self.dotPanel = dotPanel

        let commands = AppCommands(model: model)
        commands.runLastHandler = runLast
        commands.openPanelHandler = { [weak dotPanel] in
            dotPanel?.show()
            dotPanel?.setPresentation(.panel)
        }
        self.commands = commands

        let hotkeys = HotkeyManager(model: model, commands: commands)
        self.hotkeys = hotkeys
        statusItem = StatusItemController(model: model, commands: commands)
        var settingsDependencies = SettingsDependencies(
            model: model,
            commands: commands,
            hotkeys: hotkeys,
            catalog: catalog,
            environment: environment,
            scanConfigurationChanged: scanConfigurationChanged
        )
        settingsDependencies.updates = updates
        settings = SettingsWindowController(dependencies: settingsDependencies)

        commands.openSettingsHandler = { [weak self] in
            self?.settings.show()
        }
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .launchdotOpenSettings,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.settings.show() }
        }
        dotPanel.show()
        visibilityCancellable = commands.chrome.$visibility.sink { [weak self] visibility in
            self?.applyDotVisibility(visibility)
        }
        applyDotVisibility(commands.chrome.visibility)
        observePresentation()
    }

    private func applyDotVisibility(_ visibility: ChromeVisibility) {
        if visibility.showDot {
            dotPanel.show()
        } else {
            if model.presentation != .rest {
                dotPanel.setPresentation(.rest)
            }
            dotPanel.hide()
        }
    }

    private func observePresentation() {
        withObservationTracking {
            _ = model.presentation
        } onChange: { [weak self] in
            Task { @MainActor in self?.presentationChanged() }
        }
    }

    private func presentationChanged() {
        if model.presentation == .rest && !commands.chrome.visibility.showDot {
            dotPanel.hide()
        }
        observePresentation()
    }
}
