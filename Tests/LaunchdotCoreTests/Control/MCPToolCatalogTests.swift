import XCTest
@testable import LaunchdotCore

final class MCPToolCatalogTests: XCTestCase {
    func testEveryControlCommandHasADefinition() {
        let names = MCPToolCatalog.definitions.map(\.name)
        XCTAssertEqual(names, ControlCommand.allCases.map(\.rawValue))
        XCTAssertEqual(names.count, 11)
        XCTAssertEqual(Set(names).count, 11)
    }

    func testEveryDefinitionIsAnObjectSchemaWithoutExtraProperties() {
        for tool in MCPToolCatalog.definitions {
            XCTAssertEqual(tool.inputSchema.type, .object, tool.name)
            XCTAssertFalse(tool.inputSchema.additionalProperties, tool.name)
            XCTAssertFalse(tool.description.isEmpty, tool.name)
        }
    }

    func testRunSchema() {
        let run = MCPToolCatalog.definition(for: .run)
        XCTAssertEqual(Set(run.inputSchema.properties.keys), ["project", "target", "device"])
        XCTAssertNil(run.inputSchema.required)
    }

    func testRequiredArguments() {
        XCTAssertEqual(MCPToolCatalog.definition(for: .openDeepLink).inputSchema.required, ["url"])
        XCTAssertEqual(MCPToolCatalog.definition(for: .bootDevice).inputSchema.required, ["device"])
        XCTAssertNil(MCPToolCatalog.definition(for: .listSessions).inputSchema.required)
    }

    func testReadLogSchemaBoundsTheLineCount() {
        let properties = MCPToolCatalog.definition(for: .readLog).inputSchema.properties
        XCTAssertEqual(properties["lines"]?.type, .integer)
        XCTAssertEqual(properties["lines"]?.minimum, 1)
        XCTAssertEqual(properties["lines"]?.maximum, 2_000)
        XCTAssertEqual(properties["since"]?.type, .integer)
        XCTAssertEqual(properties["session"]?.type, .string)
    }

    func testMappingEveryTool() throws {
        let arguments = MCPToolArguments(project: "isa", target: "dev", device: "Pixel 8", session: "0a1b", lines: 99_999, since: 4, url: "myapp://home")
        let expected: [ControlCommand: ControlRequest] = [
            .listProjects: .listProjects,
            .listDevices: .listDevices,
            .listSessions: .listSessions,
            .run: .run(RunParameters(project: "isa", target: "dev", device: "Pixel 8", workingDirectory: "/work/isa")),
            .hotReload: .hotReload(SessionParameters(session: "0a1b")),
            .hotRestart: .hotRestart(SessionParameters(session: "0a1b")),
            .stop: .stop(SessionParameters(session: "0a1b")),
            .readLog: .readLog(ReadLogParameters(session: "0a1b", lines: 2_000, since: 4)),
            .screenshot: .screenshot(DeviceParameters(device: "Pixel 8")),
            .openDeepLink: .openDeepLink(DeepLinkParameters(url: "myapp://home", device: "Pixel 8")),
            .bootDevice: .bootDevice(BootParameters(device: "Pixel 8"))
        ]
        for tool in ControlCommand.allCases {
            XCTAssertEqual(try MCPToolMapping.request(for: tool, arguments: arguments, workingDirectory: "/work/isa"), expected[tool], tool.rawValue)
        }
    }

    func testMissingRequiredArgumentsThrow() {
        XCTAssertThrowsError(try MCPToolMapping.request(for: .openDeepLink, arguments: MCPToolArguments(), workingDirectory: "/")) {
            XCTAssertEqual($0 as? MCPToolCallError, .missingArgument(.url))
        }
        XCTAssertThrowsError(try MCPToolMapping.request(for: .bootDevice, arguments: MCPToolArguments(), workingDirectory: "/")) {
            XCTAssertEqual($0 as? MCPToolCallError, .missingArgument(.device))
        }
    }

    func testToolCallParamsDecodeNameIntoTheEnumAndDefaultArguments() throws {
        let withArguments = try ControlCodec.decode(MCPToolCallParams.self, from: #"{"name":"read_log","arguments":{"lines":10}}"#)
        XCTAssertEqual(withArguments.tool, .readLog)
        XCTAssertEqual(withArguments.arguments.lines, 10)
        let withoutArguments = try ControlCodec.decode(MCPToolCallParams.self, from: #"{"name":"list_sessions"}"#)
        XCTAssertEqual(withoutArguments.arguments, MCPToolArguments())
        XCTAssertThrowsError(try ControlCodec.decode(MCPToolCallParams.self, from: #"{"name":"explode"}"#)) {
            XCTAssertEqual($0 as? MCPToolCallError, .unknownTool("explode"))
        }
    }

    func testContentCoding() throws {
        let contents: [MCPContent] = [.text("hi"), .image(data: "AQID", mimeType: "image/png")]
        let line = try ControlCodec.encodeString(contents)
        XCTAssertEqual(line, #"[{"text":"hi","type":"text"},{"data":"AQID","mimeType":"image/png","type":"image"}]"#)
        XCTAssertEqual(try ControlCodec.decode([MCPContent].self, from: line), contents)
    }
}
