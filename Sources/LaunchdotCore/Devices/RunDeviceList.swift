import Foundation

public enum RunDeviceSource: Equatable, Sendable {
    case daemon
    case command(projectID: String)

    public init(project: Project?) {
        guard let project else {
            self = .daemon
            return
        }
        switch project.provider {
        case .flutter: self = .daemon
        case .command: self = .command(projectID: project.id)
        }
    }
}

public enum RunDeviceFetchReason: Equatable, Sendable {
    case selectionChanged
    case pickerShown
}

public enum RunDeviceList {
    public static func devices(for source: RunDeviceSource, daemon: [Device], command: [String: [Device]]) -> [Device] {
        switch source {
        case .daemon: return daemon
        case .command(let projectID): return command[projectID] ?? []
        }
    }

    public static func shouldFetch(_ source: RunDeviceSource, previous: RunDeviceSource, reason: RunDeviceFetchReason) -> Bool {
        guard case .command = source else { return false }
        switch reason {
        case .pickerShown: return true
        case .selectionChanged: return source != previous
        }
    }

    public static func daemonProject(_ project: Project?) -> Project? {
        RunDeviceSource(project: project) == .daemon ? project : nil
    }
}
