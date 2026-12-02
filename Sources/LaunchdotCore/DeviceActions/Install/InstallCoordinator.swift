import Foundation

public enum InstallOutcome: Equatable, Sendable {
    case installed
    case launched
    case installedLaunchFailed(String)
}

public struct InstallCoordinator: Sendable {
    private let runner: DeviceActionRunner

    public init(runner: DeviceActionRunner) {
        self.runner = runner
    }

    public func install(_ artifact: AppArtifact, on device: Device, launchAfter: Bool) async throws -> InstallOutcome {
        _ = try await runner.perform(.install(artifact.url), on: device)
        guard launchAfter else { return .installed }
        do {
            try await runner.launchInstalled(artifact, on: device)
            return .launched
        } catch {
            return .installedLaunchFailed(error.localizedDescription)
        }
    }
}
