import Foundation

struct ToolInvoker: Sendable {
    let runner: any CommandRunner
    let locator: ToolLocator

    func invocation(_ tool: ExternalTool, _ arguments: [String], input: String? = nil, outputFile: URL? = nil) throws -> CommandInvocation {
        guard let executable = locator.locate(tool) else {
            throw DeviceActionError.toolMissing(tool)
        }
        return CommandInvocation(executable: executable, arguments: arguments, standardInput: input, standardOutputFile: outputFile)
    }

    @discardableResult
    func run(_ tool: ExternalTool, _ arguments: [String], input: String? = nil, outputFile: URL? = nil) async throws -> CommandOutput {
        let output = try await runner.run(invocation(tool, arguments, input: input, outputFile: outputFile))
        guard output.isSuccess else {
            throw DeviceActionError.commandFailed(tool: tool, exitCode: output.exitCode, message: output.diagnostic)
        }
        return output
    }

    @discardableResult
    func runAllowingFailure(_ tool: ExternalTool, _ arguments: [String]) async throws -> CommandOutput {
        try await runner.run(invocation(tool, arguments))
    }

    func start(_ tool: ExternalTool, _ arguments: [String]) throws -> any RunningCommand {
        try runner.start(invocation(tool, arguments))
    }
}
