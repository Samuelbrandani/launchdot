public enum ControlResponseKind: String, Codable, Sendable {
    case projects
    case devices
    case sessions
    case session
    case reloaded
    case log
    case file
    case done
    case failure
}

public enum ControlResponse: Equatable, Sendable {
    case projects([ProjectSummary])
    case devices([DeviceSummary])
    case sessions([SessionSummary])
    case session(SessionSummary)
    case reloaded(ReloadSummary)
    case log(LogSummary)
    case file(FileSummary)
    case done(MessageSummary)
    case failure(ControlError)

    public var kind: ControlResponseKind {
        switch self {
        case .projects: return .projects
        case .devices: return .devices
        case .sessions: return .sessions
        case .session: return .session
        case .reloaded: return .reloaded
        case .log: return .log
        case .file: return .file
        case .done: return .done
        case .failure: return .failure
        }
    }
}

extension ControlResponse: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, data
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(ControlResponseKind.self, forKey: .kind) {
        case .projects: self = .projects(try container.decode([ProjectSummary].self, forKey: .data))
        case .devices: self = .devices(try container.decode([DeviceSummary].self, forKey: .data))
        case .sessions: self = .sessions(try container.decode([SessionSummary].self, forKey: .data))
        case .session: self = .session(try container.decode(SessionSummary.self, forKey: .data))
        case .reloaded: self = .reloaded(try container.decode(ReloadSummary.self, forKey: .data))
        case .log: self = .log(try container.decode(LogSummary.self, forKey: .data))
        case .file: self = .file(try container.decode(FileSummary.self, forKey: .data))
        case .done: self = .done(try container.decode(MessageSummary.self, forKey: .data))
        case .failure: self = .failure(try container.decode(ControlError.self, forKey: .data))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        switch self {
        case .projects(let value): try container.encode(value, forKey: .data)
        case .devices(let value): try container.encode(value, forKey: .data)
        case .sessions(let value): try container.encode(value, forKey: .data)
        case .session(let value): try container.encode(value, forKey: .data)
        case .reloaded(let value): try container.encode(value, forKey: .data)
        case .log(let value): try container.encode(value, forKey: .data)
        case .file(let value): try container.encode(value, forKey: .data)
        case .done(let value): try container.encode(value, forKey: .data)
        case .failure(let value): try container.encode(value, forKey: .data)
        }
    }
}
