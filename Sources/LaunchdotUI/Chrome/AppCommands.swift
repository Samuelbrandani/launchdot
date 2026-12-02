import Foundation
import LaunchdotCore

@MainActor
public final class AppCommands {
    public let model: AppModel
    public let chrome: ChromeSettings
    public var openPanelHandler: @MainActor () -> Void
    public var runLastHandler: (@MainActor () async -> Void)?
    public var openSettingsHandler: (@MainActor () -> Void)?

    public init(model: AppModel) {
        self.model = model
        chrome = ChromeSettings(preferences: model.preferences)
        openPanelHandler = { [unowned model] in
            model.handle(.openRequested)
        }
    }

    public var activeSession: RunSession? {
        model.activeSession
    }

    public var canRunLast: Bool {
        runLastHandler != nil && (model.lastRun != nil || model.resolvedChoice != nil)
    }

    public var canReloadActive: Bool {
        activeSession?.status.canReload == true
    }

    public func perform(_ action: ShortcutAction) {
        switch action {
        case .openPanel: openPanel()
        case .reloadActive: reloadActive()
        case .restartActive: restartActive()
        case .runLast: runLast()
        }
    }

    public func openPanel() {
        openPanelHandler()
    }

    public func reloadActive() {
        guard canReloadActive else { return }
        let model = model
        Task { await model.reloadActive() }
    }

    public func restartActive() {
        guard canReloadActive else { return }
        let model = model
        Task { await model.restartActive() }
    }

    public func runLast() {
        guard canRunLast, let handler = runLastHandler else { return }
        Task { await handler() }
    }

    public func openSettings() {
        openSettingsHandler?()
    }
}
