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

public struct ShellEnvironmentCapture: Sendable {
    private enum Outcome: Sendable {
        case exited
        case timedOut
        case launchFailed
    }

    private static let shellArguments = ["-ilc"]
    private static let script = "printf '%s' '\(ShellEnvironmentParser.beginMarker)'; env -0"

    public static func capture(shell: String, timeout: Duration) async throws -> [String: String] {
        let collected = CapturedBytes()
        let process = ChildProcess(
            executable: URL(fileURLWithPath: shell),
            arguments: shellArguments + [script],
            workingDirectory: FileManager.default.homeDirectoryForCurrentUser,
            environment: ProcessInfo.processInfo.environment
        )
        let outcome = await withTaskGroup(of: Outcome.self) { group in
            group.addTask {
                await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
                    do {
                        try process.start(
                            onOutput: { collected.append($0) },
                            onExit: { _ in continuation.resume(returning: .exited) }
                        )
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
            if case .timedOut = first, process.isRunning, process.processIdentifier > 0 {
                kill(process.processIdentifier, SIGKILL)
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
