import Foundation

enum MCPMethod: String {
    case initialize
    case notificationsInitialized = "notifications/initialized"
    case ping
    case toolsList = "tools/list"
    case toolsCall = "tools/call"
}

struct MCPInitializeParams: Decodable {
    let protocolVersion: String
}

struct MCPToolsCapability: Codable, Equatable {
    let listChanged: Bool
}

struct MCPServerCapabilities: Codable, Equatable {
    let tools: MCPToolsCapability
}

struct MCPImplementation: Codable, Equatable {
    let name: String
    let version: String
}

struct MCPInitializeResult: Codable, Equatable {
    let protocolVersion: String
    let capabilities: MCPServerCapabilities
    let serverInfo: MCPImplementation
}

struct MCPEmptyResult: Codable, Equatable {}

enum MCPSchemaType: String, Codable, Equatable, Sendable {
    case object
    case string
    case integer
}

struct MCPSchemaProperty: Codable, Equatable {
    let type: MCPSchemaType
    let description: String
    let minimum: Int?
    let maximum: Int?
}

struct MCPInputSchema: Codable, Equatable {
    let type: MCPSchemaType
    let properties: [String: MCPSchemaProperty]
    let required: [String]?
    let additionalProperties: Bool
}

struct MCPToolDefinition: Codable, Equatable {
    let name: String
    let description: String
    let inputSchema: MCPInputSchema
}

struct MCPToolsListResult: Codable, Equatable {
    let tools: [MCPToolDefinition]
}

enum MCPContent: Equatable, Sendable {
    case text(String)
    case image(data: String, mimeType: String)
}

extension MCPContent: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, text, data, mimeType
    }

    private enum Kind: String, Codable {
        case text
        case image
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .text:
            self = .text(try container.decode(String.self, forKey: .text))
        case .image:
            self = .image(
                data: try container.decode(String.self, forKey: .data),
                mimeType: try container.decode(String.self, forKey: .mimeType)
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let text):
            try container.encode(Kind.text, forKey: .type)
            try container.encode(text, forKey: .text)
        case .image(let data, let mimeType):
            try container.encode(Kind.image, forKey: .type)
            try container.encode(data, forKey: .data)
            try container.encode(mimeType, forKey: .mimeType)
        }
    }
}

struct MCPToolResult: Codable, Equatable {
    let content: [MCPContent]
    let isError: Bool
}

enum MCPArgument: String, CodingKey, CaseIterable {
    case project
    case target
    case device
    case session
    case lines
    case since
    case url
}

struct MCPToolArguments: Decodable, Equatable {
    var project: String?
    var target: String?
    var device: String?
    var session: String?
    var lines: Int?
    var since: Int?
    var url: String?

    init(
        project: String? = nil,
        target: String? = nil,
        device: String? = nil,
        session: String? = nil,
        lines: Int? = nil,
        since: Int? = nil,
        url: String? = nil
    ) {
        self.project = project
        self.target = target
        self.device = device
        self.session = session
        self.lines = lines
        self.since = since
        self.url = url
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: MCPArgument.self)
        project = try container.decodeIfPresent(String.self, forKey: .project)
        target = try container.decodeIfPresent(String.self, forKey: .target)
        device = try container.decodeIfPresent(String.self, forKey: .device)
        session = try container.decodeIfPresent(String.self, forKey: .session)
        lines = try container.decodeIfPresent(Int.self, forKey: .lines)
        since = try container.decodeIfPresent(Int.self, forKey: .since)
        url = try container.decodeIfPresent(String.self, forKey: .url)
    }
}

enum MCPToolCallError: Error, Equatable {
    case unknownTool(String)
    case missingArgument(MCPArgument)
}

struct MCPToolCallParams: Decodable {
    let tool: ControlCommand
    let arguments: MCPToolArguments

    private enum CodingKeys: String, CodingKey {
        case name, arguments
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let name = try container.decode(String.self, forKey: .name)
        guard let tool = ControlCommand(rawValue: name) else {
            throw MCPToolCallError.unknownTool(name)
        }
        self.tool = tool
        arguments = try container.decodeIfPresent(MCPToolArguments.self, forKey: .arguments) ?? MCPToolArguments()
    }
}
