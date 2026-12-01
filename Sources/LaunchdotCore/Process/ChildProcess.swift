import Foundation

public final class ChildProcess: @unchecked Sendable {
    private static let ignoreBrokenPipe: Void = {
        _ = signal(SIGPIPE, SIG_IGN)
    }()

    private static let eofWaitAfterExit: DispatchTimeInterval = .seconds(1)
    private static let termToKillDelay: Duration = .seconds(5)
    private static let exitPollInterval: Duration = .milliseconds(25)

    private let process = Process()
    private let inputPipe = Pipe()
    private let outputPipe = Pipe()
    private let writeLock = NSLock()

    public init(executable: URL, arguments: [String], workingDirectory: URL, environment: [String: String]) {
        _ = Self.ignoreBrokenPipe
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        process.environment = environment
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = outputPipe
    }

    public var processIdentifier: Int32 { process.processIdentifier }

    public var isRunning: Bool { process.isRunning }

    public func start(
        onOutput: @escaping @Sendable (Data) -> Void,
        onExit: @escaping @Sendable (Int32) -> Void
    ) throws {
        let reachedEndOfOutput = DispatchSemaphore(value: 0)
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                reachedEndOfOutput.signal()
            } else {
                onOutput(data)
            }
        }
        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            DispatchQueue.global(qos: .utility).async {
                _ = reachedEndOfOutput.wait(timeout: .now() + Self.eofWaitAfterExit)
                onExit(status)
            }
        }
        try process.run()
    }

    public func write(_ text: String) throws {
        try writeLock.withLock {
            try inputPipe.fileHandleForWriting.write(contentsOf: Data(text.utf8))
        }
    }

    public func terminate(grace: Duration) async {
        if await waitForExit(upTo: grace) { return }
        process.terminate()
        if await waitForExit(upTo: Self.termToKillDelay) { return }
        kill(process.processIdentifier, SIGKILL)
        _ = await waitForExit(upTo: .seconds(1))
    }

    private func waitForExit(upTo timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while process.isRunning {
            if ContinuousClock.now >= deadline { return false }
            try? await Task.sleep(for: Self.exitPollInterval)
        }
        return true
    }
}
