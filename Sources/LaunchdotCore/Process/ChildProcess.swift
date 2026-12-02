import Foundation

public final class ChildProcess: @unchecked Sendable {
    private static let ignoreBrokenPipe: Void = {
        _ = signal(SIGPIPE, SIG_IGN)
    }()

    private static let eofWaitAfterExit: DispatchTimeInterval = .seconds(1)
    private static let termToKillDelay: Duration = .seconds(5)
    private static let exitPollInterval: Duration = .milliseconds(25)
    private static let killWait: Duration = .seconds(1)

    private let process = Process()
    private let inputPipe: Pipe?
    private let outputPipe: Pipe?
    private let writeLock = NSLock()
    private let stateLock = NSLock()
    private let usePseudoTerminal: Bool
    private var terminal: PseudoTerminal?
    private var ownsProcessGroup = false

    public init(
        executable: URL,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String],
        usePseudoTerminal: Bool = false
    ) {
        _ = Self.ignoreBrokenPipe
        self.usePseudoTerminal = usePseudoTerminal
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        process.environment = environment
        if usePseudoTerminal {
            inputPipe = nil
            outputPipe = nil
        } else {
            let input = Pipe()
            let output = Pipe()
            inputPipe = input
            outputPipe = output
            process.standardInput = input
            process.standardOutput = output
            process.standardError = output
        }
    }

    public var processIdentifier: Int32 { process.processIdentifier }

    public var isRunning: Bool { process.isRunning }

    public func start(
        onOutput: @escaping @Sendable (Data) -> Void,
        onExit: @escaping @Sendable (Int32) -> Void
    ) throws {
        let reachedEndOfOutput = DispatchSemaphore(value: 0)
        let pseudoTerminal = try makePseudoTerminalIfNeeded()
        if let pseudoTerminal {
            let slave = pseudoTerminal.slaveHandle
            process.standardInput = slave
            process.standardOutput = slave
            process.standardError = slave
            pseudoTerminal.beginReading(onOutput: onOutput, onEnd: { reachedEndOfOutput.signal() })
        } else if let outputPipe {
            outputPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    reachedEndOfOutput.signal()
                } else {
                    onOutput(data)
                }
            }
        }
        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            DispatchQueue.global(qos: .utility).async {
                _ = reachedEndOfOutput.wait(timeout: .now() + Self.eofWaitAfterExit)
                onExit(status)
            }
        }
        do {
            try process.run()
        } catch {
            pseudoTerminal?.shutDown()
            throw error
        }
        if let pseudoTerminal {
            pseudoTerminal.closeSlave()
            let leadsOwnGroup = getpgid(process.processIdentifier) == process.processIdentifier
            stateLock.withLock { ownsProcessGroup = leadsOwnGroup }
        }
    }

    public func write(_ text: String) throws {
        let data = Data(text.utf8)
        if usePseudoTerminal {
            guard let terminal = stateLock.withLock({ terminal }) else { throw ChildProcessError.notStarted }
            try terminal.write(data)
        } else if let inputPipe {
            try writeLock.withLock {
                try inputPipe.fileHandleForWriting.write(contentsOf: data)
            }
        }
    }

    public func terminate(grace: Duration) async {
        await stopLeader(grace: grace)
        await reapProcessGroup()
    }

    private func stopLeader(grace: Duration) async {
        guard process.isRunning else { return }
        if await waitForExit(upTo: grace) { return }
        send(SIGTERM)
        if await waitForExit(upTo: Self.termToKillDelay) { return }
        send(SIGKILL)
        _ = await waitForExit(upTo: Self.killWait)
    }

    private var leadsOwnGroup: Bool {
        stateLock.withLock { ownsProcessGroup }
    }

    private func send(_ signalNumber: Int32) {
        guard process.isRunning else { return }
        let identifier = process.processIdentifier
        if leadsOwnGroup {
            killpg(identifier, signalNumber)
        } else {
            kill(identifier, signalNumber)
        }
    }

    private func reapProcessGroup() async {
        guard leadsOwnGroup, process.processIdentifier > 0 else { return }
        let group = process.processIdentifier
        guard killpg(group, SIGTERM) == 0 else { return }
        if await waitForGroupToEmpty(group, upTo: Self.termToKillDelay) { return }
        killpg(group, SIGKILL)
        _ = await waitForGroupToEmpty(group, upTo: Self.killWait)
    }

    private func waitForGroupToEmpty(_ group: Int32, upTo timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while killpg(group, 0) == 0 {
            if ContinuousClock.now >= deadline { return false }
            try? await Task.sleep(for: Self.exitPollInterval)
        }
        return true
    }

    private func makePseudoTerminalIfNeeded() throws -> PseudoTerminal? {
        guard usePseudoTerminal else { return nil }
        let created = try PseudoTerminal()
        stateLock.withLock { terminal = created }
        return created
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
