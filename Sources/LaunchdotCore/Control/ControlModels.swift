import Foundation

public struct ProjectSummary: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let root: String
    public let workingDirectory: String?
    public let provider: ProviderKind
    public let source: ConfigSource
    public let targets: [String]
}

extension ProjectSummary {
    init(_ detected: DetectedProject) {
        self.init(
            id: detected.project.id,
            name: detected.project.name,
            root: detected.project.root.path,
            workingDirectory: detected.project.workingDirectory,
            provider: detected.project.provider,
            source: detected.source,
            targets: detected.targets.map(\.name)
        )
    }
}

public struct DeviceSummary: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let platform: DevicePlatform
    public let kind: DeviceKind
    public let state: DeviceState
}

extension DeviceSummary {
    init(_ device: Device) {
        self.init(id: device.id, name: device.name, platform: device.platform, kind: device.kind, state: device.state)
    }
}

public enum SessionState: String, Codable, Sendable {
    case starting
    case building
    case running
    case reloading
    case stopped
    case failed
}

extension SessionState {
    init(_ status: RunStatus) {
        switch status {
        case .starting: self = .starting
        case .building: self = .building
        case .running: self = .running
        case .reloading: self = .reloading
        case .stopped: self = .stopped
        case .failed: self = .failed
        }
    }
}

public struct SessionSummary: Codable, Equatable, Sendable {
    public let id: String
    public let project: String
    public let target: String
    public let deviceId: String
    public let deviceName: String
    public let state: SessionState
    public let startedAtEpochSeconds: Int
    public let webURL: String?
    public let lastReloadMilliseconds: Int?
    public let failureSummary: String?
    public let isActive: Bool
}

public enum ReloadKind: String, Codable, Sendable {
    case reload
    case restart
}

public struct ReloadSummary: Codable, Equatable, Sendable {
    public let sessionId: String
    public let kind: ReloadKind
    public let durationMilliseconds: Int
}

public struct LogSummary: Codable, Equatable, Sendable {
    public let sessionId: String
    public let lines: [String]
    public let cursor: Int
}

public struct FileSummary: Codable, Equatable, Sendable {
    public let path: String
}

public struct MessageSummary: Codable, Equatable, Sendable {
    public let message: String
}

public struct RunParameters: Codable, Equatable, Sendable {
    public var project: String?
    public var target: String?
    public var device: String?
    public var workingDirectory: String?

    public init(project: String? = nil, target: String? = nil, device: String? = nil, workingDirectory: String? = nil) {
        self.project = project
        self.target = target
        self.device = device
        self.workingDirectory = workingDirectory
    }
}

public struct SessionParameters: Codable, Equatable, Sendable {
    public var session: String?

    public init(session: String? = nil) {
        self.session = session
    }
}

public struct ReadLogParameters: Codable, Equatable, Sendable {
    public var session: String?
    public var lines: Int?
    public var since: Int?

    public init(session: String? = nil, lines: Int? = nil, since: Int? = nil) {
        self.session = session
        self.lines = lines
        self.since = since
    }
}

public struct DeviceParameters: Codable, Equatable, Sendable {
    public var device: String?

    public init(device: String? = nil) {
        self.device = device
    }
}

public struct DeepLinkParameters: Codable, Equatable, Sendable {
    public var url: String
    public var device: String?

    public init(url: String, device: String? = nil) {
        self.url = url
        self.device = device
    }
}

public struct BootParameters: Codable, Equatable, Sendable {
    public var device: String

    public init(device: String) {
        self.device = device
    }
}

extension Duration {
    var wholeMilliseconds: Int {
        let parts = components
        return Int(parts.seconds) * 1_000 + Int(parts.attoseconds / 1_000_000_000_000_000)
    }
}
