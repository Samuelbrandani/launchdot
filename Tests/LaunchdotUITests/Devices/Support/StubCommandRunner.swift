import Foundation
import LaunchdotCore
@testable import LaunchdotUI

extension CommandOutput {
    static func ok(_ text: String = "") -> CommandOutput {
        CommandOutput(exitCode: 0, standardOutput: Data(text.utf8))
    }

    static func fail(_ message: String) -> CommandOutput {
        CommandOutput(exitCode: 1, standardError: Data(message.utf8))
    }
}

final class StubRunningCommand: RunningCommand, @unchecked Sendable {
    private let lock = NSLock()
    private var interrupted = false

    func interrupt() {
        lock.withLock { interrupted = true }
    }

    func terminate() {}

    func exitCode(within timeout: Duration) async -> Int32? {
        lock.withLock { interrupted } ? 0 : nil
    }
}

final class StubCommandRunner: CommandRunner, @unchecked Sendable {
    typealias Responder = @Sendable (CommandInvocation) -> CommandOutput

    private let lock = NSLock()
    private var recorded: [CommandInvocation] = []
    private let responder: Responder

    init(_ responder: @escaping Responder = { _ in .ok() }) {
        self.responder = responder
    }

    var commandLines: [String] {
        lock.withLock { recorded.map(\.commandLine) }
    }

    func run(_ invocation: CommandInvocation) async throws -> CommandOutput {
        lock.withLock { recorded.append(invocation) }
        let output = responder(invocation)
        if let file = invocation.standardOutputFile {
            try output.standardOutput.write(to: file)
        }
        return output
    }

    func start(_ invocation: CommandInvocation) throws -> any RunningCommand {
        lock.withLock { recorded.append(invocation) }
        return StubRunningCommand()
    }
}

final class RecordingClipboard: ClipboardWriting, @unchecked Sendable {
    private let lock = NSLock()
    private var storedFiles: [URL] = []
    private var storedTexts: [String] = []

    var files: [URL] { lock.withLock { storedFiles } }
    var texts: [String] { lock.withLock { storedTexts } }

    func copyFile(_ url: URL) {
        lock.withLock { storedFiles.append(url) }
    }

    func copyText(_ text: String) {
        lock.withLock { storedTexts.append(text) }
    }
}

extension ToolLocator {
    static var everythingPresent: ToolLocator {
        ToolLocator(environment: ["PATH": "/fake/bin", "HOME": "/Users/test"], isExecutable: { _ in true }, listDirectory: { _ in [] })
    }

    static var nothingPresent: ToolLocator {
        ToolLocator(environment: [:], isExecutable: { _ in false }, listDirectory: { _ in [] })
    }
}
