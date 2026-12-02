import Foundation

public enum ExternalTool: String, CaseIterable, Sendable {
    case xcrun
    case open
    case unzip
    case adb
    case emulator
    case avdmanager
    case sdkmanager
    case aapt2
    case bundletool

    var fixedPath: String? {
        switch self {
        case .xcrun: "/usr/bin/xcrun"
        case .open: "/usr/bin/open"
        case .unzip: "/usr/bin/unzip"
        default: nil
        }
    }

    var sdkDirectories: [String] {
        switch self {
        case .adb: ["platform-tools"]
        case .emulator: ["emulator"]
        case .avdmanager, .sdkmanager: ["cmdline-tools/latest/bin", "tools/bin"]
        default: []
        }
    }
}

public struct ToolLocator: Sendable {
    private static let buildToolsDirectory = "build-tools"
    private static let defaultSdkSubpath = "Library/Android/sdk"

    private let searchPath: [String]
    private let sdkRoots: [String]
    private let isExecutable: @Sendable (String) -> Bool
    private let listDirectory: @Sendable (String) -> [String]

    public init(
        environment: [String: String],
        isExecutable: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) },
        listDirectory: @escaping @Sendable (String) -> [String] = { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
    ) {
        searchPath = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var roots = [environment["ANDROID_HOME"], environment["ANDROID_SDK_ROOT"]].compactMap { $0 }
        if let home = environment["HOME"] {
            roots.append("\(home)/\(Self.defaultSdkSubpath)")
        }
        sdkRoots = roots
        self.isExecutable = isExecutable
        self.listDirectory = listDirectory
    }

    public func locate(_ tool: ExternalTool) -> URL? {
        candidates(for: tool)
            .first(where: isExecutable)
            .map { URL(fileURLWithPath: $0) }
    }

    private func candidates(for tool: ExternalTool) -> [String] {
        if let fixed = tool.fixedPath { return [fixed] }
        var paths = searchPath.map { "\($0)/\(tool.rawValue)" }
        for root in sdkRoots {
            if tool == .aapt2 {
                paths += buildToolsVersions(in: root).map { "\(root)/\(Self.buildToolsDirectory)/\($0)/aapt2" }
            } else {
                paths += tool.sdkDirectories.map { "\(root)/\($0)/\(tool.rawValue)" }
            }
        }
        return paths
    }

    private func buildToolsVersions(in root: String) -> [String] {
        listDirectory("\(root)/\(Self.buildToolsDirectory)")
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    }
}
