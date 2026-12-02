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
        let process = Process()
        let pipe = Pipe()
        let collected = LockedData()
        let reachedEndOfOutput = DispatchSemaphore(value: 0)
        let didTimeOut = LockedFlag()

        process.executableURL = shell
        process.arguments = ["-c", command]
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                reachedEndOfOutput.signal()
            } else {
                collected.append(data)
            }
        }

        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { finished in
                DispatchQueue.global(qos: .utility).async {
                    _ = reachedEndOfOutput.wait(timeout: .now() + eofWait)
                    continuation.resume(returning: finished.terminationStatus)
                }
            }
            do {
                try process.run()
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: error)
                return
            }
            let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds) {
                if process.isRunning {
                    didTimeOut.set()
                    process.terminate()
                }
            }
        }

        if didTimeOut.value { throw ShellCommandError.timedOut }
        guard status == 0 else { throw ShellCommandError.failed(status: status) }
        return String(decoding: collected.value, as: UTF8.self)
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

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func set() {
        lock.withLock { flag = true }
    }

    var value: Bool { lock.withLock { flag } }
}
