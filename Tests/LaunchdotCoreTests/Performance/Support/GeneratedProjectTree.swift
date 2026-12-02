import Foundation
@testable import LaunchdotCore

enum GeneratedProjectTree {
    static let groupCount = 100
    static let foldersPerGroup = 100
    static let projectInterval = 200
    static let markerFileName = "marker.yaml"

    static var folderCount: Int { groupCount * foldersPerGroup }
    static var projectCount: Int { folderCount / projectInterval }

    static func make(at root: URL) throws {
        let fileManager = FileManager.default
        for group in 0..<groupCount {
            let groupURL = root.appendingPathComponent("group-\(group)", isDirectory: true)
            for folder in 0..<foldersPerGroup {
                let folderURL = groupURL.appendingPathComponent("folder-\(folder)", isDirectory: true)
                try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
                if (group * foldersPerGroup + folder) % projectInterval == 0 {
                    try Data("name: generated\n".utf8).write(to: folderURL.appendingPathComponent(markerFileName))
                }
            }
        }
    }
}

struct MarkerFileDetector: ProjectDetector {
    func detect(at root: URL) async -> DetectedProject? {
        let marker = root.appendingPathComponent(GeneratedProjectTree.markerFileName)
        guard FileManager.default.fileExists(atPath: marker.path) else { return nil }
        let project = Project(name: root.lastPathComponent, root: root)
        return DetectedProject(project: project, targets: [Target(name: "default")], source: .detected)
    }
}
