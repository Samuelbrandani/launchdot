import XCTest
@testable import LaunchdotCore

private final class RecordingRunner: TerminalProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [TerminalCommand] = []
    var sessionList = Data("[]".utf8)

    var commands: [TerminalCommand] { lock.withLock { recorded } }

    func run(_ command: TerminalCommand) throws -> Data {
        lock.withLock { recorded.append(command) }
        return command.arguments.contains("list") ? sessionList : Data()
    }
}

final class TerminalLauncherTests: XCTestCase {
    private let open = URL(fileURLWithPath: "/usr/bin/open")

    private func makeScriptDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-terminal-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func makeFakeXirp() throws -> URL {
        let directory = makeScriptDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let executable = directory.appendingPathComponent("xirp")
        FileManager.default.createFile(atPath: executable.path, contents: Data("#!/bin/sh\n".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return executable
    }

    func testQuotingEscapesSingleQuotes() {
        XCTAssertEqual(ShellQuoting.quoted("/tmp/it's here/x.log"), #"'/tmp/it'\''s here/x.log'"#)
    }

    func testTerminalWritesExecutableScriptAndOpensItInTerminal() throws {
        let runner = RecordingRunner()
        let scripts = makeScriptDirectory()
        let log = URL(fileURLWithPath: "/tmp/logs/demo/abc.log")
        try TerminalLauncher.launch(log, in: .terminal, workingDirectory: nil, runner: runner, scriptDirectory: scripts, xirpCandidates: [])
        let script = scripts.appendingPathComponent("tail-abc.command")
        XCTAssertEqual(runner.commands, [TerminalCommand(executable: open, arguments: ["-a", "Terminal", script.path])])
        XCTAssertEqual(try String(contentsOf: script, encoding: .utf8), "#!/bin/zsh\nexec tail -n 200 -F '/tmp/logs/demo/abc.log'\n")
        let permissions = try FileManager.default.attributesOfItem(atPath: script.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o755)
    }

    func testScriptQuotesPathsWithSpacesAndQuotes() throws {
        let runner = RecordingRunner()
        let scripts = makeScriptDirectory()
        try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/it's here/abc.log"), in: .terminal, workingDirectory: nil, runner: runner, scriptDirectory: scripts, xirpCandidates: [])
        let text = try String(contentsOf: scripts.appendingPathComponent("tail-abc.command"), encoding: .utf8)
        XCTAssertTrue(text.contains(#"'/tmp/it'\''s here/abc.log'"#))
    }

    func testITermOpensTheScriptInITerm() throws {
        let runner = RecordingRunner()
        let scripts = makeScriptDirectory()
        try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .iterm, workingDirectory: nil, runner: runner, scriptDirectory: scripts, xirpCandidates: [])
        XCTAssertEqual(runner.commands.first?.arguments.prefix(2), ["-a", "iTerm"])
    }

    func testGhosttyForwardsTailThroughOpenArgs() throws {
        let runner = RecordingRunner()
        try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .ghostty, workingDirectory: nil, runner: runner, scriptDirectory: makeScriptDirectory(), xirpCandidates: [])
        XCTAssertEqual(runner.commands, [
            TerminalCommand(executable: open, arguments: ["-na", "Ghostty", "--args", "-e", "tail", "-n", "200", "-F", "/tmp/abc.log"])
        ])
    }

    func testXirpPicksTheSessionContainingTheProjectDirectory() throws {
        let runner = RecordingRunner()
        runner.sessionList = Data(#"[{"id":"s1","worktreePath":"/w/other"},{"id":"s2","worktreePath":"/w/proj","status":"running"},{"id":"s3","worktreePath":null}]"#.utf8)
        let xirp = try makeFakeXirp()
        try TerminalLauncher.launch(
            URL(fileURLWithPath: "/tmp/abc.log"), in: .xirp,
            workingDirectory: URL(fileURLWithPath: "/w/proj/packages/app"),
            runner: runner, scriptDirectory: makeScriptDirectory(), xirpCandidates: [xirp]
        )
        XCTAssertEqual(runner.commands, [
            TerminalCommand(executable: xirp, arguments: ["session", "list", "--status", "running", "--json"]),
            TerminalCommand(executable: xirp, arguments: ["session", "new-terminal", "s2", "--name", "Launchdot log", "--command", "tail -n 200 -F '/tmp/abc.log'"])
        ])
    }

    func testXirpFallsBackToFirstRunningSession() throws {
        let runner = RecordingRunner()
        runner.sessionList = Data(#"[{"id":"s1","worktreePath":"/w/other"}]"#.utf8)
        let xirp = try makeFakeXirp()
        try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .xirp, workingDirectory: nil, runner: runner, scriptDirectory: makeScriptDirectory(), xirpCandidates: [xirp])
        XCTAssertEqual(runner.commands.last?.arguments[2], "s1")
    }

    func testXirpWithoutRunningSessionThrows() throws {
        let runner = RecordingRunner()
        let xirp = try makeFakeXirp()
        XCTAssertThrowsError(try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .xirp, workingDirectory: nil, runner: runner, scriptDirectory: makeScriptDirectory(), xirpCandidates: [xirp])) {
            XCTAssertEqual($0 as? TerminalLaunchError, .noXirpSession)
        }
    }

    func testXirpInvalidResponseThrows() throws {
        let runner = RecordingRunner()
        runner.sessionList = Data("not json".utf8)
        let xirp = try makeFakeXirp()
        XCTAssertThrowsError(try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .xirp, workingDirectory: nil, runner: runner, scriptDirectory: makeScriptDirectory(), xirpCandidates: [xirp])) {
            XCTAssertEqual($0 as? TerminalLaunchError, .invalidXirpResponse)
        }
    }

    func testXirpMissingExecutableThrows() {
        XCTAssertThrowsError(try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .xirp, workingDirectory: nil, runner: RecordingRunner(), scriptDirectory: makeScriptDirectory(), xirpCandidates: [URL(fileURLWithPath: "/nonexistent/xirp")])) {
            XCTAssertEqual($0 as? TerminalLaunchError, .executableNotFound("xirp"))
        }
    }
}
