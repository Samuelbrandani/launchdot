import Foundation

extension CommandProvider {
    private static let deviceCommandTimeout: Duration = .seconds(15)

    public func devices() -> AsyncStream<[Device]> {
        let provider = self
        return AsyncStream { continuation in
            let task = Task {
                let home = FileManager.default.homeDirectoryForCurrentUser
                let devices = (try? await provider.listDevices(in: home)) ?? []
                continuation.yield(devices)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func listDevices(in directory: URL) async throws -> [Device] {
        try await listDevices(from: config.resolved().deviceSources, in: directory)
    }

    func listDevices(from sources: [DeviceSource], in directory: URL) async throws -> [Device] {
        var devices: [Device] = []
        var firstError: Error?
        var anySucceeded = false
        for source in sources {
            do {
                devices += try await listDevices(from: source, in: directory)
                anySucceeded = true
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if !anySucceeded, let firstError {
            throw firstError
        }
        return devices
    }

    private func listDevices(from source: DeviceSource, in directory: URL) async throws -> [Device] {
        let output: String
        do {
            output = try await ShellCommand.output(
                of: source.command,
                in: directory,
                environment: environment,
                timeout: Self.deviceCommandTimeout
            )
        } catch ShellCommandError.timedOut {
            throw CommandProviderError.deviceCommandTimedOut(command: source.command)
        } catch ShellCommandError.failed(let status) {
            throw CommandProviderError.deviceCommandFailed(command: source.command, status: status)
        }
        return try DeviceListParser.parse(output, format: source.format, platform: source.platform)
    }
}
