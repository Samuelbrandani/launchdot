import Foundation

public struct FlutterCommand: Equatable, Sendable {
    public let arguments: [String]
    public let workingDirectory: URL
}

public enum FlutterCommandBuilder {
    private static let flutterInvocation = ["flutter"]
    private static let fvmInvocation = ["fvm", "flutter"]

    public static func run(project: Project, target: Target, device: Device, invocation: [String]? = nil) -> FlutterCommand {
        var arguments = invocation ?? (project.usesFVM ? fvmInvocation : flutterInvocation)
        arguments += ["run", "--machine", "-d", device.id]
        if let flavor = target.flavor {
            arguments += ["--flavor", flavor]
        }
        if let entry = target.entry {
            arguments += ["-t", entry]
        }
        for (key, value) in target.defines.sorted(by: { $0.key < $1.key }) {
            arguments.append("--dart-define=\(key)=\(value)")
        }
        if let webPort = target.webPort {
            arguments += ["--web-port", String(webPort)]
        }
        arguments += target.extraArguments
        return FlutterCommand(arguments: arguments, workingDirectory: project.runDirectory)
    }
}
