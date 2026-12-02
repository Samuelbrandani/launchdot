import AppKit
import Combine
import LaunchdotCore
import Observation

@MainActor
public final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let commands: AppCommands
    private var statusItem: NSStatusItem?
    private var renderedGlyph: MoonGlyph?
    private var isTracking = false
    private var cancellable: AnyCancellable?

    private let runLastItem = NSMenuItem()
    private let reloadItem = NSMenuItem()
    private let toggleDotItem = NSMenuItem()

    public convenience init(model: AppModel) {
        self.init(model: model, commands: AppCommands(model: model))
    }

    public init(model: AppModel, commands: AppCommands) {
        self.model = model
        self.commands = commands
        super.init()
        apply(commands.chrome.visibility)
        cancellable = commands.chrome.$visibility.sink { [weak self] visibility in
            self?.apply(visibility)
        }
    }

    private func apply(_ visibility: ChromeVisibility) {
        if visibility.showStatusItem {
            installIfNeeded()
        } else {
            remove()
        }
    }

    private func installIfNeeded() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = makeMenu()
        statusItem = item
        renderedGlyph = nil
        isTracking = true
        trackPhase()
    }

    private func remove() {
        isTracking = false
        guard let item = statusItem else { return }
        NSStatusBar.system.removeStatusItem(item)
        statusItem = nil
        renderedGlyph = nil
    }

    private func trackPhase() {
        guard isTracking else { return }
        let phase = withObservationTracking {
            model.moonPhase
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackPhase() }
        }
        render(phase)
    }

    private func render(_ phase: MoonPhase) {
        let glyph = MoonGlyph(phase: phase)
        guard glyph != renderedGlyph else { return }
        renderedGlyph = glyph
        statusItem?.button?.image = MoonStatusImage.image(for: glyph)
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        menu.addItem(configure(NSMenuItem(), title: "Open Panel", action: #selector(openPanel)))
        runLastItem.title = "Run Last"
        configure(runLastItem, action: #selector(runLast))
        menu.addItem(runLastItem)
        reloadItem.title = "Reload Active Session"
        configure(reloadItem, action: #selector(reloadActive))
        menu.addItem(reloadItem)
        menu.addItem(.separator())
        configure(toggleDotItem, action: #selector(toggleDot))
        menu.addItem(toggleDotItem)
        menu.addItem(.separator())
        menu.addItem(configure(NSMenuItem(), title: "Settings…", action: #selector(openSettings)))
        let quit = NSMenuItem(title: "Quit Launchdot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
    }

    @discardableResult
    private func configure(_ item: NSMenuItem, title: String? = nil, action: Selector) -> NSMenuItem {
        if let title { item.title = title }
        item.action = action
        item.target = self
        return item
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        runLastItem.isEnabled = commands.canRunLast
        reloadItem.isEnabled = commands.activeSession != nil
        toggleDotItem.title = commands.chrome.visibility.showDot ? "Hide Dot" : "Show Dot"
        toggleDotItem.isEnabled = commands.chrome.visibility.canToggleDot
        for item in menu.items where item.action == #selector(openPanel) || item.action == #selector(openSettings) {
            item.isEnabled = true
        }
    }

    @objc private func openPanel() { commands.openPanel() }
    @objc private func runLast() { commands.runLast() }
    @objc private func reloadActive() { commands.reloadActive() }
    @objc private func toggleDot() { commands.chrome.toggleDot() }
    @objc private func openSettings() { commands.openSettings() }
}
