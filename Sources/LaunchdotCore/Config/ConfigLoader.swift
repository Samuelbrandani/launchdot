import Foundation
import Yams

public enum ConfigError: Error, Equatable, LocalizedError {
    case unreadable(path: String)
    case invalid(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let path):
            return "Cannot read \(path)"
        case .invalid(let path, let reason):
            return "Invalid \(path): \(reason)"
        }
    }
}

public enum ConfigLoader {
    public static let fileName = ".launchdot.yml"
    private static let commentPrefix = "#"

    public static func load(at root: URL) throws -> LaunchdotConfig? {
        let file = root.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            throw ConfigError.unreadable(path: file.path)
        }
        if hasNoContent(text) {
            return LaunchdotConfig(blocks: [ProjectBlock()])
        }
        do {
            return try YAMLDecoder().decode(LaunchdotConfig.self, from: text)
        } catch {
            throw ConfigError.invalid(path: file.path, reason: String(describing: error))
        }
    }

    public static func projects(from config: LaunchdotConfig, root: URL) -> [DetectedProject] {
        config.blocks.map { detectedProject(from: $0, root: root) }
    }

    private static func hasNoContent(_ text: String) -> Bool {
        text.split(separator: "\n", omittingEmptySubsequences: true).allSatisfy { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty || trimmed.hasPrefix(commentPrefix)
        }
    }

    private static func detectedProject(from block: ProjectBlock, root: URL) -> DetectedProject {
        let provider = block.provider ?? .flutter
        let workingDirectory = normalizedWorkingDirectory(block.cwd)
        let runDirectory = workingDirectory.map { root.appendingPathComponent($0, isDirectory: true) } ?? root
        let project = Project(
            name: block.name ?? root.lastPathComponent,
            root: root,
            workingDirectory: workingDirectory,
            provider: provider,
            usesFVM: usesFVM(block.fvm ?? .auto, root: root, runDirectory: runDirectory)
        )
        let targets = resolvedTargets(for: block, provider: provider, runDirectory: runDirectory)
        return DetectedProject(project: project, targets: targets, source: .file)
    }

    private static func normalizedWorkingDirectory(_ cwd: String?) -> String? {
        guard var path = cwd?.trimmingCharacters(in: .whitespaces) else { return nil }
        while path.hasPrefix("./") {
            path.removeFirst(2)
        }
        while path.hasSuffix("/") {
            path.removeLast()
        }
        return path.isEmpty || path == "." ? nil : path
    }

    private static func usesFVM(_ setting: FVMSetting, root: URL, runDirectory: URL) -> Bool {
        switch setting {
        case .enabled:
            return true
        case .disabled:
            return false
        case .auto:
            return FVMResolver.hasConfig(near: runDirectory) || FVMResolver.hasConfig(near: root)
        }
    }

    private static func resolvedTargets(for block: ProjectBlock, provider: ProviderKind, runDirectory: URL) -> [Target] {
        let projectWebPort = block.web?.port
        if !block.targets.isEmpty {
            return block.targets.map { named in
                Target(
                    name: named.name,
                    flavor: named.block.flavor,
                    entry: named.block.entry,
                    defines: named.block.defines ?? [:],
                    extraArguments: named.block.args ?? [],
                    webPort: named.block.webPort ?? projectWebPort
                )
            }
        }
        switch provider {
        case .flutter:
            return FlutterProjectDetector().targets(in: runDirectory).map { $0.defaultingWebPort(to: projectWebPort) }
        case .command:
            return [Target(name: FlutterProjectDetector.defaultTargetName, webPort: projectWebPort)]
        }
    }
}

extension Target {
    fileprivate func defaultingWebPort(to port: Int?) -> Target {
        guard webPort == nil, let port else { return self }
        return Target(name: name, flavor: flavor, entry: entry, defines: defines, extraArguments: extraArguments, webPort: port)
    }
}
