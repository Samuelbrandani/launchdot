import LaunchdotCore

public struct RememberedChoice: Equatable, Sendable {
    public let targetName: String
    public let deviceID: String

    public init(targetName: String, deviceID: String) {
        self.targetName = targetName
        self.deviceID = deviceID
    }
}

public struct RunSelection: Equatable, Sendable {
    public var projectID: String?
    public var targetName: String?
    public var deviceID: String?

    public init(projectID: String? = nil, targetName: String? = nil, deviceID: String? = nil) {
        self.projectID = projectID
        self.targetName = targetName
        self.deviceID = deviceID
    }

    public static func reconcile(
        _ current: RunSelection,
        projects: [RunProjectOption],
        devices: [Device],
        remembered: (String) -> RememberedChoice?
    ) -> RunSelection {
        let project = projects.first { $0.id == current.projectID } ?? projects.first
        let choice = project.flatMap { remembered($0.id) }
        let target = pickTarget(current: current.targetName, remembered: choice?.targetName, in: project)
        let device = pickDevice(current: current.deviceID, remembered: choice?.deviceID, in: devices)
        return RunSelection(projectID: project?.id, targetName: target?.name, deviceID: device?.id)
    }

    public func resolve(projects: [RunProjectOption], devices: [Device]) -> RunChoice? {
        guard
            let project = projects.first(where: { $0.id == projectID }),
            let target = project.targets.first(where: { $0.name == targetName }),
            let device = devices.first(where: { $0.id == deviceID })
        else { return nil }
        return RunChoice(project: project.project, target: target, device: device)
    }

    private static func pickTarget(current: String?, remembered: String?, in project: RunProjectOption?) -> Target? {
        guard let project else { return nil }
        for name in [current, remembered] {
            if let name, let match = project.targets.first(where: { $0.name == name }) {
                return match
            }
        }
        return project.targets.first
    }

    private static func pickDevice(current: String?, remembered: String?, in devices: [Device]) -> Device? {
        for id in [current, remembered] {
            if let id, let match = devices.first(where: { $0.id == id }) {
                return match
            }
        }
        return devices.first
    }
}
