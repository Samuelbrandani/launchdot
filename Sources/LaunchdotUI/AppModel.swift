import Foundation
import Observation
import LaunchdotCore

@MainActor
@Observable
public final class AppModel {
    public let sessions: SessionStore
    public let preferences: PreferencesStore
    public let processes: ProcessMonitor
    public let activity: SessionActivityObserver
    public let devicePanel: DevicesPanelModel
    public var activeSessionID: RunSession.ID?
    public var presentation: DotPresentation = .rest {
        didSet {
            presentationMotion = MotionIntent.presentationChange(from: oldValue, to: presentation)
        }
    }
    public private(set) var presentationMotion: MotionIntent = .collapse
    public var edge: ScreenEdge = .right
    public private(set) var projects: [RunProjectOption]
    public private(set) var devices: [Device]
    public private(set) var commandDeviceFailure: String?
    public private(set) var selection = RunSelection()
    private var daemonDevices: [Device]
    private var commandDevices: [String: [Device]] = [:]
    private var commandDeviceFailures: [String: String] = [:]
    @ObservationIgnored private var commandDeviceLoads: [String: CommandDeviceLoad] = [:]
    @ObservationIgnored private var deviceSource: RunDeviceSource = .daemon
    public private(set) var lastRun: PillLastRunInfo?
    public private(set) var placement: DisplayPlacement
    public var screens: [ScreenDescriptor] = []
    public var knownDisplayNames: [String: String]
    public var displayStatusMessage: String?
    public var isDotOnVisibleDisplay = true
    public var reduceMotion = false
    public var isPanelMounted = false
    public var lastErrorMessage: String?

    @ObservationIgnored public var identifyDisplays: () -> Void = {}
    @ObservationIgnored public var onPlacementChange: (DisplayPlacement) -> Void = { _ in }
    @ObservationIgnored public var onDragChanged: () -> Void = {}
    @ObservationIgnored public var onDragEnded: () -> Void = {}
    @ObservationIgnored var isDragging = false
    @ObservationIgnored private let resolveProvider: @MainActor (Project) async throws -> any Provider
    @ObservationIgnored private let listCommandDevices: @MainActor (Project) async throws -> [Device]

    public convenience init(
        sessions: SessionStore,
        preferences: PreferencesStore,
        projects: [RunProjectOption] = [],
        devices: [Device] = [],
        makeProvider: @escaping @MainActor () async -> any Provider,
        processes: ProcessMonitor? = nil,
        devicePanel: DevicesPanelModel? = nil
    ) {
        self.init(
            sessions: sessions,
            preferences: preferences,
            projects: projects,
            devices: devices,
            resolveProvider: { _ in await makeProvider() },
            processes: processes,
            devicePanel: devicePanel
        )
    }

    public init(
        sessions: SessionStore,
        preferences: PreferencesStore,
        projects: [RunProjectOption] = [],
        devices: [Device] = [],
        resolveProvider: @escaping @MainActor (Project) async throws -> any Provider,
        processes: ProcessMonitor? = nil,
        devicePanel: DevicesPanelModel? = nil,
        listCommandDevices: @escaping @MainActor (Project) async throws -> [Device] = { _ in [] }
    ) {
        self.sessions = sessions
        self.preferences = preferences
        self.projects = projects
        self.devices = devices
        daemonDevices = devices
        self.resolveProvider = resolveProvider
        self.listCommandDevices = listCommandDevices
        placement = preferences.value(for: DisplayPreferences.placement)
        knownDisplayNames = preferences.value(for: DisplayPreferences.displayNames)
        let monitor = processes ?? ProcessMonitor(scanner: ProcessScanner(), interval: .seconds(3))
        self.processes = monitor
        activity = SessionActivityObserver(sessions: sessions, assertion: ActivityAssertion())
        monitor.sessionRoots = { [unowned sessions] in sessions.processRoots }
        activity.start()
        self.devicePanel = devicePanel ?? DevicesPanelModel(
            flutterDevices: { [] },
            toolbox: DeviceToolbox(environment: ProcessInfo.processInfo.environment),
            preferences: preferences,
            history: DeviceHistoryStore(preferences: preferences),
            clipboard: PasteboardClipboard()
        )
        reconcileSelection()
        refreshLastRun()
        self.devicePanel.projectID = { [weak self] in
            guard let self else { return nil }
            return self.sessions.sessions.first { $0.id == self.activeSessionID }?.project.id
        }
    }

    public var activeSession: RunSession? {
        sessions.sessions.first { $0.id == activeSessionID } ?? sessions.sessions.last
    }

    public var moonPhase: MoonPhase {
        MoonPhase.aggregate(samples: sessions.sessions.map { MoonPhaseSample(status: $0.status, progress: $0.buildProgress) })
    }

    public func moonMotion(highlighted: Bool) -> MoonMotionContext {
        MoonMotionContext(edge: edge, isVisible: isDotOnVisibleDisplay, isHighlighted: highlighted, reduceMotion: reduceMotion)
    }

    public var pillContent: PillContent {
        PillContent.make(session: activeSession.map(Self.pillInfo), lastRun: lastRun)
    }

    public var resolvedChoice: RunChoice? {
        selection.resolve(projects: projects, devices: devices)
    }

    public func handle(_ input: PresentationInput) {
        let next = PresentationMachine.reduce(PresentationState(presentation: presentation, isDragging: isDragging), input)
        if next.presentation != presentation {
            presentation = next.presentation
        }
        isDragging = next.isDragging
    }

    public func receiveInstallDrop(_ urls: [URL]) -> Bool {
        guard devicePanel.receiveDrop(urls) else { return false }
        handle(.openRequested)
        return true
    }

    public func setProjects(_ newProjects: [RunProjectOption]) {
        projects = newProjects
        cancelCommandDeviceLoads(keeping: Set(newProjects.map(\.id)))
        reconcileSelection()
        refreshLastRun()
    }

    public func setDevices(_ newDevices: [Device]) {
        daemonDevices = newDevices
        reconcileSelection()
        refreshLastRun()
    }

    public func selectProject(_ id: String) {
        selection = RunSelection(projectID: id, targetName: nil, deviceID: selection.deviceID)
        reconcileSelection()
    }

    public func selectTarget(_ name: String) {
        selection.targetName = name
        reconcileSelection()
    }

    public func selectDevice(_ id: String) {
        selection.deviceID = id
        reconcileSelection()
    }

    public func runSelected() async {
        guard let choice = resolvedChoice else { return }
        await start(choice)
    }

    public var canRunLast: Bool {
        storedLastChoice != nil || resolvedChoice != nil
    }

    public func runLast() async {
        guard let choice = storedLastChoice else {
            await runSelected()
            return
        }
        await start(choice)
    }

    private var storedLastChoice: RunChoice? {
        guard
            let projectID = preferences.value(for: DotPreferences.lastProjectID),
            let option = projects.first(where: { $0.id == projectID }),
            let stored = preferences.value(for: CorePreferences.lastSelection)[projectID],
            let target = option.targets.first(where: { $0.name == stored.targetName }),
            let device = storedDevices(for: option.project).first(where: { $0.id == stored.deviceId })
        else { return nil }
        return RunChoice(project: option.project, target: target, device: device)
    }

    private func storedDevices(for project: Project) -> [Device] {
        RunDeviceList.devices(for: RunDeviceSource(project: project), daemon: daemonDevices, command: commandDevices)
    }

    public func reloadActive() async {
        guard let session = activeSession else { return }
        do {
            try await sessions.reload(session)
        } catch {
            lastErrorMessage = String(describing: error)
        }
    }

    public func restartActive() async {
        guard let session = activeSession else { return }
        do {
            try await sessions.restart(session)
        } catch {
            lastErrorMessage = String(describing: error)
        }
    }

    public func stopActive() async {
        guard let session = activeSession else { return }
        await sessions.stop(session)
    }

    public func setPlacement(_ newPlacement: DisplayPlacement) {
        placement = newPlacement
        preferences.set(newPlacement, for: DisplayPreferences.placement)
        onPlacementChange(newPlacement)
    }

    public func setPlacementMode(_ mode: DisplayPlacementMode) {
        let mainUUID = DisplayResolver.mainScreen(in: screens)?.uuid ?? ""
        setPlacement(DisplayPlacement(mode: mode, specificUUID: placement.specificUUID ?? mainUUID))
    }

    private func start(_ choice: RunChoice) async {
        do {
            let provider = try await resolveProvider(choice.project)
            let session = try await sessions.start(
                project: choice.project,
                target: choice.target,
                device: choice.device,
                provider: provider
            )
            activeSessionID = session.id
            lastErrorMessage = nil
            remember(choice)
        } catch {
            lastErrorMessage = String(describing: error)
        }
    }

    private func remember(_ choice: RunChoice) {
        var stored = preferences.value(for: CorePreferences.lastSelection)
        stored[choice.project.id] = LastSelection(targetName: choice.target.name, deviceId: choice.device.id)
        preferences.set(stored, for: CorePreferences.lastSelection)
        preferences.set(Optional(choice.project.id), for: DotPreferences.lastProjectID)
        refreshLastRun()
    }

    public func refreshRunDevices() {
        guard
            RunDeviceList.shouldFetch(deviceSource, previous: deviceSource, reason: .pickerShown),
            case .command(let projectID) = deviceSource,
            let project = projects.first(where: { $0.id == projectID })?.project
        else { return }
        fetchCommandDevices(for: project)
    }

    private func reconcileSelection() {
        var current = selection
        if current.projectID == nil {
            current.projectID = preferences.value(for: DotPreferences.lastProjectID)
        }
        let stored = preferences.value(for: CorePreferences.lastSelection)
        let remembered: (String) -> RememberedChoice? = { projectID in
            stored[projectID].map { RememberedChoice(targetName: $0.targetName, deviceID: $0.deviceId) }
        }
        var chosen = RunSelection.reconcile(current, projects: projects, devices: devices, remembered: remembered)
        applyDeviceSource(for: chosen.projectID)
        chosen.deviceID = current.deviceID
        selection = RunSelection.reconcile(chosen, projects: projects, devices: devices, remembered: remembered)
    }

    private func applyDeviceSource(for projectID: String?) {
        let project = projects.first { $0.id == projectID }?.project
        let source = RunDeviceSource(project: project)
        let previous = deviceSource
        deviceSource = source
        devices = RunDeviceList.devices(for: source, daemon: daemonDevices, command: commandDevices)
        let failure = currentCommandDeviceFailure(for: source)
        if commandDeviceFailure != failure {
            commandDeviceFailure = failure
        }
        if let project, RunDeviceList.shouldFetch(source, previous: previous, reason: .selectionChanged) {
            fetchCommandDevices(for: project)
        }
    }

    private func currentCommandDeviceFailure(for source: RunDeviceSource) -> String? {
        switch source {
        case .daemon: return nil
        case .command(let projectID): return commandDeviceFailures[projectID]
        }
    }

    private func fetchCommandDevices(for project: Project) {
        guard commandDeviceLoads[project.id] == nil else { return }
        let token = UUID()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.loadCommandDevices(for: project, token: token)
        }
        commandDeviceLoads[project.id] = CommandDeviceLoad(token: token, task: task)
    }

    private func loadCommandDevices(for project: Project, token: UUID) async {
        let outcome: Result<[Device], any Error>
        do {
            outcome = .success(try await listCommandDevices(project))
        } catch {
            outcome = .failure(error)
        }
        guard commandDeviceLoads[project.id]?.token == token else { return }
        commandDeviceLoads[project.id] = nil
        guard !Task.isCancelled else { return }
        switch outcome {
        case .success(let listed):
            commandDevices[project.id] = listed
            commandDeviceFailures[project.id] = nil
        case .failure(let error):
            commandDeviceFailures[project.id] = String(describing: error)
        }
        reconcileSelection()
        refreshLastRun()
    }

    private func cancelCommandDeviceLoads(keeping projectIDs: Set<String>) {
        for (projectID, load) in commandDeviceLoads where !projectIDs.contains(projectID) {
            load.task.cancel()
            commandDeviceLoads[projectID] = nil
        }
    }

    private func refreshLastRun() {
        guard
            let projectID = preferences.value(for: DotPreferences.lastProjectID),
            let option = projects.first(where: { $0.id == projectID }),
            let stored = preferences.value(for: CorePreferences.lastSelection)[projectID]
        else {
            lastRun = nil
            return
        }
        let deviceName = storedDevices(for: option.project).first { $0.id == stored.deviceId }?.name ?? stored.deviceId
        lastRun = PillLastRunInfo(projectName: option.project.name, targetName: stored.targetName, deviceName: deviceName)
    }

    private static func pillInfo(_ session: RunSession) -> PillSessionInfo {
        PillSessionInfo(
            targetName: session.target.name,
            deviceName: session.device.name,
            status: session.status,
            lastReload: session.lastReload,
            failureSummary: session.failureSummary
        )
    }
}

private struct CommandDeviceLoad {
    let token: UUID
    let task: Task<Void, Never>
}
