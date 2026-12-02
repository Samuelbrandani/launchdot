import ArgumentParser

@main
struct LaunchdotCommand: AsyncParsableCommand {
    static let versionString = "0.1.0"

    static let configuration = CommandConfiguration(
        commandName: "launchdot",
        abstract: "Control Launchdot from the terminal.",
        version: versionString,
        subcommands: [
            Projects.self, Devices.self, Sessions.self, Run.self,
            Reload.self, Restart.self, Stop.self, Log.self,
            Screenshot.self, Link.self, Boot.self, Mcp.self
        ]
    )
}
