import Foundation
import Observation

@MainActor
@Observable
public final class DeviceCatalog {
    private struct DeviceConsumer {
        let daemonID: UUID
        let task: Task<Void, Never>
    }

    static let daemonGaveUpMessage = "The Flutter daemon keeps crashing. Device discovery was stopped."

    public private(set) var devices: [Device]
    public private(set) var emulators: [Emulator]
    public var discoveryFailure: String? {
        failures.values.sorted().first
    }

    private var failures: [FlutterSDK: String] = [:]

    @ObservationIgnored private let pool: DaemonPool
    @ObservationIgnored private let cacheStore: DeviceCacheStore
    @ObservationIgnored private var interests: [FlutterSDK: Set<DiscoveryInterest>] = [:]
    @ObservationIgnored private var holding: [FlutterSDK: FlutterDaemon] = [:]
    @ObservationIgnored private var consumers: [FlutterSDK: DeviceConsumer] = [:]
    @ObservationIgnored private var reconciling: Set<FlutterSDK> = []
    @ObservationIgnored private var devicesBySDK: [FlutterSDK: [Device]] = [:]
    @ObservationIgnored private var pendingSnapshot: DeviceCacheSnapshot?
    @ObservationIgnored private var isWriting = false

    public init(pool: DaemonPool, cacheURL: URL) {
        let store = DeviceCacheStore(url: cacheURL)
        let snapshot = store.load()
        self.pool = pool
        cacheStore = store
        devices = snapshot?.devices.map { $0.settingState(.offline) } ?? []
        emulators = snapshot?.emulators ?? []
        let giveUps = pool.giveUps
        Task { [weak self] in
            for await sdk in giveUps {
                guard let self else { return }
                await self.handleGiveUp(sdk)
            }
        }
    }

    public func setInterest(_ interest: DiscoveryInterest, active: Bool, sdk: FlutterSDK) {
        var current = interests[sdk] ?? []
        if active {
            current.insert(interest)
        } else {
            current.remove(interest)
        }
        interests[sdk] = current.isEmpty ? nil : current
        reconcile(sdk)
    }

    public func warmUp(sdk: FlutterSDK) {
        let pool = pool
        Task {
            await pool.warmUp(sdk)
        }
    }

    public func refreshEmulators(sdk: FlutterSDK) async {
        let daemon: FlutterDaemon
        do {
            daemon = try await pool.daemon(for: sdk)
        } catch {
            failures[sdk] = String(describing: error)
            return
        }
        reconcile(sdk)
        do {
            emulators = try await daemon.emulators()
            failures[sdk] = nil
            persist()
        } catch {
            failures[sdk] = String(describing: error)
        }
        await pool.release(sdk)
    }

    public func launchEmulator(_ emulator: Emulator, coldBoot: Bool, sdk: FlutterSDK) async throws {
        let daemon = try await pool.daemon(for: sdk)
        do {
            try await daemon.launchEmulator(id: emulator.id, coldBoot: coldBoot)
        } catch {
            await pool.release(sdk)
            throw error
        }
        await pool.release(sdk)
    }

    private func reconcile(_ sdk: FlutterSDK) {
        guard reconciling.insert(sdk).inserted else { return }
        Task {
            await converge(sdk)
            reconciling.remove(sdk)
        }
    }

    private func converge(_ sdk: FlutterSDK) async {
        while true {
            let wanted = interests[sdk] != nil
            let held = holding[sdk] != nil
            if wanted == held { return }
            if wanted {
                guard await acquire(sdk) else { return }
            } else {
                await relinquish(sdk)
            }
        }
    }

    private func acquire(_ sdk: FlutterSDK) async -> Bool {
        do {
            let daemon = try await pool.daemon(for: sdk)
            followDevices(of: daemon, sdk: sdk)
            do {
                try await daemon.enableDiscovery()
            } catch {
                try? await daemon.disableDiscovery()
                await pool.release(sdk)
                throw error
            }
            holding[sdk] = daemon
            failures[sdk] = nil
            return true
        } catch {
            failures[sdk] = String(describing: error)
            return false
        }
    }

    private func relinquish(_ sdk: FlutterSDK) async {
        guard let daemon = holding.removeValue(forKey: sdk) else { return }
        try? await daemon.disableDiscovery()
        await pool.release(sdk)
    }

    private func handleGiveUp(_ sdk: FlutterSDK) async {
        if let stale = devicesBySDK[sdk] {
            apply(stale.map { $0.settingState(.offline) }, from: sdk)
        }
        if let daemon = holding.removeValue(forKey: sdk) {
            try? await daemon.disableDiscovery()
            await pool.release(sdk)
        }
        failures[sdk] = Self.daemonGaveUpMessage
    }

    private func followDevices(of daemon: FlutterDaemon, sdk: FlutterSDK) {
        if consumers[sdk]?.daemonID == daemon.id { return }
        consumers[sdk]?.task.cancel()
        let stream = daemon.devices
        let task = Task { [weak self] in
            for await list in stream {
                guard let self else { return }
                self.apply(list, from: sdk)
            }
        }
        consumers[sdk] = DeviceConsumer(daemonID: daemon.id, task: task)
    }

    private func apply(_ list: [Device], from sdk: FlutterSDK) {
        devicesBySDK[sdk] = list
        let merged = DeviceSorting.merged(Array(devicesBySDK.values))
        guard merged != devices else { return }
        devices = merged
        persist()
    }

    private func persist() {
        pendingSnapshot = DeviceCacheSnapshot(devices: devices, emulators: emulators)
        guard !isWriting else { return }
        isWriting = true
        let store = cacheStore
        Task {
            while let snapshot = pendingSnapshot {
                pendingSnapshot = nil
                _ = await Task.detached(priority: .utility) { try? store.save(snapshot) }.value
            }
            isWriting = false
        }
    }
}
