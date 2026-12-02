import ArgumentParser
import Foundation
import LaunchdotCore

struct Projects: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "List projects and their targets.")

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.listProjects, output: output)
    }
}

struct Devices: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "List devices, emulators and simulators.")

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.listDevices, output: output)
    }
}

struct Sessions: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "List run sessions.")

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.listSessions, output: output)
    }
}

struct Run: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Start a session. Defaults to the project in the current directory and the last used target and device.")

    @Argument(help: "Project name or path.")
    var project: String?

    @Option(name: .shortAndLong, help: "Target name.")
    var target: String?

    @Option(name: .shortAndLong, help: "Device id or name (must be booted).")
    var device: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        var parameters = RunParameters(target: target, device: device, workingDirectory: CLIRunner.currentDirectory)
        if let project {
            if let path = PathMatching.absolutePathIfPathLike(project, relativeTo: CLIRunner.currentDirectory) {
                parameters.workingDirectory = path
            } else {
                parameters.project = project
            }
        }
        try await CLIRunner.execute(.run(parameters), output: output)
    }
}

struct Reload: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Hot reload a session.")

    @Argument(help: "Session id or prefix. Defaults to the active session.")
    var session: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.hotReload(SessionParameters(session: session)), output: output)
    }
}

struct Restart: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Hot restart a session.")

    @Argument(help: "Session id or prefix. Defaults to the active session.")
    var session: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.hotRestart(SessionParameters(session: session)), output: output)
    }
}

struct Stop: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Stop a session.")

    @Argument(help: "Session id or prefix. Defaults to the active session.")
    var session: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.stop(SessionParameters(session: session)), output: output)
    }
}

struct Log: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Print the tail of a session log. The cursor for --since is printed on stderr.")

    @Argument(help: "Session id or prefix. Defaults to the active session.")
    var session: String?

    @Option(name: [.customShort("n"), .long], help: "Number of lines (at most 2000).")
    var lines: Int?

    @Option(help: "Only lines after this cursor.")
    var since: Int?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        let parameters = ReadLogParameters(session: session, lines: lines, since: since)
        try await CLIRunner.execute(.readLog(parameters), output: output)
    }
}

struct Screenshot: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Take a screenshot and print the saved file path.")

    @Argument(help: "Device id or name. Defaults to the active session's device.")
    var device: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.screenshot(DeviceParameters(device: device)), output: output)
    }
}

struct Link: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Open a deep link on a device.")

    @Argument(help: "The URL to open.")
    var url: String

    @Argument(help: "Device id or name. Defaults to the active session's device.")
    var device: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.openDeepLink(DeepLinkParameters(url: url, device: device)), output: output)
    }
}

struct Boot: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Boot an emulator or simulator.")

    @Argument(help: "Device id or name.")
    var device: String

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.bootDevice(BootParameters(device: device)), output: output)
    }
}

struct Mcp: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Run the MCP server over stdio for coding agents.")

    func run() async throws {
        let server = MCPServer(
            transport: CLIRunner.makeConnector(),
            workingDirectory: CLIRunner.currentDirectory,
            version: LaunchdotCommand.versionString
        )
        while let line = readLine(strippingNewline: true) {
            guard !line.isEmpty, let reply = await server.handle(line: line) else { continue }
            StandardStream.output.write(reply)
        }
    }
}
