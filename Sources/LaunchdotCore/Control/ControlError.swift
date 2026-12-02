public enum ControlErrorCode: String, Codable, Sendable {
    case invalidRequest = "invalid_request"
    case noActiveSession = "no_active_session"
    case sessionNotFound = "session_not_found"
    case ambiguousSession = "ambiguous_session"
    case projectNotFound = "project_not_found"
    case ambiguousProject = "ambiguous_project"
    case targetNotFound = "target_not_found"
    case deviceNotFound = "device_not_found"
    case ambiguousDevice = "ambiguous_device"
    case noDeviceSelected = "no_device_selected"
    case unsupported
    case actionFailed = "action_failed"
}

public struct ControlError: Error, Codable, Equatable, Sendable {
    public let code: ControlErrorCode
    public let message: String
    public let details: [String]

    private enum CodingKeys: String, CodingKey {
        case code, message, details
    }

    public init(_ code: ControlErrorCode, _ message: String, details: [String] = []) {
        self.code = code
        self.message = message
        self.details = details
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try container.decode(ControlErrorCode.self, forKey: .code)
        message = try container.decode(String.self, forKey: .message)
        details = try container.decodeIfPresent([String].self, forKey: .details) ?? []
    }

    public var renderedMessage: String {
        ([message] + details).joined(separator: "\n")
    }
}
