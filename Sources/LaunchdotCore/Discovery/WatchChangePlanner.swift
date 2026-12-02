import Foundation

struct ChangeEvent: Equatable, Sendable {
    let path: String
    let isDirectory: Bool
    let mustScanSubtree: Bool

    init(path: String, isDirectory: Bool, mustScanSubtree: Bool = false) {
        self.path = path
        self.isDirectory = isDirectory
        self.mustScanSubtree = mustScanSubtree
    }
}

struct PlannedRescan: Equatable {
    let folder: URL
    let remainingDepth: Int
}

enum WatchChangePlanner {
    static let markerFileNames: Set<String> = [
        ConfigLoader.fileName,
        FVMResolver.configFileName,
        PresetDetector.manifestFileName,
        "pubspec.yaml",
        "build.gradle",
        "build.gradle.kts"
    ]
    private static let entryFilePrefix = "main"
    private static let entryFileSuffix = ".dart"
    private static let hiddenPrefix = "."

    static func plan(
        changes: [ChangeEvent],
        roots: [URL],
        knownProjectFolders: Set<String>,
        maxDepth: Int
    ) -> [PlannedRescan] {
        let rootPaths = roots.map(\.path).sorted { $0.count > $1.count }
        var folders: [String: Int] = [:]
        for change in changes {
            if change.mustScanSubtree {
                for rescan in subtreeRescans(for: change.path, rootPaths: rootPaths, known: knownProjectFolders, maxDepth: maxDepth) {
                    folders[rescan.path] = rescan.remainingDepth
                }
                continue
            }
            guard let rescan = rescan(for: change, rootPaths: rootPaths, known: knownProjectFolders, maxDepth: maxDepth) else { continue }
            folders[rescan.path] = rescan.remainingDepth
        }
        let paths = folders.keys.sorted()
        return paths
            .filter { path in !paths.contains { $0 != path && path.hasPrefix($0 + "/") } }
            .map { PlannedRescan(folder: URL(fileURLWithPath: $0), remainingDepth: folders[$0] ?? 0) }
    }

    private static func rescan(
        for change: ChangeEvent,
        rootPaths: [String],
        known: Set<String>,
        maxDepth: Int
    ) -> (path: String, remainingDepth: Int)? {
        guard let rootPath = rootPaths.first(where: { change.path == $0 || change.path.hasPrefix($0 + "/") }) else { return nil }
        let relative = change.path.dropFirst(rootPath.count).split(separator: "/").map(String.init)
        guard let last = relative.last, isPathWatchable(relative, last: last, isDirectory: change.isDirectory) else {
            return change.isDirectory && relative.isEmpty ? (rootPath, maxDepth) : nil
        }
        if let projectPath = owningProject(of: change.path, in: known) {
            let relevant = change.isDirectory ? change.path == projectPath : isRelevantFile(named: last)
            guard relevant else { return nil }
            return (projectPath, remainingDepth(of: projectPath, rootPath: rootPath, maxDepth: maxDepth))
        }
        if !change.isDirectory, !isRelevantFile(named: last) { return nil }
        let folder = change.isDirectory ? change.path : (change.path as NSString).deletingLastPathComponent
        let depth = remainingDepth(of: folder, rootPath: rootPath, maxDepth: maxDepth)
        return depth < 0 ? nil : (folder, depth)
    }

    private static func subtreeRescans(
        for path: String,
        rootPaths: [String],
        known: Set<String>,
        maxDepth: Int
    ) -> [(path: String, remainingDepth: Int)] {
        guard let rootPath = rootPaths.first(where: { path == $0 || path.hasPrefix($0 + "/") }) else {
            return rootPaths
                .filter { path == "/" || $0.hasPrefix(path + "/") }
                .map { ($0, maxDepth) }
        }
        if path == rootPath { return [(rootPath, maxDepth)] }
        if let projectPath = owningProject(of: path, in: known) {
            return [(projectPath, remainingDepth(of: projectPath, rootPath: rootPath, maxDepth: maxDepth))]
        }
        let relative = path.dropFirst(rootPath.count).split(separator: "/").map(String.init)
        if relative.contains(where: isIgnoredFolder) { return [] }
        let depth = remainingDepth(of: path, rootPath: rootPath, maxDepth: maxDepth)
        return depth < 0 ? [] : [(path, depth)]
    }

    private static func isPathWatchable(_ relative: [String], last: String, isDirectory: Bool) -> Bool {
        for component in relative.dropLast() where isIgnoredFolder(component) {
            return false
        }
        if ProjectScanner.skippedFolderNames.contains(last) {
            return false
        }
        if last.hasPrefix(hiddenPrefix) {
            return !isDirectory && markerFileNames.contains(last)
        }
        return true
    }

    private static func isIgnoredFolder(_ name: String) -> Bool {
        ProjectScanner.skippedFolderNames.contains(name) || name.hasPrefix(hiddenPrefix)
    }

    private static func isRelevantFile(named name: String) -> Bool {
        markerFileNames.contains(name) || (name.hasPrefix(entryFilePrefix) && name.hasSuffix(entryFileSuffix))
    }

    private static func owningProject(of path: String, in known: Set<String>) -> String? {
        var candidate = path
        while candidate.count > 1 {
            if known.contains(candidate) { return candidate }
            candidate = (candidate as NSString).deletingLastPathComponent
        }
        return nil
    }

    private static func remainingDepth(of folder: String, rootPath: String, maxDepth: Int) -> Int {
        let components = folder.dropFirst(rootPath.count).split(separator: "/").count
        return maxDepth - components
    }
}
