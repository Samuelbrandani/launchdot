import Foundation

public struct CommandInvocation: Equatable, Sendable {
    public let executable: URL
    public let arguments: [String]
    public let standardInput: String?
    public let standardOutputFile: URL?

    public init(executable: URL, arguments: [String], standardInput: String? = nil, standardOutputFile: URL? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.standardInput = standardInput
        self.standardOutputFile = standardOutputFile
    }

    public var commandLine: String {
        ([executable.lastPathComponent] + arguments).joined(separator: " ")
    }
}

public struct CommandOutput: Equatable, Sendable {
    public let exitCode: Int32
    public let standardOutput: Data
    public let standardError: Data

    public init(exitCode: Int32, standardOutput: Data = Data(), standardError: Data = Data()) {
        self.exitCode = exitCode
        self.standardOutput = standardOutput
        self.standardError = standardError
    }

    public var isSuccess: Bool { exitCode == 0 }

    public var text: String { String(decoding: standardOutput, as: UTF8.self) }

    public var errorText: String { String(decoding: standardError, as: UTF8.self) }

    public var diagnostic: String {
        let error = errorText.trimmingCharacters(in: .whitespacesAndNewlines)
        return error.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : error
    }
}

public enum CommandError: Error, Equatable, Sendable {
    case launchFailed(executable: String, reason: String)
}

public protocol RunningCommand: Sendable {
    func interrupt()
    func terminate()
    func exitCode(within timeout: Duration) async -> Int32?
}

public protocol CommandRunner: Sendable {
    func run(_ invocation: CommandInvocation) async throws -> CommandOutput
    func start(_ invocation: CommandInvocation) throws -> any RunningCommand
}
