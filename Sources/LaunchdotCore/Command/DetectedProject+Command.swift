import Foundation

extension DetectedProject {
    static let commandDefaultTargetName = "default"

    static func command(name: String, root: URL, workingDirectory: String? = nil, source: ConfigSource) -> DetectedProject {
        DetectedProject(
            project: Project(name: name, root: root, workingDirectory: workingDirectory, provider: .command),
            targets: [Target(name: commandDefaultTargetName)],
            source: source
        )
    }
}
