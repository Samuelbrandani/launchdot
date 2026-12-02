import Foundation

public enum ProcessClassifier {
    private enum CandidateName: String {
        case dart
        case flutter
        case fvm
        case bash
        case sh
        case simulator = "Simulator"
        case simulatorRuntime = "launchd_sim"
    }

    private enum FlutterToolsArtifact: String {
        case snapshot = "flutter_tools.snapshot"
        case source = "flutter_tools.dart"
    }

    private enum ExcludedDartArgument: String, CaseIterable {
        case languageServer = "language-server"
        case analysisServer = "analysis_server"
        case devTools = "devtools"
    }

    private enum FlutterCommand: String {
        case launcher = "flutter"
        case run
    }

    private static let emulatorPrefix = "qemu-system-"
    private static let optionPrefix = "-"

    public static func isCandidate(name: String) -> Bool {
        CandidateName(rawValue: name) != nil || name.hasPrefix(emulatorPrefix)
    }

    public static func aggregatesDescendantMemory(name: String) -> Bool {
        name == CandidateName.simulatorRuntime.rawValue
    }

    public static func kind(for commandLine: ProcessCommandLine) -> ManagedProcessKind {
        let name = commandLine.executableName
        if name.hasPrefix(emulatorPrefix) {
            return .androidEmulator
        }
        if name == CandidateName.simulator.rawValue || name == CandidateName.simulatorRuntime.rawValue {
            return .iosSimulator
        }
        if let artifactIndex = flutterToolsArtifactIndex(commandLine.arguments) {
            let subcommand = firstSubcommand(in: commandLine.arguments[(artifactIndex + 1)...])
            return subcommand == FlutterCommand.run.rawValue ? .flutterRun : .flutterTools
        }
        if isFlutterRun(commandLine.arguments) {
            return .flutterRun
        }
        if name == CandidateName.dart.rawValue, !hasExcludedDartArgument(commandLine.arguments) {
            return .dart
        }
        return .other
    }

    private static func flutterToolsArtifactIndex(_ arguments: [String]) -> Int? {
        arguments.firstIndex { argument in
            FlutterToolsArtifact(rawValue: (argument as NSString).lastPathComponent) != nil
        }
    }

    private static func firstSubcommand(in arguments: ArraySlice<String>) -> String? {
        arguments.first { !$0.hasPrefix(optionPrefix) }
    }

    private static func isFlutterRun(_ arguments: [String]) -> Bool {
        for (index, argument) in arguments.enumerated() {
            guard (argument as NSString).lastPathComponent == FlutterCommand.launcher.rawValue else { continue }
            if firstSubcommand(in: arguments[(index + 1)...]) == FlutterCommand.run.rawValue {
                return true
            }
        }
        return false
    }

    private static func hasExcludedDartArgument(_ arguments: [String]) -> Bool {
        arguments.contains { argument in
            ExcludedDartArgument.allCases.contains { argument.contains($0.rawValue) }
        }
    }
}
