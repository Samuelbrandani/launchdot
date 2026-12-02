import Foundation
@testable import LaunchdotCore

extension CommandOutput {
    static func success(_ text: String = "") -> CommandOutput {
        CommandOutput(exitCode: 0, standardOutput: Data(text.utf8))
    }

    static func success(data: Data) -> CommandOutput {
        CommandOutput(exitCode: 0, standardOutput: data)
    }

    static func failure(_ code: Int32 = 1, _ message: String) -> CommandOutput {
        CommandOutput(exitCode: code, standardError: Data(message.utf8))
    }
}

final class FakeRunningCommand: RunningCommand, @unchecked Sendable {
    let interruptCount = LockedValue(0)
    let terminateCount = LockedValue(0)
    private let earlyExit: Int32?

    init(earlyExit: Int32? = nil) {
        self.earlyExit = earlyExit
    }

    func interrupt() {
        interruptCount.mutate { $0 += 1 }
    }

    func terminate() {
        terminateCount.mutate { $0 += 1 }
    }

    func exitCode(within timeout: Duration) async -> Int32? {
        if let earlyExit { return earlyExit }
        return interruptCount.value > 0 ? 0 : nil
    }
}

final class ScriptedCommandRunner: CommandRunner, @unchecked Sendable {
    typealias Responder = @Sendable (CommandInvocation) -> CommandOutput

    let invocations = LockedValue<[CommandInvocation]>([])
    let started = LockedValue<[FakeRunningCommand]>([])
    private let responder: Responder
    private let startedEarlyExit: Int32?

    init(startedEarlyExit: Int32? = nil, _ responder: @escaping Responder = { _ in .success() }) {
        self.startedEarlyExit = startedEarlyExit
        self.responder = responder
    }

    var commandLines: [String] {
        invocations.value.map(\.commandLine)
    }

    func run(_ invocation: CommandInvocation) async throws -> CommandOutput {
        invocations.mutate { $0.append(invocation) }
        let output = responder(invocation)
        if let file = invocation.standardOutputFile {
            try output.standardOutput.write(to: file)
        }
        return output
    }

    func start(_ invocation: CommandInvocation) throws -> any RunningCommand {
        invocations.mutate { $0.append(invocation) }
        let command = FakeRunningCommand(earlyExit: startedEarlyExit)
        started.mutate { $0.append(command) }
        return command
    }
}
