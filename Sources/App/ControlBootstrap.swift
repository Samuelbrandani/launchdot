import Foundation
import LaunchdotCore
import LaunchdotUI
import OSLog

@MainActor
final class ControlBootstrap {
    private static let deviceSettleDelay: Duration = .milliseconds(1_500)
    private static let quitStopTimeout: DispatchTimeInterval = .seconds(2)
    private static let logger = Logger(subsystem: ControlPaths.appBundleIdentifier, category: "control")

    private let model: AppModel
    private let projects: @MainActor @Sendable () async -> [DetectedProject]
    private let deviceCatalog: DeviceCatalog
    private let environmentStore: EnvironmentStore
    private let controlInterest = InterestRefCount<FlutterSDK>()
    private var lifecycle: ControlServerLifecycle?

    init(
        model: AppModel,
        projects: @escaping @MainActor @Sendable () async -> [DetectedProject],
        deviceCatalog: DeviceCatalog,
        environmentStore: EnvironmentStore
    ) {
        self.model = model
        self.projects = projects
        self.deviceCatalog = deviceCatalog
        self.environmentStore = environmentStore
    }

    func start() {
        guard lifecycle == nil else { return }
        let lifecycle = ControlServerLifecycle(
            socketURL: ControlPaths.socketURL(),
            makeHandler: { [unowned self] in
                LiveControlHandler(sessions: self.model.sessions, sources: self.makeSources())
            },
            onStartFailure: { error in
                Self.logger.error("Control server failed to start: \(error.localizedDescription)")
            }
        )
        self.lifecycle = lifecycle
        lifecycle.start()
    }

    func stop() {
        lifecycle?.stopAndWait(timeout: Self.quitStopTimeout)
        lifecycle = nil
    }

    private func makeSources() -> ControlSources {
        let preferences = model.preferences
        let projects = projects
        let environmentStore = environmentStore
        return ControlSources(
            projects: { await projects() },
            devices: { [weak self] in await self?.availableDevices() ?? [] },
            provider: { project in await Self.provider(for: project, environmentStore: environmentStore) },
            lastSelection: { project in preferences.value(for: CorePreferences.lastSelection)[project.id] },
            rememberSelection: { project, target, device in
                var selections = preferences.value(for: CorePreferences.lastSelection)
                selections[project.id] = LastSelection(targetName: target.name, deviceId: device.id)
                preferences.set(selections, for: CorePreferences.lastSelection)
            },
            activeSessionID: { [weak model] in model?.activeSessionID },
            supports: { action, device in DeviceActionSupport.supports(action, on: device) },
            perform: { [weak self] action, device in
                guard let runner = await self?.actionRunner() else { throw CancellationError() }
                return try await runner.perform(action, on: device)
            }
        )
    }

    private func actionRunner() -> DeviceActionRunner {
        model.devicePanel.toolbox.actionRunner(outputDirectory: model.devicePanel.outputDirectory)
    }

    private nonisolated static func provider(for project: Project, environmentStore: EnvironmentStore) async -> (any Provider)? {
        let environment = await environmentStore.current()
        switch project.provider {
        case .flutter:
            return FlutterProvider(environment: environment)
        case .command:
            let config = try? ConfigLoader.load(at: project.root)
            let blocks = config?.blocks ?? []
            let block = blocks.first { $0.name == project.name } ?? blocks.first
            return CommandProvider.provider(forRoot: project.root, block: block, environment: environment)
        }
    }

    private func availableDevices() async -> [Device] {
        let entries = await projects()
        guard let anchor = model.sessions.sessions.first?.project ?? entries.first?.project else {
            return mergedDevices()
        }
        let sdk = FlutterSDK(project: anchor, home: FileManager.default.homeDirectoryForCurrentUser)
        if controlInterest.acquire(sdk) {
            deviceCatalog.setInterest(.controlRequest, active: true, sdk: sdk)
        }
        defer {
            if controlInterest.release(sdk) {
                deviceCatalog.setInterest(.controlRequest, active: false, sdk: sdk)
            }
        }
        await deviceCatalog.refreshEmulators(sdk: sdk)
        try? await Task.sleep(for: Self.deviceSettleDelay)
        return mergedDevices()
    }

    private func mergedDevices() -> [Device] {
        let running = deviceCatalog.devices
        let bootable = deviceCatalog.emulators
            .filter { emulator in !running.contains { $0.id == emulator.id || $0.name == emulator.name } }
            .map {
                Device(
                    id: $0.id,
                    name: $0.name,
                    platform: $0.platform,
                    kind: $0.platform == .ios ? .simulator : .emulator,
                    state: .available
                )
            }
        return running + bootable
    }
}
