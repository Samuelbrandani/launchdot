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
        let sources = try config.resolved().deviceSources
        var devices: [Device] = []
        for source in sources {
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
            devices += try DeviceListParser.parse(output, format: source.format, platform: source.platform)
        }
        return devices
    }
}
