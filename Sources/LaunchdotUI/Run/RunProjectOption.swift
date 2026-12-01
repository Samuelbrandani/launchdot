import LaunchdotCore

public struct RunProjectOption: Identifiable, Hashable, Sendable {
    public let project: Project
    public let targets: [Target]

    public init(project: Project, targets: [Target]) {
        self.project = project
        self.targets = targets
    }

    public init(_ detected: DetectedProject) {
        self.init(project: detected.project, targets: detected.targets)
    }

    public var id: String { project.id }
}

public struct RunChoice: Equatable, Sendable {
    public let project: Project
    public let target: Target
    public let device: Device
}
