import Foundation

public struct HiddenProject: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct ProjectOverrides: Codable, Hashable, Sendable {
    public static let empty = ProjectOverrides(names: [:], hidden: [:])

    public private(set) var names: [String: String]
    public private(set) var hidden: [String: String]

    public init(names: [String: String], hidden: [String: String]) {
        self.names = names
        self.hidden = hidden
    }

    public var hiddenProjects: [HiddenProject] {
        hidden
            .map { HiddenProject(id: $0.key, name: $0.value) }
            .sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }

    public func isRenamed(projectID: String) -> Bool {
        names[projectID] != nil
    }

    public mutating func rename(_ project: Project, to newName: String, detectedName: String? = nil) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == detectedName {
            names[project.id] = nil
        } else {
            names[project.id] = trimmed
        }
    }

    public mutating func resetName(projectID: String) {
        names[projectID] = nil
    }

    public mutating func hide(_ project: Project) {
        hidden[project.id] = project.name
    }

    public mutating func restore(projectID: String) {
        hidden[projectID] = nil
    }

    public func applied(to entries: [DetectedProject]) -> [DetectedProject] {
        guard self != .empty else { return entries }
        return entries
            .filter { hidden[$0.id] == nil }
            .map(renamed)
            .sorted { ($0.project.name.lowercased(), $0.project.id) < ($1.project.name.lowercased(), $1.project.id) }
    }

    private func renamed(_ entry: DetectedProject) -> DetectedProject {
        guard let name = names[entry.id] else { return entry }
        let project = entry.project
        return DetectedProject(
            project: Project(name: name, root: project.root, workingDirectory: project.workingDirectory, provider: project.provider, usesFVM: project.usesFVM),
            targets: entry.targets,
            source: entry.source
        )
    }
}
