import Foundation

public struct MCPServer: Sendable {
    static let supportedProtocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    static let serverName = "launchdot"

    private let transport: any ControlTransport
    private let workingDirectory: String
    private let version: String
    private let readFile: @Sendable (String) throws -> Data

    public init(
        transport: any ControlTransport,
        workingDirectory: String,
        version: String,
        readFile: @escaping @Sendable (String) throws -> Data = { try Data(contentsOf: URL(fileURLWithPath: $0)) }
    ) {
        self.transport = transport
        self.workingDirectory = workingDirectory
        self.version = version
        self.readFile = readFile
    }

    public func handle(line: String) async -> String? {
        let envelope: JSONRPCEnvelope
        do {
            envelope = try ControlCodec.decode(JSONRPCEnvelope.self, from: line)
        } catch let error as DecodingError {
            if case .dataCorrupted = error {
                return failure(nil, .parseError, "The message is not valid JSON.")
            }
            return failure(nil, .invalidRequest, "The message is not a JSON-RPC request object.")
        } catch {
            return failure(nil, .parseError, "The message could not be read.")
        }
        guard let id = envelope.id else { return nil }
        guard let rawMethod = envelope.method else {
            return failure(id, .invalidRequest, "The request has no method.")
        }
        guard let method = MCPMethod(rawValue: rawMethod) else {
            return failure(id, .methodNotFound, "Method not found: \(rawMethod)")
        }
        switch method {
        case .initialize:
            return initialize(line, id: id)
        case .notificationsInitialized, .ping:
            return success(id, MCPEmptyResult())
        case .toolsList:
            return success(id, MCPToolsListResult(tools: MCPToolCatalog.definitions))
        case .toolsCall:
            return await callTool(line, id: id)
        }
    }

    private func initialize(_ line: String, id: JSONRPCID) -> String? {
        guard
            let request = try? ControlCodec.decode(JSONRPCRequest<MCPInitializeParams>.self, from: line),
            let params = request.params
        else {
            return failure(id, .invalidParams, "initialize requires a protocolVersion.")
        }
        let negotiated = Self.supportedProtocolVersions.contains(params.protocolVersion)
            ? params.protocolVersion
            : Self.supportedProtocolVersions[0]
        return success(id, MCPInitializeResult(
            protocolVersion: negotiated,
            capabilities: MCPServerCapabilities(tools: MCPToolsCapability(listChanged: false)),
            serverInfo: MCPImplementation(name: Self.serverName, version: version)
        ))
    }

    private func callTool(_ line: String, id: JSONRPCID) async -> String? {
        let params: MCPToolCallParams
        do {
            guard let decoded = try ControlCodec.decode(JSONRPCRequest<MCPToolCallParams>.self, from: line).params else {
                return failure(id, .invalidParams, "tools/call requires params.")
            }
            params = decoded
        } catch MCPToolCallError.unknownTool(let name) {
            return failure(id, .invalidParams, "Unknown tool: \(name)")
        } catch {
            return failure(id, .invalidParams, "The tools/call params are invalid.")
        }
        let request: ControlRequest
        do {
            request = try MCPToolMapping.request(for: params.tool, arguments: params.arguments, workingDirectory: workingDirectory)
        } catch MCPToolCallError.missingArgument(let argument) {
            return failure(id, .invalidParams, "Missing required argument: \(argument.rawValue)")
        } catch {
            return failure(id, .invalidParams, "The tool arguments are invalid.")
        }
        return success(id, await execute(request))
    }

    private func execute(_ request: ControlRequest) async -> MCPToolResult {
        do {
            return result(for: try await transport.send(request))
        } catch {
            return MCPToolResult(content: [.text(error.localizedDescription)], isError: true)
        }
    }

    private func result(for response: ControlResponse) -> MCPToolResult {
        switch response {
        case .failure(let error):
            return MCPToolResult(content: [.text(error.renderedMessage)], isError: true)
        case .log(let log):
            return MCPToolResult(
                content: [.text(log.lines.joined(separator: "\n")), .text("cursor: \(log.cursor)")],
                isError: false
            )
        case .file(let file):
            return screenshotResult(path: file.path)
        default:
            let text = (try? ControlCodec.encodeString(response)) ?? ""
            return MCPToolResult(content: [.text(text)], isError: false)
        }
    }

    private func screenshotResult(path: String) -> MCPToolResult {
        let caption = MCPContent.text("Screenshot saved to \(path)")
        guard let data = try? readFile(path) else {
            return MCPToolResult(content: [caption], isError: false)
        }
        return MCPToolResult(
            content: [.image(data: data.base64EncodedString(), mimeType: Self.mimeType(forPath: path)), caption],
            isError: false
        )
    }

    private static func mimeType(forPath path: String) -> String {
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        default: return "image/png"
        }
    }

    private func success<Payload: Codable>(_ id: JSONRPCID, _ payload: Payload) -> String? {
        try? ControlCodec.encodeLine(JSONRPCSuccess(id: id, result: payload))
    }

    private func failure(_ id: JSONRPCID?, _ code: JSONRPCErrorCode, _ message: String) -> String? {
        try? ControlCodec.encodeLine(JSONRPCFailure(id: id, code: code, message: message))
    }
}
