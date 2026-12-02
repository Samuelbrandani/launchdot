import Foundation
import Observation

public enum ProcessMonitorError: Error, Equatable, LocalizedError {
    case noProcessListening(UInt16)
    case refusesToStopLaunchdot

    public var errorDescription: String? {
        switch self {
        case .noProcessListening(let port):
            "Nothing is listening on port \(port)."
        case .refusesToStopLaunchdot:
            "That port belongs to Launchdot itself."
        }
    }
}

@MainActor
@Observable
public final class ProcessMonitor {
    private static let postKillWait: Duration = .seconds(1)

    public private(set) var processes: [ManagedProcess] = []

    @ObservationIgnored public var sessionRoots: @MainActor () -> [UUID: Int32] = { [:] }

    @ObservationIgnored private let scanner: ProcessScanner
    @ObservationIgnored private let interval: Duration
    @ObservationIgnored private let signaler: any ProcessSignaler
    @ObservationIgnored private let killEscalation: Duration
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private var processesSectionVisible = false
    @ObservationIgnored private var memoryLabelViewers = 0
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var stopCount = 0

    public init(
        scanner: ProcessScanner,
        interval: Duration,
        signaler: any ProcessSignaler = SystemProcessSignaler(),
        killEscalation: Duration = .seconds(5),
        pollInterval: Duration = .milliseconds(50)
    ) {
        self.scanner = scanner
        self.interval = interval
        self.signaler = signaler
        self.killEscalation = killEscalation
        self.pollInterval = pollInterval
    }

    public var isRefreshing: Bool { refreshTask != nil }

    public func setVisible(_ visible: Bool) {
        processesSectionVisible = visible
        reconcileRefreshLoop()
    }

    public func memoryLabelDidAppear() {
        memoryLabelViewers += 1
        reconcileRefreshLoop()
    }

    public func memoryLabelDidDisappear() {
        memoryLabelViewers = max(0, memoryLabelViewers - 1)
        reconcileRefreshLoop()
    }

    public func memory(forSession sessionID: UUID) -> UInt64 {
        processes
            .filter { $0.ownerSessionID == sessionID }
            .reduce(UInt64(0)) { $0 + $1.residentBytes }
    }

    public func memory(forAvd name: String) -> UInt64? {
        let matching = EmulatorLaunchPolicy.runningEmulators(in: processes)
            .filter { EmulatorIdentity.avdName(fromCommand: $0.command) == name }
        guard !matching.isEmpty else { return nil }
        return matching.reduce(UInt64(0)) { $0 + $1.residentBytes }
    }

    public func summary(physicalMemory: UInt64, warningFraction: Double) -> MemorySummary {
        MemorySummary.make(processes: processes, physicalMemory: physicalMemory, warningFraction: warningFraction)
    }

    public func stop(_ process: ManagedProcess) async {
        await terminate(pid: process.id)
    }

    public func freePort(_ port: UInt16) async throws {
        let scanner = scanner
        let owner = await Task.detached(priority: .userInitiated) {
            scanner.processListening(on: port)
        }.value
        guard let owner else { throw ProcessMonitorError.noProcessListening(port) }
        guard owner != getpid() else { throw ProcessMonitorError.refusesToStopLaunchdot }
        await terminate(pid: owner)
    }

    public func runningAndroidEmulators() async -> [ManagedProcess] {
        let scanner = scanner
        let found = await Task.detached(priority: .userInitiated) {
            scanner.scan(includePorts: false)
        }.value
        return EmulatorLaunchPolicy.runningEmulators(in: found)
    }

    public func shouldConfirmEmulatorLaunch() async -> Bool {
        !(await runningAndroidEmulators()).isEmpty
    }

    public func refresh() async {
        let roots = sessionRoots()
        let generation = stopCount
        let includePorts = processesSectionVisible
        let scanner = scanner
        let found = await Task.detached(priority: .utility) {
            scanner.scan(includePorts: includePorts, sessionRoots: roots)
        }.value
        guard generation == stopCount, found != processes else { return }
        processes = found
    }

    private func reconcileRefreshLoop() {
        let shouldRun = processesSectionVisible || memoryLabelViewers > 0
        if shouldRun, refreshTask == nil {
            let interval = interval
            refreshTask = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.refresh()
                    try? await Task.sleep(for: interval)
                }
            }
        } else if !shouldRun, let task = refreshTask {
            task.cancel()
            refreshTask = nil
            stopCount += 1
        }
    }

    private func terminate(pid: Int32) async {
        guard pid > 1, pid != getpid() else { return }
        guard signaler.send(.terminate, to: pid) else { return }
        if await waitForExit(of: pid, timeout: killEscalation) == false {
            _ = signaler.send(.kill, to: pid)
            _ = await waitForExit(of: pid, timeout: Self.postKillWait)
        }
        if refreshTask != nil {
            await refresh()
        }
    }

    private func waitForExit(of pid: Int32, timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while signaler.isAlive(pid) {
            if ContinuousClock.now >= deadline {
                return false
            }
            try? await Task.sleep(for: pollInterval)
        }
        return true
    }
}
