import Foundation

public actor DaemonPool {
    public static let defaultIdleTimeout: Duration = .seconds(300)

    private struct Entry {
        let daemon: FlutterDaemon
        var interest: Int
        var idleTask: Task<Void, Never>?
        var idleToken: UUID?
    }

    private let environment: @Sendable () async -> [String: String]
    private let idleTimeout: Duration
    private var entries: [FlutterSDK: Entry] = [:]

    public init(environment: @escaping @Sendable () async -> [String: String], idleTimeout: Duration) {
        self.environment = environment
        self.idleTimeout = idleTimeout
    }

    var daemonCount: Int { entries.count }

    public func daemon(for sdk: FlutterSDK) async throws -> FlutterDaemon {
        var entry = await entryCreatingIfNeeded(for: sdk)
        entry.idleTask?.cancel()
        entry.idleTask = nil
        entry.idleToken = nil
        entry.interest += 1
        entries[sdk] = entry
        do {
            try await entry.daemon.start()
        } catch {
            dropInterest(for: sdk)
            throw error
        }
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
        current.values.forEach { $0.idleTask?.cancel() }
        for entry in current.values {
            await entry.daemon.close()
        }
    }

    private func entryCreatingIfNeeded(for sdk: FlutterSDK) async -> Entry {
        if let existing = entries[sdk] { return existing }
        let resolved = await environment()
        if let existing = entries[sdk] { return existing }
        let created = Entry(
            daemon: FlutterDaemon(sdk: sdk, environment: resolved),
            interest: 0,
            idleTask: nil,
            idleToken: nil
        )
        entries[sdk] = created
        return created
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
        await entry.daemon.close()
    }
}
