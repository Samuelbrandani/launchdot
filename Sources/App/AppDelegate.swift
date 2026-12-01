import AppKit
import LaunchdotCore
import LaunchdotUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let defaultShell = "/bin/zsh"
    private static let placeholderDevices = [
        Device(id: "macos", name: "My Mac", platform: .macos, kind: .physical),
        Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser)
    ]

    private var preferences: PreferencesStore!
    private var environmentStore: EnvironmentStore!
    private var catalog: ProjectCatalog!
    private var model: AppModel!
    private var dotPanel: DotPanelController!
    private var catalogUpdates: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        FontRegistry.registerBundled()
        let preferences = PreferencesStore(defaults: .standard)
        let processEnvironment = ProcessInfo.processInfo.environment
        let environmentStore = EnvironmentStore(
            cacheURL: AppPaths.environmentCache,
            home: FileManager.default.homeDirectoryForCurrentUser,
            shell: processEnvironment[LaunchEnvironmentKey.shell.rawValue] ?? Self.defaultShell
        )
        let sessions = SessionStore()
        let model = AppModel(
            sessions: sessions,
            preferences: preferences,
            devices: Self.placeholderDevices,
            makeProvider: { FlutterProvider(environment: await environmentStore.current()) }
        )
        self.preferences = preferences
        self.environmentStore = environmentStore
        self.model = model
        dotPanel = DotPanelController(model: model)
        rebuildCatalog()
        dotPanel.show()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func runLastSelection() async {
        await model.runLast()
    }

    func rebuildCatalog() {
        catalogUpdates?.cancel()
        if let previous = catalog {
            Task { await previous.stopWatching() }
        }
        let catalog = ProjectCatalog(
            roots: Self.scanRoots(preferences: preferences, processEnvironment: ProcessInfo.processInfo.environment),
            extraProjects: preferences.value(for: CorePreferences.extraProjects),
            detectors: [FlutterProvider(environment: [:])],
            cacheURL: AppPaths.projectCache,
            scanDepth: preferences.value(for: CorePreferences.scanDepth)
        )
        self.catalog = catalog
        let model = model!
        catalogUpdates = Task {
            let updates = await catalog.updates()
            for await entries in updates {
                model.setProjects(entries.map(RunProjectOption.init))
            }
        }
        Task(priority: .utility) {
            await catalog.scan()
            await catalog.startWatching()
        }
    }

    private static func scanRoots(preferences: PreferencesStore, processEnvironment: [String: String]) -> [URL] {
        var roots = preferences.value(for: CorePreferences.scanRoots)
        let extra = processEnvironment[LaunchEnvironmentKey.projectRoots.rawValue] ?? ""
        for path in extra.split(separator: ":") {
            roots.append(URL(fileURLWithPath: String(path), isDirectory: true))
        }
        return roots
    }
}
