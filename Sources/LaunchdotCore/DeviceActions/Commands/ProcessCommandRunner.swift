import Foundation

public struct ProcessCommandRunner: CommandRunner {
    private static let ignoreBrokenPipe: Void = {
        _ = signal(SIGPIPE, SIG_IGN)
    }()

    private static let outputDrainGrace: DispatchTimeInterval = .seconds(1)

    private let environment: [String: String]

    public init(environment: [String: String]) {
        _ = Self.ignoreBrokenPipe
        self.environment = environment
    }

    public func run(_ invocation: CommandInvocation) async throws -> CommandOutput {
        let process = makeProcess(for: invocation)
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        let outputCollector = OutputCollector()
        let errorCollector = OutputCollector()
        var outputFile: FileHandle?
        defer { try? outputFile?.close() }

        process.standardInput = inputPipe
        process.standardError = errorPipe
        errorCollector.attach(to: errorPipe.fileHandleForReading)
        if let fileURL = invocation.standardOutputFile {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: fileURL)
            outputFile = handle
            process.standardOutput = handle
        } else {
            process.standardOutput = outputPipe
            outputCollector.attach(to: outputPipe.fileHandleForReading)
        }

        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { finished in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(returning: CommandOutput(
                        exitCode: finished.terminationStatus,
                        standardOutput: outputCollector.finish(waiting: Self.outputDrainGrace),
                        standardError: errorCollector.finish(waiting: Self.outputDrainGrace)
                    ))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: CommandError.launchFailed(executable: invocation.executable.path, reason: "\(error)"))
                return
            }
            if let input = invocation.standardInput {
                try? inputPipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            }
            try? inputPipe.fileHandleForWriting.close()
        }
    }

    public func start(_ invocation: CommandInvocation) throws -> any RunningCommand {
        let process = makeProcess(for: invocation)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw CommandError.launchFailed(executable: invocation.executable.path, reason: "\(error)")
        }
        return ProcessRunningCommand(process: process)
    }

    private func makeProcess(for invocation: CommandInvocation) -> Process {
        let process = Process()
        process.executableURL = invocation.executable
        process.arguments = invocation.arguments
        process.environment = environment
        return process
    }
}

private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let reachedEndOfOutput = DispatchSemaphore(value: 0)
    private var collected = Data()
    private var isAttached = false

    func attach(to handle: FileHandle) {
        isAttached = true
        handle.readabilityHandler = { [self] readable in
            let chunk = readable.availableData
            if chunk.isEmpty {
                readable.readabilityHandler = nil
                reachedEndOfOutput.signal()
            } else {
                lock.withLock { collected.append(chunk) }
            }
        }
    }

    func finish(waiting grace: DispatchTimeInterval) -> Data {
        guard isAttached else { return Data() }
        _ = reachedEndOfOutput.wait(timeout: .now() + grace)
        return lock.withLock { collected }
    }
}

private final class ProcessRunningCommand: RunningCommand, @unchecked Sendable {
    private static let pollInterval: Duration = .milliseconds(25)
    private static let terminateToKillDelay: Duration = .seconds(5)

    private let process: Process

    init(process: Process) {
        self.process = process
    }

    func interrupt() {
        guard process.isRunning else { return }
        kill(process.processIdentifier, SIGINT)
    }

    func terminate() {
        guard process.isRunning else { return }
        process.terminate()
        Task { [self] in
            if await exitCode(within: Self.terminateToKillDelay) == nil {
                kill(process.processIdentifier, SIGKILL)
            }
        }
    }

    func exitCode(within timeout: Duration) async -> Int32? {
        let deadline = ContinuousClock.now + timeout
        while process.isRunning {
            if ContinuousClock.now >= deadline { return nil }
            try? await Task.sleep(for: Self.pollInterval)
        }
        return process.terminationStatus
    }
}
