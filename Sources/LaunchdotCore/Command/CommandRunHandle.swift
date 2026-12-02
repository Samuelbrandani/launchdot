import Foundation

public enum CommandKeyAction: String, Sendable {
    case reload
    case restart
}

public enum CommandRunError: Error, Equatable {
    case notRunning
    case notReady
    case keyNotConfigured(CommandKeyAction)
}

public actor CommandRunHandle: RunHandle {
    private enum ProcessOutput: Sendable {
        case data(Data)
        case exit(Int32)
    }

    private enum Phase {
        case building
        case running
        case exited
    }

    private static let gracefulStopTimeout: Duration = .seconds(3)

    public nonisolated let events: AsyncStream<RunEvent>
    private let eventContinuation: AsyncStream<RunEvent>.Continuation
    private let process: ChildProcess
    private let command: String
    private let keys: ResolvedKeys
    private let ready: ReadyMatcher?
    private var splitter = LineSplitter()
    private var phase = Phase.building
    private var stopRequested = false

    init(process: ChildProcess, command: String, keys: ResolvedKeys, readyPattern: String?) throws {
        self.process = process
        self.command = command
        self.keys = keys
        ready = try readyPattern.map(ReadyMatcher.init(pattern:))
        let (stream, continuation) = AsyncStream.makeStream(of: RunEvent.self, bufferingPolicy: .unbounded)
        events = stream
        eventContinuation = continuation
    }

    public nonisolated var processIdentifier: Int32 {
        process.processIdentifier
    }

    func start() throws {
        let (output, outputContinuation) = AsyncStream.makeStream(of: ProcessOutput.self, bufferingPolicy: .unbounded)
        eventContinuation.yield(.progress("Running \(command)"))
        try process.start(
            onOutput: { data in outputContinuation.yield(.data(data)) },
            onExit: { status in
                outputContinuation.yield(.exit(status))
                outputContinuation.finish()
            }
        )
        if ready == nil {
            phase = .running
            eventContinuation.yield(.started(url: nil))
        }
        Task {
            for await chunk in output {
                self.consume(chunk)
            }
        }
    }

    public func hotReload() async throws -> Duration {
        try send(keys.reload, action: .reload)
    }

    public func hotRestart() async throws -> Duration {
        try send(keys.restart, action: .restart)
    }

    public func stop() async {
        stopRequested = true
        guard phase != .exited else { return }
        try? process.write(keys.stop.text)
        await process.terminate(grace: Self.gracefulStopTimeout)
    }

    private func send(_ key: KeySequence?, action: CommandKeyAction) throws -> Duration {
        switch phase {
        case .exited: throw CommandRunError.notRunning
        case .building: throw CommandRunError.notReady
        case .running: break
        }
        guard let key else { throw CommandRunError.keyNotConfigured(action) }
        try process.write(key.text)
        eventContinuation.yield(.reloaded(.zero))
        return .zero
    }

    private func consume(_ output: ProcessOutput) {
        switch output {
        case .data(let data):
            splitter.append(data).forEach(handle(line:))
        case .exit(let status):
            splitter.flush().forEach(handle(line:))
            finish(status: status)
        }
    }

    private func handle(line rawLine: String) {
        let line = TerminalText.clean(rawLine)
        if line.isEmpty && !rawLine.isEmpty { return }
        eventContinuation.yield(.log(line))
        guard phase == .building, let match = ready?.match(in: line) else { return }
        phase = .running
        eventContinuation.yield(.started(url: match.url))
    }

    private func finish(status: Int32) {
        phase = .exited
        if status != 0 && !stopRequested {
            eventContinuation.yield(.failed("Command exited with code \(status)"))
        }
        eventContinuation.yield(.exited(status))
        eventContinuation.finish()
    }
}
