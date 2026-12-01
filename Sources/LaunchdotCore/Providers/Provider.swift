public protocol RunHandle: AnyObject, Sendable {
    var events: AsyncStream<RunEvent> { get }
    func hotReload() async throws -> Duration
    func hotRestart() async throws -> Duration
    func stop() async
}

public protocol Provider: Sendable {
    var kind: ProviderKind { get }
    func run(project: Project, target: Target, device: Device) async throws -> any RunHandle
}
