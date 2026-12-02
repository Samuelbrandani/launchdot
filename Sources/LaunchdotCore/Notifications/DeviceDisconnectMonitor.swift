import Foundation
import Observation

public struct LiveDeviceUse: Equatable, Sendable {
    public let sessionID: UUID
    public let deviceID: String

    public init(sessionID: UUID, deviceID: String) {
        self.sessionID = sessionID
        self.deviceID = deviceID
    }
}

public enum DeviceDisconnectDetector {
    public static func disconnectedSessions(previous: [Device], current: [Device], live: [LiveDeviceUse]) -> [UUID] {
        let previousIDs = Set(previous.map(\.id))
        let currentIDs = Set(current.map(\.id))
        return live
            .filter { previousIDs.contains($0.deviceID) && !currentIDs.contains($0.deviceID) }
            .map(\.sessionID)
    }
}

@MainActor
public final class DeviceDisconnectMonitor {
    private let readDevices: @MainActor () -> [Device]
    private let sessions: SessionStore
    private let notifier: SessionNotifier
    private var previous: [Device] = []
    private var isRunning = false

    public init(readDevices: @escaping @MainActor () -> [Device], sessions: SessionStore, notifier: SessionNotifier) {
        self.readDevices = readDevices
        self.sessions = sessions
        self.notifier = notifier
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        previous = readDevices()
        observe()
    }

    public func stop() {
        isRunning = false
    }

    private func observe() {
        withObservationTracking {
            _ = readDevices()
        } onChange: { [weak self] in
            Task { @MainActor in self?.devicesChanged() }
        }
    }

    private func devicesChanged() {
        guard isRunning else { return }
        let current = readDevices()
        let live = sessions.sessions
            .filter { $0.status.isLive }
            .map { LiveDeviceUse(sessionID: $0.id, deviceID: $0.device.id) }
        let lost = Set(DeviceDisconnectDetector.disconnectedSessions(previous: previous, current: current, live: live))
        for session in sessions.sessions where lost.contains(session.id) {
            notifier.deviceDisconnected(for: session)
        }
        previous = current
        observe()
    }
}
