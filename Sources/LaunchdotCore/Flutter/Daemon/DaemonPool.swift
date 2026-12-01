import Foundation

public struct DaemonRestartPolicy: Sendable {
    public var initialDelay: Duration
    public var maxDelay: Duration
    public var healthyUptime: Duration
    public var maxConsecutiveFailures: Int
    public var sleep: @Sendable (Duration) async throws -> Void

    public init(
        initialDelay: Duration = .seconds(1),
        maxDelay: Duration = .seconds(30),
        healthyUptime: Duration = .seconds(60),
        maxConsecutiveFailures: Int = 5,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.initialDelay = initialDelay
        self.maxDelay = maxDelay
        self.healthyUptime = healthyUptime
        self.maxConsecutiveFailures = maxConsecutiveFailures
        self.sleep = sleep
    }

    func delay(forFailure failure: Int) -> Duration {
        let exponent = min(max(failure - 1, 0), 20)
        return min(maxDelay, initialDelay * (1 << exponent))
    }
}

public actor DaemonPool {
    public static let defaultIdleTimeout: Duration = .seconds(300)

    private struct Entry {
        let daemon: FlutterDaemon
        var interest = 0
        var idleTask: Task<Void, Never>?
        var idleToken: UUID?
        var supervised = false
        var gaveUp = false
        var failures = 0
        var startedAt: ContinuousClock.Instant?
        var restartTask: Task<Void, Never>?
    }

    public nonisolated let giveUps: AsyncStream<FlutterSDK>
    private let giveUpContinuation: AsyncStream<FlutterSDK>.Continuation
    private let environment: @Sendable () async -> [String: String]
    private let idleTimeout: Duration
    private let restartPolicy: DaemonRestartPolicy
    private var entries: [FlutterSDK: Entry] = [:]

    public init(
        environment: @escaping @Sendable () async -> [String: String],
        idleTimeout: Duration,
        restartPolicy: DaemonRestartPolicy = DaemonRestartPolicy()
    ) {
        self.environment = environment
        self.idleTimeout = idleTimeout
        self.restartPolicy = restartPolicy
        let (stream, continuation) = AsyncStream.makeStream(of: FlutterSDK.self, bufferingPolicy: .unbounded)
        giveUps = stream
        giveUpContinuation = continuation
    }

    var daemonCount: Int { entries.count }

    public func daemon(for sdk: FlutterSDK) async throws -> FlutterDaemon {
        var entry = await entryCreatingIfNeeded(for: sdk)
        entry.idleTask?.cancel()
        entry.idleTask = nil
        entry.idleToken = nil
        entry.interest += 1
        if entry.gaveUp {
            entry.gaveUp = false
            entry.failures = 0
        }
        entries[sdk] = entry
        do {
            try await entry.daemon.start()
        } catch {
            dropInterest(for: sdk)
            throw error
        }
        markStarted(sdk)
        return entry.daemon
    }

    public func release(_ sdk: FlutterSDK) async {
        dropInterest(for: sdk)
    }

    public func warmUp(_ sdk: FlutterSDK) async {
        guard (try? await daemon(for: sdk)) != nil else { return }
        dropInterest(for: sdk)
    }

    public func shutdown() async {
        let current = entries
        entries.removeAll()
        for entry in current.values {
            entry.idleTask?.cancel()
            entry.restartTask?.cancel()
        }
        for entry in current.values {
            await entry.daemon.close()
        }
    }

    private func entryCreatingIfNeeded(for sdk: FlutterSDK) async -> Entry {
        if let existing = entries[sdk] { return existing }
        let resolved = await environment()
        if let existing = entries[sdk] { return existing }
        let daemon = FlutterDaemon(
            sdk: sdk,
            environment: resolved,
            onUnexpectedExit: { [weak self] id in
                await self?.daemonExited(sdk, id: id)
            }
        )
        let created = Entry(daemon: daemon)
        entries[sdk] = created
        return created
    }

    private func markStarted(_ sdk: FlutterSDK) {
        guard var entry = entries[sdk] else { return }
        entry.supervised = true
        if entry.startedAt == nil {
            entry.startedAt = .now
        }
        entries[sdk] = entry
    }

    private func daemonExited(_ sdk: FlutterSDK, id: UUID) {
        guard var entry = entries[sdk], entry.daemon.id == id else { return }
        let uptime = entry.startedAt.map { $0.duration(to: .now) } ?? .zero
        entry.startedAt = nil
        entries[sdk] = entry
        guard entry.supervised, entry.interest > 0, entry.restartTask == nil else { return }
        entry.failures = uptime >= restartPolicy.healthyUptime ? 1 : entry.failures + 1
        if entry.failures >= restartPolicy.maxConsecutiveFailures {
            entry.supervised = false
            entry.gaveUp = true
            entries[sdk] = entry
            giveUpContinuation.yield(sdk)
            return
        }
        let policy = restartPolicy
        let delay = policy.delay(forFailure: entry.failures)
        entry.restartTask = Task { [weak self] in
            try? await policy.sleep(delay)
            guard !Task.isCancelled else { return }
            await self?.restart(sdk, id: id)
        }
        entries[sdk] = entry
    }

    private func restart(_ sdk: FlutterSDK, id: UUID) async {
        guard var entry = entries[sdk], entry.daemon.id == id else { return }
        entry.restartTask = nil
        entries[sdk] = entry
        guard entry.interest > 0 else { return }
        do {
            try await entry.daemon.start()
            markStarted(sdk)
        } catch {
            daemonExited(sdk, id: id)
        }
    }

    private func dropInterest(for sdk: FlutterSDK) {
        guard var entry = entries[sdk] else { return }
        entry.interest = max(0, entry.interest - 1)
        entries[sdk] = entry
        if entry.interest == 0 {
            scheduleIdleExpiry(for: sdk)
        }
    }

    private func scheduleIdleExpiry(for sdk: FlutterSDK) {
        guard var entry = entries[sdk] else { return }
        entry.idleTask?.cancel()
        let token = UUID()
        let timeout = idleTimeout
        entry.idleToken = token
        entry.idleTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            await self?.expire(sdk, token: token)
        }
        entries[sdk] = entry
    }

    private func expire(_ sdk: FlutterSDK, token: UUID) async {
        guard let entry = entries[sdk], entry.interest == 0, entry.idleToken == token else { return }
        entries.removeValue(forKey: sdk)
        entry.restartTask?.cancel()
        await entry.daemon.close()
    }
}
