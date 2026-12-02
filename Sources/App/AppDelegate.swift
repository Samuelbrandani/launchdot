import AppKit
import LaunchdotCore
import LaunchdotUI
import Observation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let defaultShell = "/bin/zsh"

    private var preferences: PreferencesStore!
    private var environmentStore: EnvironmentStore!
    private var catalog: ProjectCatalog!
    private var model: AppModel!
    private var dotPanel: DotPanelController!
    private var catalogUpdates: Task<Void, Never>?
    private var notifier: SessionNotifier!
    private var logPruner: LogPruneScheduler!
    private var quitCoordinator: QuitCoordinator!
    private var daemonPool: DaemonPool!
    private var providerRouter: ProviderRouter!
    private var deviceCatalog: DeviceCatalog!
    private var deviceMonitor: DeviceDisconnectMonitor!
    private var discoverySDK: FlutterSDK?
    private var chrome: ChromeAssembly?
    private var control: ControlBootstrap?
    private var updateController: SparkleUpdateController!

    func applicationWillFinishLaunching(_ notification: Notification) {
        PerformanceBootstrap.beginLaunch()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        PerformanceBootstrap.installTelemetry()
        FontRegistry.registerBundled()
        let preferences = PreferencesStore(defaults: .standard)
        let processEnvironment = ProcessInfo.processInfo.environment
        let environmentStore = EnvironmentStore(
            cacheURL: AppPaths.environmentCache,
            home: FileManager.default.homeDirectoryForCurrentUser,
            shell: processEnvironment[LaunchEnvironmentKey.shell.rawValue] ?? Self.defaultShell
        )
        let notifier = SessionNotifier(
            delivery: SystemNotificationCenter(),
            enabledKinds: { preferences.value(for: SessionPreferences.enabledNotifications) }
        )
        let sessions = SessionStore(logDirectory: SessionLogWriter.defaultDirectory, notificationSink: notifier)
        let daemonPool = DaemonPool(
            environment: { await environmentStore.current() },
            idleTimeout: DaemonPool.defaultIdleTimeout
        )
        let deviceCatalog = DeviceCatalog(pool: daemonPool, cacheURL: AppPaths.deviceCache)
        let devicePanel = DevicesPanelModel(
            flutterDevices: { deviceCatalog.devices },
            toolbox: DeviceToolbox(environment: processEnvironment),
            preferences: preferences,
            history: DeviceHistoryStore(preferences: preferences),
            clipboard: PasteboardClipboard()
        )
        let providerRouter = ProviderRouter(environment: { await environmentStore.current() })
        let model = AppModel(
            sessions: sessions,
            preferences: preferences,
            devices: deviceCatalog.devices,
            resolveProvider: { project in try await providerRouter.provider(for: project) },
            processes: ProcessMonitor(scanner: ProcessScanner(), interval: .seconds(3)),
            devicePanel: devicePanel,
            listCommandDevices: { project in try await providerRouter.commandDevices(for: project) }
        )
        notifier.panelOpen = { [unowned model] in model.presentation == .panel }
        self.preferences = preferences
        self.environmentStore = environmentStore
        self.model = model
        updateController = SparkleUpdateController(preferences: preferences)
        self.notifier = notifier
        logPruner = LogPruneScheduler(directory: SessionLogWriter.defaultDirectory)
        logPruner.start()
        quitCoordinator = QuitCoordinator(sessions: sessions, prompt: AlertQuitPrompt())
        self.daemonPool = daemonPool
        self.providerRouter = providerRouter
        self.deviceCatalog = deviceCatalog
        deviceMonitor = DeviceDisconnectMonitor(
            readDevices: { deviceCatalog.devices },
            sessions: sessions,
            notifier: notifier
        )
        deviceMonitor.start()
        followDevices()
        followDiscoveryInterest()
        Task {
            let environment = await environmentStore.current()
            devicePanel.replaceToolbox(DeviceToolbox(environment: environment, recordings: devicePanel.toolbox.recordings))
        }
        dotPanel = DotPanelController(model: model)
        rebuildCatalog()
        chrome = ChromeAssembly(
            model: model,
            dotPanel: dotPanel,
            catalog: { [unowned self] in self.catalog },
            environment: environmentStore,
            runLast: { [weak self] in await self?.runLastSelection() },
            scanConfigurationChanged: { [weak self] in self?.rebuildCatalog() },
            updates: updateController
        )
        startControlSurface()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        quitCoordinator?.reply(for: sender) ?? .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        let control = control
        let daemonPool = daemonPool
        BoundedShutdown.run(steps: [
            { await control?.stop() },
            { await daemonPool?.shutdown() }
        ])
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func runLastSelection() async {
        await model.runLast()
    }

    private func startControlSurface() {
        let control = ControlBootstrap(
            model: model,
            projects: { [unowned self] in await self.catalog.entries },
            deviceCatalog: deviceCatalog,
            providers: providerRouter
        )
        control.start()
        self.control = control
    }

    func rebuildCatalog() {
        catalogUpdates?.cancel()
        if let previous = catalog {
            Task { await previous.stopWatching() }
        }
        let catalog = ProjectCatalog(
            roots: Self.scanRoots(preferences: preferences, processEnvironment: ProcessInfo.processInfo.environment),
            extraProjects: preferences.value(for: CorePreferences.extraProjects),
            detectors: ProviderRouter.detectors,
            cacheURL: AppPaths.projectCache,
            scanDepth: preferences.value(for: CorePreferences.scanDepth),
            overrides: preferences.value(for: CorePreferences.projectOverrides)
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

    private func followDevices() {
        let devices = withObservationTracking {
            deviceCatalog.devices
        } onChange: { [weak self] in
            Task { @MainActor in self?.followDevices() }
        }
        model.setDevices(devices)
    }

    private func followDiscoveryInterest() {
        let wish = withObservationTracking {
            DiscoveryWish(
                panelOpen: model.presentation == .panel,
                project: RunDeviceList.daemonProject(model.projects.first { $0.id == model.selection.projectID }?.project)
            )
        } onChange: { [weak self] in
            Task { @MainActor in self?.followDiscoveryInterest() }
        }
        applyDiscoveryInterest(wish)
    }

    private func applyDiscoveryInterest(_ wish: DiscoveryWish) {
        let wanted = wish.sdk(home: FileManager.default.homeDirectoryForCurrentUser)
        guard wanted != discoverySDK else { return }
        if let current = discoverySDK {
            deviceCatalog.setInterest(.panelOpen, active: false, sdk: current)
        }
        if let wanted {
            deviceCatalog.setInterest(.panelOpen, active: true, sdk: wanted)
        }
        discoverySDK = wanted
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
