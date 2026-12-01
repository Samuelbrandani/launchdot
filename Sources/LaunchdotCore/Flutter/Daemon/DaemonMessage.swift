import Foundation

enum DaemonEvent: String {
    case connected = "daemon.connected"
    case logMessage = "daemon.logMessage"
    case deviceAdded = "device.added"
    case deviceRemoved = "device.removed"
}

enum DaemonMessage: Equatable, Sendable {
    case connected
    case deviceAdded(DaemonDevicePayload)
    case deviceRemoved(id: String)
    case logMessage(String)
    case response(id: Int, error: String?)
    case other(event: String)
}

enum DaemonParser {
    private static let protocolPrefix = "[{"

    static func parse(_ line: String) -> DaemonMessage? {
        guard line.hasPrefix(protocolPrefix) else { return nil }
        guard let envelopes = try? JSONDecoder().decode([DaemonEnvelope].self, from: Data(line.utf8)) else { return nil }
        return envelopes.first?.message
    }

    static func decodeResult<Payload: Decodable>(_ type: Payload.Type, from line: String) throws -> Payload {
        let responses = try JSONDecoder().decode([DaemonResponse<Payload>].self, from: Data(line.utf8))
        guard let payload = responses.first?.result else {
            throw FlutterDaemonError.malformedResponse
        }
        return payload
    }
}

struct DaemonResponse<Payload: Decodable>: Decodable {
    let result: Payload?
}

struct DaemonDevicePayload: Decodable, Equatable, Sendable {
    let id: String
    let name: String
    let platformType: FlutterPlatformType?
    let category: FlutterDeviceCategory?
    let emulator: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, name, platformType, category, emulator
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        platformType = try? container.decodeIfPresent(FlutterPlatformType.self, forKey: .platformType)
        category = try? container.decodeIfPresent(FlutterDeviceCategory.self, forKey: .category)
        emulator = try? container.decodeIfPresent(Bool.self, forKey: .emulator)
    }

    var device: Device {
        Device(id: id, name: name, platform: platformType?.devicePlatform ?? .unknown, kind: kind, state: .booted)
    }

    private var kind: DeviceKind {
        if category == .web || platformType == .web {
            return .browser
        }
        guard emulator == true else { return .physical }
        return platformType == .ios ? .simulator : .emulator
    }
}

struct DaemonEmulatorPayload: Decodable, Equatable, Sendable {
    let id: String
    let name: String
    let platformType: FlutterPlatformType?

    private enum CodingKeys: String, CodingKey {
        case id, name, platformType
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        platformType = try? container.decodeIfPresent(FlutterPlatformType.self, forKey: .platformType)
    }

    var emulator: Emulator {
        Emulator(id: id, name: name, platform: platformType?.devicePlatform ?? .unknown)
    }
}

struct DaemonParams: Decodable {
    let device: DaemonDevicePayload?
    let message: String?

    private enum CodingKeys: String, CodingKey {
        case message
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        device = try? DaemonDevicePayload(from: decoder)
        message = try? container.decodeIfPresent(String.self, forKey: .message)
    }
}

struct DaemonEnvelope: Decodable {
    let event: String?
    let method: String?
    let id: Int?
    let error: String?
    let params: DaemonParams?

    private enum CodingKeys: String, CodingKey {
        case event, method, id, error, params
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        event = try? container.decodeIfPresent(String.self, forKey: .event)
        method = try? container.decodeIfPresent(String.self, forKey: .method)
        id = try? container.decodeIfPresent(Int.self, forKey: .id)
        error = try? container.decodeIfPresent(String.self, forKey: .error)
        params = try? container.decodeIfPresent(DaemonParams.self, forKey: .params)
    }

    var message: DaemonMessage? {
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

    private func eventMessage(named name: String) -> DaemonMessage? {
        guard let known = DaemonEvent(rawValue: name) else { return .other(event: name) }
        switch known {
        case .connected:
            return .connected
        case .logMessage:
            return params?.message.map { .logMessage($0) }
        case .deviceAdded:
            return params?.device.map { .deviceAdded($0) }
        case .deviceRemoved:
            return params?.device.map { .deviceRemoved(id: $0.id) }
        }
    }
}
