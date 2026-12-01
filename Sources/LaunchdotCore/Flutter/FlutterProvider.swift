import Foundation

public struct FlutterProvider: Provider {
    private static let launcher = URL(fileURLWithPath: "/usr/bin/env")

    public let kind: ProviderKind = .flutter
    private let environment: [String: String]
    private let invocation: [String]?

    public init(environment: [String: String], invocation: [String]? = nil) {
        self.environment = environment
        self.invocation = invocation
    }

    public func run(project: Project, target: Target, device: Device) async throws -> any RunHandle {
        let command = FlutterCommandBuilder.run(project: project, target: target, device: device, invocation: invocation)
        let process = ChildProcess(
            executable: Self.launcher,
            arguments: command.arguments,
            workingDirectory: command.workingDirectory,
            environment: environment
        )
        let handle = FlutterRunHandle(process: process)
        try await handle.start()
        return handle
    }
}
