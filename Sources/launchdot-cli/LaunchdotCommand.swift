import ArgumentParser

@main
struct LaunchdotCommand: AsyncParsableCommand {
    static let versionString = "0.1.0"

    static let configuration = CommandConfiguration(
        commandName: "launchdot",
        abstract: "Control Launchdot from the terminal.",
        version: versionString,
        subcommands: []
    )
}
