import XCTest
@testable import LaunchdotCore

final class ControlProtocolTests: XCTestCase {
    private let allRequests: [ControlRequest] = [
        .listProjects,
        .listDevices,
        .listSessions,
        .run(RunParameters(project: "isa", target: "dev", device: "iPhone 17", workingDirectory: "/work/isa")),
        .hotReload(SessionParameters(session: "0a1b2c3d")),
        .hotRestart(SessionParameters()),
        .stop(SessionParameters(session: "0a1b2c3d")),
        .readLog(ReadLogParameters(session: nil, lines: 50, since: 120)),
        .screenshot(DeviceParameters(device: "Pixel 8")),
        .openDeepLink(DeepLinkParameters(url: "myapp://home", device: nil)),
        .bootDevice(BootParameters(device: "Pixel_8_API_34"))
    ]

    private let session = SessionSummary(
        id: "0a1b2c3d-0000-0000-0000-000000000001",
        project: "demo",
        target: "dev",
        deviceId: "sim-1",
        deviceName: "iPhone 17",
        state: .running,
        startedAtEpochSeconds: 1_700_000_000,
        webURL: "http://localhost:8080",
        lastReloadMilliseconds: 312,
        failureSummary: nil,
        isActive: true
    )

    private func allResponses() -> [ControlResponse] {
        [
            .projects([ProjectSummary(id: "/work/demo", name: "demo", root: "/work/demo", workingDirectory: nil, provider: .flutter, source: .detected, targets: ["default"])]),
            .devices([DeviceSummary(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator, state: .booted)]),
            .sessions([session]),
            .session(session),
            .reloaded(ReloadSummary(sessionId: session.id, kind: .reload, durationMilliseconds: 312)),
            .log(LogSummary(sessionId: session.id, lines: ["a", "b"], cursor: 2)),
            .file(FileSummary(path: "/Users/x/Desktop/shot.png")),
            .done(MessageSummary(message: "Booted")),
            .failure(ControlError(.deviceNotFound, "No device", details: ["a", "b"]))
        ]
    }

    func testRequestWireFormatWithoutParameters() throws {
        XCTAssertEqual(try ControlCodec.encodeLine(ControlRequest.listSessions), #"{"command":"list_sessions"}"# + "\n")
    }

    func testRequestWireFormatWithParameters() throws {
        let request = ControlRequest.run(RunParameters(project: "isa", target: "dev", device: nil, workingDirectory: "/work/isa"))
        XCTAssertEqual(
            try ControlCodec.encodeLine(request),
            #"{"command":"run","params":{"project":"isa","target":"dev","workingDirectory":"/work/isa"}}"# + "\n"
        )
    }

    func testEveryRequestRoundTrips() throws {
        XCTAssertEqual(Set(allRequests.map(\.command)), Set(ControlCommand.allCases))
        for request in allRequests {
            let line = try ControlCodec.encodeLine(request)
            XCTAssertEqual(try ControlCodec.decode(ControlRequest.self, from: line), request)
        }
    }

    func testParametersAreOptionalOnDecode() throws {
        XCTAssertEqual(try ControlCodec.decode(ControlRequest.self, from: #"{"command":"hot_reload"}"#), .hotReload(SessionParameters()))
        XCTAssertEqual(try ControlCodec.decode(ControlRequest.self, from: #"{"command":"run"}"#), .run(RunParameters()))
    }

    func testMissingRequiredParametersFail() {
        XCTAssertThrowsError(try ControlCodec.decode(ControlRequest.self, from: #"{"command":"open_deep_link"}"#))
        XCTAssertThrowsError(try ControlCodec.decode(ControlRequest.self, from: #"{"command":"boot_device","params":{}}"#))
    }

    func testUnknownCommandFails() {
        XCTAssertThrowsError(try ControlCodec.decode(ControlRequest.self, from: #"{"command":"explode"}"#))
    }

    func testEveryResponseRoundTrips() throws {
        for response in allResponses() {
            let line = try ControlCodec.encodeLine(response)
            XCTAssertEqual(try ControlCodec.decode(ControlResponse.self, from: line), response)
        }
    }

    func testResponseWireFormat() throws {
        XCTAssertEqual(
            try ControlCodec.encodeLine(ControlResponse.done(MessageSummary(message: "ok"))),
            #"{"data":{"message":"ok"},"kind":"done"}"# + "\n"
        )
    }

    func testFailureWithoutDetailsDecodes() throws {
        let line = #"{"data":{"code":"no_active_session","message":"m"},"kind":"failure"}"#
        XCTAssertEqual(try ControlCodec.decode(ControlResponse.self, from: line), .failure(ControlError(.noActiveSession, "m")))
    }

    func testEncodedLineHasOnlyTheTerminatingNewline() throws {
        let line = try ControlCodec.encodeLine(ControlResponse.log(LogSummary(sessionId: "s", lines: ["a\nb", "c\r\nd"], cursor: 2)))
        XCTAssertEqual(line.filter { $0 == "\n" }.count, 1)
        XCTAssertTrue(line.hasSuffix("\n"))
    }

    func testCommandNamesAreTheMCPToolNames() {
        XCTAssertEqual(
            ControlCommand.allCases.map(\.rawValue),
            ["list_projects", "list_devices", "list_sessions", "run", "hot_reload", "hot_restart", "stop", "read_log", "screenshot", "open_deep_link", "boot_device"]
        )
    }

    func testSessionStateMirrorsRunStatus() {
        let statuses: [RunStatus] = [.starting, .building, .running, .reloading, .stopped, .failed]
        XCTAssertEqual(statuses.map { SessionState($0).rawValue }, statuses.map(\.rawValue))
    }

    func testProjectSummaryFromDetectedProject() {
        let detected = ControlFixtures.detected("isa", root: "/work/isa", workingDirectory: "packages/app", targets: ["dev", "stage"])
        let summary = ProjectSummary(detected)
        XCTAssertEqual(summary.name, "isa")
        XCTAssertEqual(summary.root, "/work/isa")
        XCTAssertEqual(summary.workingDirectory, "packages/app")
        XCTAssertEqual(summary.targets, ["dev", "stage"])
        XCTAssertEqual(summary.source, .detected)
    }

    func testDeviceSummaryFromDevice() {
        let device = ControlFixtures.device("emu-1", name: "Pixel 8", platform: .android, kind: .emulator, state: .available)
        XCTAssertEqual(
            DeviceSummary(device),
            DeviceSummary(id: "emu-1", name: "Pixel 8", platform: .android, kind: .emulator, state: .available)
        )
    }

    func testLogLineClamp() {
        XCTAssertEqual(ControlLimits.clampedLogLines(nil), 200)
        XCTAssertEqual(ControlLimits.clampedLogLines(0), 1)
        XCTAssertEqual(ControlLimits.clampedLogLines(99_999), 2_000)
    }
}
