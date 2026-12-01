import Foundation

public enum ConfigSource: String, Codable, Sendable {
    case detected
    case file
}

public struct DetectedProject: Hashable, Sendable, Codable {
    public let project: Project
    public let targets: [Target]
    public let source: ConfigSource

    public init(project: Project, targets: [Target], source: ConfigSource) {
        self.project = project
        self.targets = targets
        self.source = source
    }
}

extension DetectedProject: Identifiable {
    public var id: String { project.id }
}

public protocol ProjectDetector: Sendable {
    func detect(at root: URL) async -> DetectedProject?
}
