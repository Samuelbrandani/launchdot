import Foundation

public enum MachineMessage: Equatable, Sendable {
    case appStart(appId: String)
    case appStarted(appId: String)
    case appProgress(message: String, finished: Bool)
    case webLaunchURL(URL)
    case appLog(String)
    case daemonLog(String)
    case appStop(appId: String, error: String?)
    case response(id: Int, error: String?)
    case other(event: String)
}

enum MachineEvent: String {
    case appStart = "app.start"
    case appStarted = "app.started"
    case appProgress = "app.progress"
    case appWebLaunchURL = "app.webLaunchUrl"
    case appLog = "app.log"
    case appStop = "app.stop"
    case daemonLogMessage = "daemon.logMessage"
}

public enum MachineParser {
    private static let protocolPrefix = "[{"

    public static func parse(_ line: String) -> MachineMessage? {
        guard line.hasPrefix(protocolPrefix) else { return nil }
        guard let envelopes = try? JSONDecoder().decode([MachineEnvelope].self, from: Data(line.utf8)) else { return nil }
        return envelopes.first?.message
    }
}

struct MachineEnvelope: Decodable {
    let event: String?
    let method: String?
    let id: Int?
    let error: String?
    let params: MachineParams?

    private enum CodingKeys: String, CodingKey {
        case event, method, id, error, params
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        event = try? container.decodeIfPresent(String.self, forKey: .event)
        method = try? container.decodeIfPresent(String.self, forKey: .method)
        id = try? container.decodeIfPresent(Int.self, forKey: .id)
        error = try? container.decodeIfPresent(String.self, forKey: .error)
        params = try? container.decodeIfPresent(MachineParams.self, forKey: .params)
    }

    var message: MachineMessage? {
        if let event {
            return eventMessage(named: event)
        }
        if let method {
            return .other(event: method)
        }
        if let id {
            return .response(id: id, error: error)
        }
        return nil
    }

    private func eventMessage(named name: String) -> MachineMessage? {
        guard let known = MachineEvent(rawValue: name) else { return .other(event: name) }
        switch known {
        case .appStart:
            return params?.appId.map { .appStart(appId: $0) }
        case .appStarted:
            return params?.appId.map { .appStarted(appId: $0) }
        case .appProgress:
            return params?.message.map { .appProgress(message: $0, finished: params?.finished ?? false) }
        case .appWebLaunchURL:
            return params?.url.flatMap(URL.init(string:)).map { .webLaunchURL($0) }
        case .appLog:
            return params?.log.map { .appLog($0) }
        case .daemonLogMessage:
            return params?.message.map { .daemonLog($0) }
        case .appStop:
            return params?.appId.map { .appStop(appId: $0, error: params?.error) }
        }
    }
}

struct MachineParams: Decodable {
    let appId: String?
    let message: String?
    let finished: Bool?
    let url: String?
    let log: String?
    let error: String?

    private enum CodingKeys: String, CodingKey {
        case appId, message, finished, url, log, error
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        appId = try? container.decodeIfPresent(String.self, forKey: .appId)
        message = try? container.decodeIfPresent(String.self, forKey: .message)
        finished = try? container.decodeIfPresent(Bool.self, forKey: .finished)
        url = try? container.decodeIfPresent(String.self, forKey: .url)
        log = try? container.decodeIfPresent(String.self, forKey: .log)
        error = try? container.decodeIfPresent(String.self, forKey: .error)
    }
}
