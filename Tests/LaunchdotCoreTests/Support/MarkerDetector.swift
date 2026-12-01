import Foundation
@testable import LaunchdotCore

struct MarkerDetector: ProjectDetector {
    static let markerFileName = "marker.txt"

    func detect(at root: URL) async -> DetectedProject? {
        let marker = root.appendingPathComponent(Self.markerFileName)
        guard FileManager.default.fileExists(atPath: marker.path) else { return nil }
        return DetectedProject(
            project: Project(name: root.lastPathComponent, root: root),
            targets: [Target(name: "default")],
            source: .detected
        )
    }
}

extension TempDirectory {
    @discardableResult
    func marker(_ relative: String) throws -> URL {
        try write("\(relative)/\(MarkerDetector.markerFileName)")
        return path(relative)
    }
}
