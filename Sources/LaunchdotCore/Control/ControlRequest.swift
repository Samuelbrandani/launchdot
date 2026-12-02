public enum ControlRequest: Equatable, Sendable {
    case listProjects
    case listDevices
    case listSessions
    case run(RunParameters)
    case hotReload(SessionParameters)
    case hotRestart(SessionParameters)
    case stop(SessionParameters)
    case readLog(ReadLogParameters)
    case screenshot(DeviceParameters)
    case openDeepLink(DeepLinkParameters)
    case bootDevice(BootParameters)

    public var command: ControlCommand {
        switch self {
        case .listProjects: return .listProjects
        case .listDevices: return .listDevices
        case .listSessions: return .listSessions
        case .run: return .run
        case .hotReload: return .hotReload
        case .hotRestart: return .hotRestart
        case .stop: return .stop
        case .readLog: return .readLog
        case .screenshot: return .screenshot
        case .openDeepLink: return .openDeepLink
        case .bootDevice: return .bootDevice
        }
    }
}

extension ControlRequest: Codable {
    private enum CodingKeys: String, CodingKey {
        case command, params
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(ControlCommand.self, forKey: .command) {
        case .listProjects:
            self = .listProjects
        case .listDevices:
            self = .listDevices
        case .listSessions:
            self = .listSessions
        case .run:
            self = .run(try container.decodeIfPresent(RunParameters.self, forKey: .params) ?? RunParameters())
        case .hotReload:
            self = .hotReload(try container.decodeIfPresent(SessionParameters.self, forKey: .params) ?? SessionParameters())
        case .hotRestart:
            self = .hotRestart(try container.decodeIfPresent(SessionParameters.self, forKey: .params) ?? SessionParameters())
        case .stop:
            self = .stop(try container.decodeIfPresent(SessionParameters.self, forKey: .params) ?? SessionParameters())
        case .readLog:
            self = .readLog(try container.decodeIfPresent(ReadLogParameters.self, forKey: .params) ?? ReadLogParameters())
        case .screenshot:
            self = .screenshot(try container.decodeIfPresent(DeviceParameters.self, forKey: .params) ?? DeviceParameters())
        case .openDeepLink:
            self = .openDeepLink(try container.decode(DeepLinkParameters.self, forKey: .params))
        case .bootDevice:
            self = .bootDevice(try container.decode(BootParameters.self, forKey: .params))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(command, forKey: .command)
        switch self {
        case .listProjects, .listDevices, .listSessions:
            break
        case .run(let parameters):
            try container.encode(parameters, forKey: .params)
        case .hotReload(let parameters), .hotRestart(let parameters), .stop(let parameters):
            try container.encode(parameters, forKey: .params)
        case .readLog(let parameters):
            try container.encode(parameters, forKey: .params)
        case .screenshot(let parameters):
            try container.encode(parameters, forKey: .params)
        case .openDeepLink(let parameters):
            try container.encode(parameters, forKey: .params)
        case .bootDevice(let parameters):
            try container.encode(parameters, forKey: .params)
        }
    }
}
