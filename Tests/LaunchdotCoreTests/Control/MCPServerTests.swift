import XCTest
@testable import LaunchdotCore

private final class FakeTransport: ControlTransport, @unchecked Sendable {
    private let received = LockedValue<[ControlRequest]>([])
    private let outcome: @Sendable (ControlRequest) throws -> ControlResponse

    init(outcome: @escaping @Sendable (ControlRequest) throws -> ControlResponse) {
        self.outcome = outcome
    }

    var requests: [ControlRequest] { received.value }

    func send(_ request: ControlRequest) async throws -> ControlResponse {
        received.mutate { $0.append(request) }
        return try outcome(request)
    }
}

final class MCPServerTests: XCTestCase {
    private func makeServer(
        reply: ControlResponse = .done(MessageSummary(message: "ok")),
        readFile: @escaping @Sendable (String) throws -> Data = { _ in Data() }
    ) -> (server: MCPServer, transport: FakeTransport) {
        let transport = FakeTransport { _ in reply }
        return (MCPServer(transport: transport, workingDirectory: "/work/isa", version: "9.9.9", readFile: readFile), transport)
    }

    private func send(_ server: MCPServer, _ json: String) async throws -> String {
        let reply = await server.handle(line: json)
        return try XCTUnwrap(reply)
    }

    private func call(_ name: String, arguments: String? = nil, id: Int = 7) -> String {
        let argumentsPart = arguments.map { #","arguments":\#($0)"# } ?? ""
        return #"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"name":"\#(name)"\#(argumentsPart)}}"#
    }

    private func toolResult(_ line: String) throws -> MCPToolResult {
        try ControlCodec.decode(JSONRPCSuccess<MCPToolResult>.self, from: line).result
    }

    private func failure(_ line: String) throws -> JSONRPCFailure {
        try ControlCodec.decode(JSONRPCFailure.self, from: line)
    }

    private func initialize(_ version: String) -> String {
        #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"\#(version)","capabilities":{},"clientInfo":{"name":"t","version":"1"}}}"#
    }

    func testInitializeEchoesASupportedProtocolVersion() async throws {
        let line = try await send(makeServer().server, initialize("2025-06-18"))
        let response = try ControlCodec.decode(JSONRPCSuccess<MCPInitializeResult>.self, from: line)
        XCTAssertEqual(response.id, .number(1))
        XCTAssertEqual(response.result.protocolVersion, "2025-06-18")
        XCTAssertFalse(response.result.capabilities.tools.listChanged)
        XCTAssertEqual(response.result.serverInfo, MCPImplementation(name: "launchdot", version: "9.9.9"))
    }

    func testInitializeFallsBackToTheLatestVersion() async throws {
        let line = try await send(makeServer().server, initialize("1999-01-01"))
        XCTAssertEqual(try ControlCodec.decode(JSONRPCSuccess<MCPInitializeResult>.self, from: line).result.protocolVersion, "2025-11-25")
    }

    func testInitializeWithoutParamsIsInvalidParams() async throws {
        let line = try await send(makeServer().server, #"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#)
        XCTAssertEqual(try failure(line).error.code, -32602)
    }

    func testInitializedNotificationGetsNoResponse() async {
        let reply = await makeServer().server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        XCTAssertNil(reply)
    }

    func testUnknownNotificationGetsNoResponse() async {
        let reply = await makeServer().server.handle(line: #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{}}"#)
        XCTAssertNil(reply)
    }

    func testPingReturnsAnEmptyResultAndKeepsAStringId() async throws {
        let line = try await send(makeServer().server, #"{"jsonrpc":"2.0","id":"abc","method":"ping"}"#)
        let response = try ControlCodec.decode(JSONRPCSuccess<MCPEmptyResult>.self, from: line)
        XCTAssertEqual(response.id, .string("abc"))
        XCTAssertTrue(line.contains(#""result":{}"#))
    }

    func testUnknownMethodIsMethodNotFound() async throws {
        let line = try await send(makeServer().server, #"{"jsonrpc":"2.0","id":5,"method":"resources/list"}"#)
        let response = try failure(line)
        XCTAssertEqual(response.error.code, -32601)
        XCTAssertEqual(response.id, .number(5))
    }

    func testGarbageIsAParseErrorWithANullId() async throws {
        let line = try await send(makeServer().server, "{not json")
        XCTAssertEqual(try failure(line).error.code, -32700)
        XCTAssertTrue(line.contains(#""id":null"#))
    }

    func testNonObjectIsAnInvalidRequest() async throws {
        let line = try await send(makeServer().server, "[1,2]")
        XCTAssertEqual(try failure(line).error.code, -32600)
    }

    func testToolsListExposesEveryControlCommand() async throws {
        let line = try await send(makeServer().server, #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        let tools = try ControlCodec.decode(JSONRPCSuccess<MCPToolsListResult>.self, from: line).result.tools
        XCTAssertEqual(tools.map(\.name), ControlCommand.allCases.map(\.rawValue))
        XCTAssertFalse(line.contains(#""required":[]"#))
        let deepLink = try XCTUnwrap(tools.first { $0.name == "open_deep_link" })
        XCTAssertEqual(deepLink.inputSchema.required, ["url"])
        XCTAssertEqual(deepLink.inputSchema.properties["url"]?.type, .string)
    }

    func testCallListProjectsMapsToTheControlRequest() async throws {
        let reply = ControlResponse.projects([])
        let (server, transport) = makeServer(reply: reply)
        let result = try toolResult(try await send(server, call("list_projects")))
        XCTAssertEqual(transport.requests, [.listProjects])
        XCTAssertFalse(result.isError)
        guard case .text(let text) = result.content.first else { return XCTFail("Expected text") }
        XCTAssertEqual(try ControlCodec.decode(ControlResponse.self, from: text), reply)
    }

    func testCallRunPassesArgumentsAndTheWorkingDirectory() async throws {
        let (server, transport) = makeServer()
        _ = try await send(server, call("run", arguments: #"{"project":"isa","target":"dev"}"#))
        XCTAssertEqual(transport.requests, [.run(RunParameters(project: "isa", target: "dev", device: nil, workingDirectory: "/work/isa"))])
    }

    func testCallRunWithAPathLikeProjectSendsTheAbsolutePathAsTheProject() async throws {
        let (server, transport) = makeServer()
        _ = try await send(server, call("run", arguments: #"{"project":".","device":"pixel"}"#))
        _ = try await send(server, call("run", arguments: #"{"project":"../app"}"#))
        _ = try await send(server, call("run", arguments: #"{"project":"/tmp/x"}"#))
        XCTAssertEqual(transport.requests, [
            .run(RunParameters(project: "/work/isa", target: nil, device: "pixel", workingDirectory: "/work/isa")),
            .run(RunParameters(project: "/work/app", target: nil, device: nil, workingDirectory: "/work/isa")),
            .run(RunParameters(project: "/tmp/x", target: nil, device: nil, workingDirectory: "/work/isa")),
        ])
    }

    func testCallReadLogClampsTheLineCount() async throws {
        let (server, transport) = makeServer()
        _ = try await send(server, call("read_log", arguments: #"{"lines":99999}"#))
        XCTAssertEqual(transport.requests, [.readLog(ReadLogParameters(session: nil, lines: 2_000, since: nil))])
    }

    func testCallReadLogReturnsLinesAndCursor() async throws {
        let (server, _) = makeServer(reply: .log(LogSummary(sessionId: "s", lines: ["a", "b"], cursor: 7)))
        let result = try toolResult(try await send(server, call("read_log")))
        XCTAssertEqual(result.content, [.text("a\nb"), .text("cursor: 7")])
        XCTAssertFalse(result.isError)
    }

    func testCallWithoutArgumentsUsesTheDefaultSession() async throws {
        let (server, transport) = makeServer()
        _ = try await send(server, call("hot_reload"))
        XCTAssertEqual(transport.requests, [.hotReload(SessionParameters())])
    }

    func testUnknownToolIsInvalidParams() async throws {
        let response = try failure(try await send(makeServer().server, call("explode")))
        XCTAssertEqual(response.error.code, -32602)
        XCTAssertTrue(response.error.message.contains("explode"))
    }

    func testMissingRequiredArgumentIsInvalidParams() async throws {
        let (server, transport) = makeServer()
        let response = try failure(try await send(server, call("open_deep_link", arguments: "{}")))
        XCTAssertEqual(response.error.code, -32602)
        XCTAssertTrue(response.error.message.contains("url"))
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testWrongArgumentTypeIsInvalidParams() async throws {
        let response = try failure(try await send(makeServer().server, call("read_log", arguments: #"{"lines":"ten"}"#)))
        XCTAssertEqual(response.error.code, -32602)
    }

    func testFailureResponseBecomesAToolErrorResult() async throws {
        let reply = ControlResponse.failure(ControlError(.deviceNotFound, "No device", details: ["x"]))
        let result = try toolResult(try await send(makeServer(reply: reply).server, call("screenshot")))
        XCTAssertTrue(result.isError)
        XCTAssertEqual(result.content, [.text("No device\nx")])
    }

    func testTransportErrorBecomesAToolErrorResult() async throws {
        let transport = FakeTransport { _ in throw AppConnectorError.appDidNotStart }
        let server = MCPServer(transport: transport, workingDirectory: "/", version: "1")
        let result = try toolResult(try await send(server, call("list_sessions")))
        XCTAssertTrue(result.isError)
        guard case .text(let text) = result.content.first else { return XCTFail("Expected text") }
        XCTAssertTrue(text.contains("did not begin listening"))
    }

    func testScreenshotReturnsAnImageBlockAndThePath() async throws {
        let (server, _) = makeServer(reply: .file(FileSummary(path: "/tmp/shot.png")), readFile: { _ in Data([1, 2, 3]) })
        let result = try toolResult(try await send(server, call("screenshot")))
        XCTAssertFalse(result.isError)
        XCTAssertEqual(result.content, [.image(data: "AQID", mimeType: "image/png"), .text("Screenshot saved to /tmp/shot.png")])
    }

    func testScreenshotFallsBackToThePathWhenTheFileIsUnreadable() async throws {
        let (server, _) = makeServer(reply: .file(FileSummary(path: "/tmp/shot.png")), readFile: { _ in throw CocoaError(.fileNoSuchFile) })
        let result = try toolResult(try await send(server, call("screenshot")))
        XCTAssertFalse(result.isError)
        XCTAssertEqual(result.content, [.text("Screenshot saved to /tmp/shot.png")])
    }

    func testJpegScreenshotUsesTheJpegMimeType() async throws {
        let (server, _) = makeServer(reply: .file(FileSummary(path: "/tmp/a.JPG")), readFile: { _ in Data([1, 2, 3]) })
        let result = try toolResult(try await send(server, call("screenshot")))
        XCTAssertEqual(result.content.first, .image(data: "AQID", mimeType: "image/jpeg"))
    }
}
