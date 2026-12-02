import Foundation

public enum FlutterRunError: Error, Equatable {
    case notRunning
    case requestFailed(String)
    case processExited
}

public actor FlutterRunHandle: RunHandle {
    private enum ProcessOutput: Sendable {
        case data(Data)
        case exit(Int32)
    }

    private static let gracefulStopTimeout: Duration = .seconds(5)

    public nonisolated let events: AsyncStream<RunEvent>
    private let eventContinuation: AsyncStream<RunEvent>.Continuation
    private let process: ChildProcess
    private var splitter = LineSplitter()
    private var appId: String?
    private var webURL: URL?
    private var nextRequestId = 1
    private var pendingRequests: [Int: CheckedContinuation<Void, Error>] = [:]
    private var hasExited = false
    private var stopRequested = false
    private var failureReported = false

    public init(process: ChildProcess) {
        self.process = process
        let (stream, continuation) = AsyncStream.makeStream(of: RunEvent.self, bufferingPolicy: .unbounded)
        events = stream
        eventContinuation = continuation
    }

    public nonisolated var processIdentifier: Int32 {
        process.processIdentifier
    }

    public func start() throws {
        let (output, outputContinuation) = AsyncStream.makeStream(of: ProcessOutput.self, bufferingPolicy: .unbounded)
        try process.start(
            onOutput: { data in outputContinuation.yield(.data(data)) },
            onExit: { status in
                outputContinuation.yield(.exit(status))
                outputContinuation.finish()
            }
        )
        Task {
            for await chunk in output {
                self.consume(chunk)
            }
        }
    }

    public func hotReload() async throws -> Duration {
        try await restart(fullRestart: false)
    }

    public func hotRestart() async throws -> Duration {
        try await restart(fullRestart: true)
    }

    public func stop() async {
        stopRequested = true
        guard !hasExited else { return }
        if let appId {
            let request = MachineRequest.stop(appId: appId, id: takeRequestId())
            try? process.write(try request.encodedLine())
            await process.terminate(grace: Self.gracefulStopTimeout)
        } else {
            await process.terminate(grace: .zero)
        }
    }

    private func restart(fullRestart: Bool) async throws -> Duration {
        guard let appId, !hasExited else { throw FlutterRunError.notRunning }
        let startedAt = ContinuousClock.now
        try await send(.restart(appId: appId, fullRestart: fullRestart, id: takeRequestId()))
        let duration = startedAt.duration(to: .now)
        eventContinuation.yield(.reloaded(duration))
        return duration
    }

    private func send(_ request: MachineRequest) async throws {
        let line = try request.encodedLine()
        try await Signposts.interval(.reloadRoundTrip) {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                pendingRequests[request.id] = continuation
                do {
                    try process.write(line)
                    ReloadTrace.finishRequest()
                } catch {
                    pendingRequests.removeValue(forKey: request.id)
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func takeRequestId() -> Int {
        defer { nextRequestId += 1 }
        return nextRequestId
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

    private func handle(line: String) {
        guard let message = MachineParser.parse(line) else {
            eventContinuation.yield(.log(line))
            return
        }
        switch message {
        case .appStart(let id):
            appId = id
        case .appStarted:
            eventContinuation.yield(.started(url: webURL))
        case .appProgress(let text, let finished):
            if !finished {
                eventContinuation.yield(.progress(text))
            }
        case .webLaunchURL(let url):
            webURL = url
        case .appLog(let text), .daemonLog(let text):
            eventContinuation.yield(.log(text))
        case .appStop(_, let error):
            if let error {
                reportFailure(error)
            }
        case .response(let id, let error):
            resolveRequest(id: id, error: error)
        case .other:
            break
        }
    }

    private func resolveRequest(id: Int, error: String?) {
        guard let continuation = pendingRequests.removeValue(forKey: id) else { return }
        if let error {
            continuation.resume(throwing: FlutterRunError.requestFailed(error))
        } else {
            continuation.resume()
        }
    }

    private func reportFailure(_ summary: String) {
        failureReported = true
        eventContinuation.yield(.failed(summary))
    }

    private func finish(status: Int32) {
        hasExited = true
        for continuation in pendingRequests.values {
            continuation.resume(throwing: FlutterRunError.processExited)
        }
        pendingRequests.removeAll()
        if status != 0 && !stopRequested && !failureReported {
            reportFailure("flutter run exited with code \(status)")
        }
        eventContinuation.yield(.exited(status))
        eventContinuation.finish()
    }
}
