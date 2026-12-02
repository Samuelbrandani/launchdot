import Foundation

public enum AppConnectorError: Error, Equatable, Sendable {
    case appNotInstalled(String)
    case appDidNotStart
}

extension AppConnectorError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .appNotInstalled(let identifier):
            return "Launchdot is not installed (no application with bundle identifier \(identifier))."
        case .appDidNotStart:
            return "Launchdot was started but did not begin listening in time."
        }
    }
}

public protocol AppLaunching: Sendable {
    func launch() throws
}

public struct OpenCommandLauncher: AppLaunching {
    private let bundleIdentifier: String

    public init(bundleIdentifier: String) {
        self.bundleIdentifier = bundleIdentifier
    }

    static func arguments(bundleIdentifier: String) -> [String] {
        ["-g", "-b", bundleIdentifier]
    }

    public func launch() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = Self.arguments(bundleIdentifier: bundleIdentifier)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw AppConnectorError.appNotInstalled(bundleIdentifier)
        }
    }
}

public struct AppConnector: ControlTransport {
    public static let defaultRetryDelays: [Duration] = [
        .milliseconds(100), .milliseconds(200), .milliseconds(400),
        .milliseconds(800), .milliseconds(1_600), .milliseconds(3_200)
    ]

    private let transport: any ControlTransport
    private let launcher: any AppLaunching
    private let retryDelays: [Duration]

    public init(
        transport: any ControlTransport,
        launcher: any AppLaunching,
        retryDelays: [Duration] = AppConnector.defaultRetryDelays
    ) {
        self.transport = transport
        self.launcher = launcher
        self.retryDelays = retryDelays
    }

    public func send(_ request: ControlRequest) async throws -> ControlResponse {
        do {
            return try await transport.send(request)
        } catch ControlClientError.appNotRunning {
        }
        try launcher.launch()
        for delay in retryDelays {
            try await Task.sleep(for: delay)
            do {
                return try await transport.send(request)
            } catch ControlClientError.appNotRunning {
                continue
            }
        }
        throw AppConnectorError.appDidNotStart
    }
}
