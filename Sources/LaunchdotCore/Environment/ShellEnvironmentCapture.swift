import Foundation

public enum ShellCaptureError: Error, Equatable {
    case launchFailed
    case timedOut
    case markerMissing
}

enum ShellEnvironmentParser {
    static let beginMarker = "__LAUNCHDOT_ENV_BEGIN__"

    static func parse(_ output: Data) -> [String: String]? {
        guard let markerRange = output.range(of: Data(beginMarker.utf8), options: .backwards) else { return nil }
        var environment: [String: String] = [:]
        for record in output[markerRange.upperBound...].split(separator: 0) {
            let text = String(decoding: record, as: UTF8.self)
            guard let separator = text.firstIndex(of: "="), separator != text.startIndex else { continue }
            environment[String(text[..<separator])] = String(text[text.index(after: separator)...])
        }
        return environment.isEmpty ? nil : environment
    }
}

private final class CapturedBytes: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes = Data()

    func append(_ data: Data) {
        lock.withLock { bytes.append(data) }
    }

    var value: Data {
        lock.withLock { bytes }
    }
}

private final class TimeoutKillSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private let process: ChildProcess
    private var timedOut = false
    private var launched = false

    init(process: ChildProcess) {
        self.process = process
    }

    func markLaunched() {
        lock.withLock {
            launched = true
            if timedOut { killIfAlive() }
        }
    }

    func markTimedOut() {
        lock.withLock {
            timedOut = true
            if launched { killIfAlive() }
        }
    }

    private func killIfAlive() {
        let pid = process.processIdentifier
        guard pid > 0, process.isRunning else { return }
        kill(pid, SIGKILL)
    }
}

public struct ShellEnvironmentCapture: Sendable {
    private enum Outcome: Sendable {
        case exited
        case timedOut
        case launchFailed
    }

    private static let shellArguments = ["-ilc"]
    private static let script = "printf '%s' '\(ShellEnvironmentParser.beginMarker)'; env -0"

    public static func capture(shell: String, timeout: Duration) async throws -> [String: String] {
        try await capture(shell: shell, timeout: timeout, beforeLaunch: {})
    }

    static func capture(
        shell: String,
        timeout: Duration,
        beforeLaunch: @escaping @Sendable () async -> Void
    ) async throws -> [String: String] {
        let signpost = Signposts.begin(.environmentCapture)
        defer { Signposts.end(signpost) }
        let collected = CapturedBytes()
        let process = ChildProcess(
            executable: URL(fileURLWithPath: shell),
            arguments: shellArguments + [script],
            workingDirectory: FileManager.default.homeDirectoryForCurrentUser,
            environment: ProcessInfo.processInfo.environment
        )
        let killSwitch = TimeoutKillSwitch(process: process)
        let outcome = await withTaskGroup(of: Outcome.self) { group in
            group.addTask {
                await beforeLaunch()
                return await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
                    do {
                        try process.start(
                            onOutput: { collected.append($0) },
                            onExit: { _ in continuation.resume(returning: .exited) }
                        )
                        killSwitch.markLaunched()
                    } catch {
                        continuation.resume(returning: .launchFailed)
                    }
                }
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return .timedOut
            }
            let first = await group.next() ?? .launchFailed
            if case .timedOut = first {
                killSwitch.markTimedOut()
            }
            group.cancelAll()
            return first
        }
        switch outcome {
        case .launchFailed:
            throw ShellCaptureError.launchFailed
        case .timedOut:
            throw ShellCaptureError.timedOut
        case .exited:
            guard let environment = ShellEnvironmentParser.parse(collected.value) else {
                throw ShellCaptureError.markerMissing
            }
            return environment
        }
    }
}
