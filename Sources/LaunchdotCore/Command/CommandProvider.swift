import Foundation

public enum CommandProviderError: Error, Equatable {
    case noRunCommand(DevicePlatform)
    case deviceCommandFailed(command: String, status: Int32)
    case deviceCommandTimedOut(command: String)
}

public struct CommandProvider: Provider {
    private static let shell = URL(fileURLWithPath: "/bin/sh")
    private static let terminalTypeKey = "TERM"
    private static let terminalType = "xterm-256color"

    public let kind: ProviderKind = .command
    public let config: CommandProviderConfig
    let environment: [String: String]

    public init(config: CommandProviderConfig, environment: [String: String]) {
        self.config = config
        self.environment = environment
    }

    public func run(project: Project, target: Target, device: Device) async throws -> any RunHandle {
        let resolved = try config.resolved()
        guard let template = resolved.run.command(for: device.platform) else {
            throw CommandProviderError.noRunCommand(device.platform)
        }
        let command = CommandTemplate.render(template, device: device, port: target.webPort)
        let process = ChildProcess(
            executable: Self.shell,
            arguments: ["-c", command],
            workingDirectory: project.runDirectory,
            environment: environment.merging([Self.terminalTypeKey: Self.terminalType]) { current, _ in current },
            usePseudoTerminal: true
        )
        let handle = try CommandRunHandle(
            process: process,
            command: command,
            keys: resolved.keys,
            readyPattern: resolved.readyPattern
        )
        try await handle.start()
        return handle
    }
}
