import Foundation

public enum TerminalLaunchError: Error, Equatable, Sendable {
    case executableNotFound(String)
    case launchFailed(String, Int32)
    case noXirpSession
    case invalidXirpResponse
}

struct TerminalCommand: Equatable {
    let executable: URL
    let arguments: [String]
}

protocol TerminalProcessRunning: Sendable {
    func run(_ command: TerminalCommand) throws -> Data
}

struct SystemTerminalRunner: TerminalProcessRunning {
    func run(_ command: TerminalCommand) throws -> Data {
        let process = Process()
        let output = Pipe()
        process.executableURL = command.executable
        process.arguments = command.arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw TerminalLaunchError.launchFailed(command.executable.lastPathComponent, process.terminationStatus)
        }
        return data
    }
}

private struct XirpSessionSummary: Decodable {
    let id: String
    let worktreePath: String?
}

public struct TerminalLauncher: Sendable {
    private static let openExecutable = URL(fileURLWithPath: "/usr/bin/open")
    private static let tailArguments = ["-n", "200", "-F"]
    private static let xirpTerminalName = "Launchdot log"

    private static var defaultScriptDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("launchdot", isDirectory: true)
    }

    private static var defaultXirpCandidates: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appendingPathComponent(".local/bin/xirp"),
            URL(fileURLWithPath: "/usr/local/bin/xirp"),
            URL(fileURLWithPath: "/opt/homebrew/bin/xirp")
        ]
    }

    public static func tail(_ file: URL, in app: TerminalApp) throws {
        try tail(file, in: app, workingDirectory: nil)
    }

    public static func tail(_ file: URL, in app: TerminalApp, workingDirectory: URL?) throws {
        try launch(
            file, in: app, workingDirectory: workingDirectory,
            runner: SystemTerminalRunner(),
            scriptDirectory: defaultScriptDirectory,
            xirpCandidates: defaultXirpCandidates
        )
    }

    static func launch(
        _ file: URL,
        in app: TerminalApp,
        workingDirectory: URL?,
        runner: any TerminalProcessRunning,
        scriptDirectory: URL,
        xirpCandidates: [URL]
    ) throws {
        switch app {
        case .terminal:
            try openScript(for: file, withApplication: "Terminal", runner: runner, scriptDirectory: scriptDirectory)
        case .iterm:
            try openScript(for: file, withApplication: "iTerm", runner: runner, scriptDirectory: scriptDirectory)
        case .ghostty:
            let arguments = ["-na", "Ghostty", "--args", "-e", "tail"] + tailArguments + [file.path]
            _ = try runner.run(TerminalCommand(executable: openExecutable, arguments: arguments))
        case .xirp:
            try openInXirp(file, workingDirectory: workingDirectory, runner: runner, candidates: xirpCandidates)
        }
    }

    private static func openScript(for file: URL, withApplication application: String, runner: any TerminalProcessRunning, scriptDirectory: URL) throws {
        try FileManager.default.createDirectory(at: scriptDirectory, withIntermediateDirectories: true)
        let name = "tail-\(file.deletingPathExtension().lastPathComponent).command"
        let script = scriptDirectory.appendingPathComponent(name)
        let contents = "#!/bin/zsh\nexec tail \(tailArguments.joined(separator: " ")) \(ShellQuoting.quoted(file.path))\n"
        try contents.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        _ = try runner.run(TerminalCommand(executable: openExecutable, arguments: ["-a", application, script.path]))
    }

    private static func openInXirp(_ file: URL, workingDirectory: URL?, runner: any TerminalProcessRunning, candidates: [URL]) throws {
        guard let xirp = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            throw TerminalLaunchError.executableNotFound("xirp")
        }
        let listing = try runner.run(TerminalCommand(executable: xirp, arguments: ["session", "list", "--status", "running", "--json"]))
        guard let sessions = try? JSONDecoder().decode([XirpSessionSummary].self, from: listing) else {
            throw TerminalLaunchError.invalidXirpResponse
        }
        guard let session = pick(from: sessions, workingDirectory: workingDirectory) else {
            throw TerminalLaunchError.noXirpSession
        }
        let command = "tail \(tailArguments.joined(separator: " ")) \(ShellQuoting.quoted(file.path))"
        let arguments = ["session", "new-terminal", session.id, "--name", xirpTerminalName, "--command", command]
        _ = try runner.run(TerminalCommand(executable: xirp, arguments: arguments))
    }

    private static func pick(from sessions: [XirpSessionSummary], workingDirectory: URL?) -> XirpSessionSummary? {
        if let workingDirectory {
            let path = workingDirectory.standardizedFileURL.path
            let match = sessions.first { session in
                guard let worktree = session.worktreePath else { return false }
                return path == worktree || path.hasPrefix(worktree + "/")
            }
            if let match { return match }
        }
        return sessions.first
    }
}
