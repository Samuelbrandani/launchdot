import ArgumentParser
import Foundation
import LaunchdotCore

struct OutputOptions: ParsableArguments {
    @Flag(name: .long, help: "Print the raw JSON response.")
    var json = false
}

enum StandardStream {
    case output
    case error

    func write(_ text: String) {
        let terminated = text.hasSuffix("\n") ? text : text + "\n"
        let handle = self == .output ? FileHandle.standardOutput : FileHandle.standardError
        handle.write(Data(terminated.utf8))
    }
}

enum CLIRunner {
    static func makeConnector() -> AppConnector {
        AppConnector(
            transport: ControlClient(socketURL: ControlPaths.socketURL()),
            launcher: OpenCommandLauncher(bundleIdentifier: ControlPaths.appBundleIdentifier)
        )
    }

    static func execute(_ request: ControlRequest, output: OutputOptions) async throws {
        let response: ControlResponse
        do {
            response = try await makeConnector().send(request)
        } catch {
            StandardStream.error.write("launchdot: \(error.localizedDescription)")
            throw ExitCode.failure
        }
        if case .failure(let failure) = response {
            StandardStream.error.write("launchdot: " + failure.renderedMessage)
            throw ExitCode.failure
        }
        if output.json {
            StandardStream.output.write(try ControlCodec.encodeString(response))
            return
        }
        let text = ControlTextFormatter.render(response, now: Date())
        if !text.isEmpty {
            StandardStream.output.write(text)
        }
        if case .log(let log) = response {
            StandardStream.error.write("cursor: \(log.cursor)")
        }
    }

    static var currentDirectory: String {
        FileManager.default.currentDirectoryPath
    }

    static func absolutePathIfPathLike(_ value: String) -> String? {
        guard value.hasPrefix(".") || value.hasPrefix("/") || value.hasPrefix("~") else { return nil }
        let expanded = (value as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, relativeTo: URL(fileURLWithPath: currentDirectory)).standardizedFileURL.path
    }
}
