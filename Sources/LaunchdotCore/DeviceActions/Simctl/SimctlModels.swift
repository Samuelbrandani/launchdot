import Foundation

public enum SimulatorState: String, Sendable {
    case booted = "Booted"
    case shutdown = "Shutdown"
    case booting = "Booting"
    case shuttingDown = "Shutting Down"
    case creating = "Creating"
    case unknown

    init(simctlValue: String) {
        self = SimulatorState(rawValue: simctlValue) ?? .unknown
    }

    var deviceState: DeviceState {
        switch self {
        case .booted: .booted
        case .shutdown: .available
        case .booting, .shuttingDown, .creating, .unknown: .offline
        }
    }
}

public struct Simulator: Identifiable, Hashable, Sendable {
    public let udid: String
    public let name: String
    public let runtimeIdentifier: String
    public let runtimeName: String
    public let state: SimulatorState

    public init(udid: String, name: String, runtimeIdentifier: String, runtimeName: String, state: SimulatorState) {
        self.udid = udid
        self.name = name
        self.runtimeIdentifier = runtimeIdentifier
        self.runtimeName = runtimeName
        self.state = state
    }

    public var id: String { udid }

    public var device: Device {
        Device(id: udid, name: name, platform: .ios, kind: .simulator, state: state.deviceState)
    }
}

public struct SimulatorDeviceType: Identifiable, Hashable, Sendable {
    public let identifier: String
    public let name: String

    public init(identifier: String, name: String) {
        self.identifier = identifier
        self.name = name
    }

    public var id: String { identifier }
}

public struct SimulatorRuntime: Identifiable, Hashable, Sendable {
    public let identifier: String
    public let name: String
    public let version: String
    public let supportedDeviceTypes: [SimulatorDeviceType]

    public init(identifier: String, name: String, version: String, supportedDeviceTypes: [SimulatorDeviceType]) {
        self.identifier = identifier
        self.name = name
        self.version = version
        self.supportedDeviceTypes = supportedDeviceTypes
    }

    public var id: String { identifier }

    public static func displayName(forIdentifier identifier: String) -> String {
        let tail = identifier.components(separatedBy: "SimRuntime.").last ?? identifier
        let parts = tail.split(separator: "-").map(String.init)
        guard let platform = parts.first else { return tail }
        let version = parts.dropFirst().joined(separator: ".")
        return version.isEmpty ? platform : "\(platform) \(version)"
    }
}
