import Foundation

public struct ControlSources: Sendable {
    public var projects: @Sendable () async -> [DetectedProject]
    public var devices: @Sendable () async -> [Device]
    public var provider: @Sendable (Project) async throws -> (any Provider)?
    public var lastSelection: @Sendable (Project) -> LastSelection?
    public var rememberSelection: @Sendable (Project, Target, Device) -> Void
    public var activeSessionID: @MainActor @Sendable () -> UUID?
    public var supports: @Sendable (DeviceAction, Device) -> Bool
    public var perform: @Sendable (DeviceAction, Device) async throws -> DeviceActionResult

    public init(
        projects: @escaping @Sendable () async -> [DetectedProject],
        devices: @escaping @Sendable () async -> [Device],
        provider: @escaping @Sendable (Project) async throws -> (any Provider)?,
        lastSelection: @escaping @Sendable (Project) -> LastSelection?,
        rememberSelection: @escaping @Sendable (Project, Target, Device) -> Void,
        activeSessionID: @escaping @MainActor @Sendable () -> UUID?,
        supports: @escaping @Sendable (DeviceAction, Device) -> Bool,
        perform: @escaping @Sendable (DeviceAction, Device) async throws -> DeviceActionResult
    ) {
        self.projects = projects
        self.devices = devices
        self.provider = provider
        self.lastSelection = lastSelection
        self.rememberSelection = rememberSelection
        self.activeSessionID = activeSessionID
        self.supports = supports
        self.perform = perform
    }
}
