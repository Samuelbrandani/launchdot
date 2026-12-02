import Foundation

public enum TelemetryEnvironment {
    public static let fileKey = "LAUNCHDOT_TELEMETRY_FILE"
}

public final class TelemetryReporter: @unchecked Sendable {
    public let fileURL: URL
    private let queue = DispatchQueue(label: "com.samuelbrandani.launchdot.telemetry", qos: .utility)
    private let lock = NSLock()
    private var source: DispatchSourceSignal?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func fromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> TelemetryReporter? {
        guard let path = environment[TelemetryEnvironment.fileKey], !path.isEmpty else { return nil }
        return TelemetryReporter(fileURL: URL(fileURLWithPath: path))
    }

    public var isRunning: Bool {
        lock.withLock { source != nil }
    }

    public func start() {
        lock.withLock {
            guard source == nil else { return }
            signal(SIGUSR1, SIG_IGN)
            let signalSource = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: queue)
            let destination = fileURL
            signalSource.setEventHandler {
                Self.write(to: destination)
            }
            signalSource.resume()
            source = signalSource
        }
    }

    public func stop() {
        lock.withLock {
            source?.cancel()
            source = nil
        }
    }

    private static func write(to url: URL) {
        guard let data = try? JSONEncoder().encode(TelemetrySampler.sample()) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
