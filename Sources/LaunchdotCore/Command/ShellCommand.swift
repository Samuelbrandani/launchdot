import Foundation

enum ShellCommandError: Error, Equatable {
    case timedOut
    case failed(status: Int32)
}

enum ShellCommand {
    private static let shell = URL(fileURLWithPath: "/bin/sh")
    private static let eofWait: DispatchTimeInterval = .seconds(1)

    static func output(
        of command: String,
        in directory: URL,
        environment: [String: String],
        timeout: Duration
    ) async throws -> String {
        try Task.checkCancellation()
        let process = Process()
        let pipe = Pipe()
        let collected = LockedData()
        let reachedEndOfOutput = DispatchSemaphore(value: 0)
        let run = ShellRun()

        process.executableURL = shell
        process.arguments = ["-c", command]
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let reader = pipe.fileHandleForReading
        reader.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                reachedEndOfOutput.signal()
            } else {
                collected.append(data)
            }
        }

        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                process.terminationHandler = { finished in
                    let status = finished.terminationStatus
                    DispatchQueue.global(qos: .utility).async {
                        if reachedEndOfOutput.wait(timeout: .now() + eofWait) == .timedOut {
                            reader.readabilityHandler = nil
                            try? reader.close()
                        }
                        continuation.resume(returning: status)
                    }
                }
                do {
                    try process.run()
                } catch {
                    reader.readabilityHandler = nil
                    try? reader.close()
                    continuation.resume(throwing: error)
                    return
                }
                let identifier = process.processIdentifier
                let group = getpgid(identifier) == identifier ? identifier : nil
                run.started(process: identifier, group: group)
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds(of: timeout)) {
                    if process.isRunning { run.stop(because: .timedOut) }
                }
            }
        } onCancel: {
            run.stop(because: .cancelled)
        }

        switch run.stopReason {
        case .cancelled: throw CancellationError()
        case .timedOut: throw ShellCommandError.timedOut
        case nil: break
        }
        guard status == 0 else { throw ShellCommandError.failed(status: status) }
        return String(decoding: collected.value, as: UTF8.self)
    }

    private static func seconds(of duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }
}

private enum ShellStopReason {
    case timedOut
    case cancelled
}

private final class ShellRun: @unchecked Sendable {
    private static let termToKillDelay: DispatchTimeInterval = .seconds(5)

    private let lock = NSLock()
    private var processIdentifier: Int32?
    private var group: Int32?
    private var reason: ShellStopReason?

    var stopReason: ShellStopReason? { lock.withLock { reason } }

    func started(process identifier: Int32, group: Int32?) {
        let pendingStop = lock.withLock { () -> Bool in
            processIdentifier = identifier
            self.group = group
            return reason != nil
        }
        if pendingStop { signalAll() }
    }

    func stop(because stopReason: ShellStopReason) {
        let shouldSignal = lock.withLock { () -> Bool in
            guard reason == nil else { return false }
            reason = stopReason
            return processIdentifier != nil
        }
        if shouldSignal { signalAll() }
    }

    private func signalAll() {
        send(SIGTERM)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.termToKillDelay) { [self] in
            send(SIGKILL)
        }
    }

    private func send(_ signalNumber: Int32) {
        let (identifier, group) = lock.withLock { (processIdentifier, self.group) }
        if let group {
            killpg(group, signalNumber)
        } else if let identifier {
            kill(identifier, signalNumber)
        }
    }
}

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.withLock { data.append(chunk) }
    }

    var value: Data { lock.withLock { data } }
}
