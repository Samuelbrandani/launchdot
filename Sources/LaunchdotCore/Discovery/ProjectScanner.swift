import Foundation

public struct ConfigFailure: Hashable, Sendable {
    public let folder: URL
    public let message: String

    public init(folder: URL, message: String) {
        self.folder = folder
        self.message = message
    }
}

struct FolderResult: Sendable {
    let folder: URL
    let projects: [DetectedProject]
    let failure: ConfigFailure?

    var isDetectedCommand: Bool {
        failure == nil && projects.areDetectedCommands
    }
}

extension Array where Element == DetectedProject {
    var areDetectedCommands: Bool {
        !isEmpty && allSatisfy { $0.source == .detected && $0.project.provider == .command }
    }
}

struct ProjectScanner: Sendable {
    static let skippedFolderNames: Set<String> = ["node_modules", "build", ".dart_tool", "Pods", ".git"]
    private static let childKeys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]

    let detectors: [any ProjectDetector]

    func scan(root: URL, maxDepth: Int, underDetectedCommand rootUnderDetectedCommand: Bool = false) async -> [FolderResult] {
        var results: [FolderResult] = []
        var pending: [(folder: URL, depth: Int, underDetectedCommand: Bool)] = [
            (URL(fileURLWithPath: root.path, isDirectory: true), 0, rootUnderDetectedCommand)
        ]
        while !Task.isCancelled, let (folder, depth, underDetectedCommand) = pending.popLast() {
            var descendsUnderCommand = underDetectedCommand
            if let result = await identify(folder) {
                guard result.isDetectedCommand else {
                    results.append(result)
                    continue
                }
                if !underDetectedCommand {
                    results.append(result)
                }
                descendsUnderCommand = true
            }
            guard depth < maxDepth else { continue }
            pending.append(contentsOf: childDirectories(of: folder).map { ($0, depth + 1, descendsUnderCommand) })
        }
        return results.sorted { $0.folder.path < $1.folder.path }
    }

    private func identify(_ folder: URL) async -> FolderResult? {
        do {
            if let config = try ConfigLoader.load(at: folder) {
                return FolderResult(
                    folder: folder,
                    projects: ConfigLoader.projects(from: config, root: folder),
                    failure: nil
                )
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            return FolderResult(folder: folder, projects: [], failure: ConfigFailure(folder: folder, message: message))
        }
        for detector in detectors {
            if let detected = await detector.detect(at: folder) {
                return FolderResult(folder: folder, projects: [detected], failure: nil)
            }
        }
        return nil
    }

    private func childDirectories(of folder: URL) -> [URL] {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: Self.childKeys,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return children.filter { child in
            guard !Self.skippedFolderNames.contains(child.lastPathComponent) else { return false }
            guard let values = try? child.resourceValues(forKeys: Set(Self.childKeys)) else { return false }
            return values.isDirectory == true && values.isSymbolicLink != true
        }
    }
}
