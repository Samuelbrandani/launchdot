# Plan 08 — Control Surface Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let scripts and coding agents drive Launchdot: a Unix-socket control server inside the app, a `launchdot` CLI, and a `launchdot mcp` stdio MCP server, all backed by one typed request/response protocol.

**Architecture:** `ControlRequest` / `ControlResponse` are Codable enums, one JSON object per line. `ControlServer` (actor, Darwin socket + `DispatchSource` accept, no polling) decodes lines and calls a `ControlHandler`; the app's handler (`LiveControlHandler`, main actor) resolves defaults (project from cwd, active session, last used target/device) and delegates to `SessionStore` and `DeviceActionRunner`. `ControlClient` talks to the socket; `AppConnector` launches the app with `open -g -b` and retries with backoff. `MCPServer` is a pure line-in/line-out JSON-RPC 2.0 dispatcher with typed structs; each tool maps 1:1 to a `ControlRequest`. The `launchdot` executable only parses arguments and does stdio.

**Tech Stack:** Swift 5.10 tools, macOS 14+, Darwin sockets, Dispatch, Foundation, Observation, XCTest, `swift-argument-parser` (the only new dependency).

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §8, §11.9 (device actions from §6 through plan 06).

**Depends on:** Plan 01 (model, `SessionStore`, `LineSplitter`, test helpers `LockedValue`/`eventually`/`FakeRunHandle`/`FakeProvider`), Plan 02 (`DetectedProject`, `ProjectCatalog`, `PreferencesStore`, `LastSelection`, `EnvironmentStore`, `ConfigLoader`), Plan 03 (`DeviceCatalog`, `DeviceState`, `FlutterSDK`, `DiscoveryInterest`), Plan 04 (`LaunchdotUI`, `AppModel`, the `AppDelegate` composition root, `project.yml`), Plan 05 (`SessionLog.totalLineCount`, the batching `SessionStore`, `QuitCoordinator` in the delegate), Plan 06 (`DeviceAction`, `DeviceActionRunner`, `DeviceActionResult`, `AppModel.devicePanel`, `DevicesPanelModel.toolbox`, the delegate's `deviceCatalog`), Plan 09 (`CommandProvider.provider(forRoot:block:environment:)`). Execution order: 01 → 02 → (03, 04, 09) → 05 → 07 → 06 → 10 → 08; every dependency has landed when this plan starts. Plan 10 landed first and already carries Task 9 (`CLIInstaller`) and Task 14 (`CLIInstallSection`), and it replaced `dotPanel.show()` in `AppDelegate` with `chrome = ChromeAssembly(...)`; Tasks 9, 14 and 15 say how to proceed. Edits to earlier plans' files are exact before/after diffs (Tasks 7, 8, 15).

**APIs of other plans used here (as those plans write them):**
- `Device.init(id:name:platform:kind:state:)` (Plan 03 adds `state`). Only `ControlFixtures.device` (Task 2) and `ControlBootstrap` (Task 15) construct it.
- `DetectedProject(project:targets:source:)` public init (Plan 02). Only `ControlFixtures.detected` constructs it.
- `LastSelection(targetName:deviceId:)` (Plan 02) and `FlutterSDK(project:home:)` (Plan 03). Only `ControlBootstrap` uses them.
- `CorePreferences.lastSelection` is keyed by `Project.id`.
- App bundle identifier is `com.samuelbrandani.launchdot`, the `PRODUCT_BUNDLE_IDENTIFIER` of Plan 04's `project.yml` (target, project and scheme `Launchdot`).

**Conventions for every task:**
- No comments in code. Names carry the meaning.
- Wire strings live in typed enums (`ControlCommand`, `ControlResponseKind`, `MCPMethod`, `MCPArgument`, `JSONRPCErrorCode`); JSON is always decoded into typed structs, never `[String: Any]`.
- Darwin calls are always qualified (`Darwin.read`, `Darwin.close`, …) because types here define methods with the same names.
- Commit messages: Conventional Commits, English, no trailers of any kind.

**Wire format (fixed by this plan):**
- Request line: `{"command":"run","params":{"project":"isa","target":"dev"}}`; `params` omitted for `list_*`.
- Response line: `{"data":<payload>,"kind":"projects"}`; failures are `{"data":{"code":"…","message":"…","details":[…]},"kind":"failure"}`.
- Command names equal the MCP tool names (`list_projects`, `list_devices`, `list_sessions`, `run`, `hot_reload`, `hot_restart`, `stop`, `read_log`, `screenshot`, `open_deep_link`, `boot_device`).
- `read_log --since N` is a line cursor: every `log` response carries `cursor` (total lines ever appended); passing it back returns only newer lines. The cursor is Plan 05's `SessionLog.totalLineCount` (Task 7).

---

## Deviations from the interface contract

1. MCP types, `AppConnector`, `ControlTextFormatter`, `CLIInstaller`, `ControlSources` and `LiveControlHandler` live in `LaunchdotCore/Control/` (contract names only the protocol, server and client there). Reason: executable targets cannot be imported by tests cleanly, so everything testable stays in Core; `Sources/launchdot-cli/` holds only argument parsing and stdio.
2. Additive edits to Plan 01/05 files: `LogWindow` + `SessionLog.window(after:limit:)` over Plan 05's `totalLineCount`, `SessionStore.reload/restart` now return `Duration` (`@discardableResult`), `FakeProvider` accepts `[any RunHandle]`.
3. CLI is embedded at `Contents/Helpers/launchdot` (not `Contents/MacOS`, which would collide with `Launchdot` on case-insensitive APFS); needs a `project.yml` script phase (Task 15).
4. Bundle identifier constant `ControlPaths.appBundleIdentifier` is introduced here.

---

## File structure

```
Package.swift                                              (modify)
Sources/LaunchdotCore/Control/
  ControlPaths.swift             socket URL, bundle identifier
  ControlCommand.swift           ControlCommand, ControlLimits
  ControlModels.swift            summaries, parameters, Duration helper
  ControlError.swift             ControlErrorCode, ControlError
  ControlRequest.swift           ControlRequest + Codable
  ControlResponse.swift          ControlResponse, ControlResponseKind + Codable
  ControlCodec.swift             one-line JSON encode/decode
  Socket/SocketError.swift       SocketOperation, SocketError
  Socket/SocketAddress.swift     sockaddr_un, SocketFactory
  Socket/SocketConnection.swift  line-framed blocking/async connection
  ControlServer.swift            ControlHandler, ControlServer
  ControlClient.swift            ControlTransport, ControlClient, ControlClientError
  AppConnector.swift             AppLaunching, OpenCommandLauncher, AppConnector
  ControlResolver.swift          project/target/device/session defaults
  ControlSources.swift           closures the app wires in
  LiveControlHandler.swift       ControlHandler over SessionStore
  CLIInstaller.swift             symlink into ~/.local/bin
  ControlTextFormatter.swift     CLI text output
  MCP/JSONRPC.swift              JSON-RPC typed envelopes
  MCP/MCPModels.swift            MCP results, content, schema, arguments
  MCP/MCPToolCatalog.swift       tools/list definitions + request mapping
  MCP/MCPServer.swift            line dispatcher
Sources/LaunchdotCore/Sessions/SessionLog.swift            (modify)
Sources/LaunchdotCore/Sessions/SessionStore.swift          (modify)
Sources/launchdot-cli/
  LaunchdotCommand.swift         @main root command
  CLIRunner.swift                connector, output, StandardStream
  Commands.swift                 subcommands
Sources/LaunchdotUI/Settings/CLIInstallSection.swift      (Plan 04 target; mounted by Plan 10)
Sources/App/ControlBootstrap.swift                         (Plan 04 target)
Sources/App/AppDelegate.swift                              (modify)
project.yml                                                (modify)
Tests/LaunchdotCoreTests/Support/Fakes.swift               (modify)
Tests/LaunchdotCoreTests/Control/…                         one test file per task
Tests/LaunchdotCoreTests/Support/ControlFixtures.swift, ControlFakes.swift, ControlHarness.swift
```

---

### Task 1: Package manifest, CLI entry scaffold, control paths

**Files:**
- Modify: `Package.swift`
- Create: `Sources/launchdot-cli/LaunchdotCommand.swift`
- Create: `Sources/LaunchdotCore/Control/ControlPaths.swift`
- Test: `Tests/LaunchdotCoreTests/Control/ControlPathsTests.swift`

- [ ] **Step 1: Write the manifest**

`Package.swift` is shown as it stands after Plans 01–04 plus this plan. Lines added by this plan: the `.executable` product, the `swift-argument-parser` dependency and the `launchdot` executable target. `Yams`, `LaunchdotUI` and `LaunchdotUITests` come from Plans 02 and 04; if they do not exist yet, leave them out and keep everything else.

```swift
// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Launchdot",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LaunchdotCore", targets: ["LaunchdotCore"]),
        .library(name: "LaunchdotUI", targets: ["LaunchdotUI"]),
        .executable(name: "launchdot", targets: ["launchdot"])
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.0"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0")
    ],
    targets: [
        .target(
            name: "LaunchdotCore",
            dependencies: [.product(name: "Yams", package: "Yams")]
        ),
        .target(name: "LaunchdotUI", dependencies: ["LaunchdotCore"]),
        .executableTarget(
            name: "launchdot",
            dependencies: [
                "LaunchdotCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            path: "Sources/launchdot-cli"
        ),
        .testTarget(
            name: "LaunchdotCoreTests",
            dependencies: ["LaunchdotCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "LaunchdotUITests", dependencies: ["LaunchdotUI"])
    ]
)
```

- [ ] **Step 2: Write the entry scaffold**

`Sources/launchdot-cli/LaunchdotCommand.swift` (not named `main.swift` because of `@main`):

```swift
import ArgumentParser

@main
struct LaunchdotCommand: AsyncParsableCommand {
    static let versionString = "0.1.0"

    static let configuration = CommandConfiguration(
        commandName: "launchdot",
        abstract: "Control Launchdot from the terminal.",
        version: versionString,
        subcommands: []
    )
}
```

- [ ] **Step 3: Verify the target builds**

Run: `swift build --product launchdot && .build/debug/launchdot --help`
Expected: `Build complete!`, then help output starting with `OVERVIEW: Control Launchdot from the terminal.`

- [ ] **Step 4: Write the failing test**

`Tests/LaunchdotCoreTests/Control/ControlPathsTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ControlPathsTests: XCTestCase {
    func testSocketLivesInApplicationSupport() {
        let home = URL(fileURLWithPath: "/Users/dev")
        XCTAssertEqual(
            ControlPaths.socketURL(home: home).path,
            "/Users/dev/Library/Application Support/Launchdot/launchdot.sock"
        )
    }

    func testBundleIdentifier() {
        XCTAssertEqual(ControlPaths.appBundleIdentifier, "com.samuelbrandani.launchdot")
    }
}
```

- [ ] **Step 5: Run the test to verify it fails**

Run: `swift test --filter ControlPathsTests`
Expected: build failure, `cannot find 'ControlPaths' in scope`.

- [ ] **Step 6: Implement**

`Sources/LaunchdotCore/Control/ControlPaths.swift`:

```swift
import Foundation

public enum ControlPaths {
    public static let appBundleIdentifier = "com.samuelbrandani.launchdot"

    public static func socketURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Library/Application Support/Launchdot/launchdot.sock")
    }
}
```

- [ ] **Step 7: Run the test to verify it passes**

Run: `swift test --filter ControlPathsTests`
Expected: `Executed 2 tests, with 0 failures`.

- [ ] **Step 8: Commit**

```bash
git add Package.swift Sources/launchdot-cli Sources/LaunchdotCore/Control/ControlPaths.swift Tests/LaunchdotCoreTests/Control/ControlPathsTests.swift
git commit -m "feat(control): add launchdot executable target and control paths"
```

---

### Task 2: Wire model — commands, summaries, requests, responses, codec

**Files:**
- Create: `Sources/LaunchdotCore/Control/ControlCommand.swift`, `ControlModels.swift`, `ControlError.swift`, `ControlRequest.swift`, `ControlResponse.swift`, `ControlCodec.swift`
- Create: `Tests/LaunchdotCoreTests/Support/ControlFixtures.swift`
- Test: `Tests/LaunchdotCoreTests/Control/ControlProtocolTests.swift`

- [ ] **Step 1: Write the fixtures**

`Tests/LaunchdotCoreTests/Support/ControlFixtures.swift`:

```swift
import Foundation
@testable import LaunchdotCore

enum ControlFixtures {
    static func detected(
        _ name: String,
        root: String,
        workingDirectory: String? = nil,
        targets: [String] = ["default"]
    ) -> DetectedProject {
        DetectedProject(
            project: Project(name: name, root: URL(fileURLWithPath: root), workingDirectory: workingDirectory),
            targets: targets.map { Target(name: $0) },
            source: .detected
        )
    }

    static func device(
        _ id: String,
        name: String? = nil,
        platform: DevicePlatform = .ios,
        kind: DeviceKind = .simulator,
        state: DeviceState = .booted
    ) -> Device {
        Device(id: id, name: name ?? id, platform: platform, kind: kind, state: state)
    }
}
```

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/Control/ControlProtocolTests.swift`:

```swift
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
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter ControlProtocolTests`
Expected: build failure, `cannot find 'ControlRequest' in scope`.

- [ ] **Step 4: Implement commands and limits**

`Sources/LaunchdotCore/Control/ControlCommand.swift`:

```swift
public enum ControlCommand: String, Codable, CaseIterable, Sendable {
    case listProjects = "list_projects"
    case listDevices = "list_devices"
    case listSessions = "list_sessions"
    case run
    case hotReload = "hot_reload"
    case hotRestart = "hot_restart"
    case stop
    case readLog = "read_log"
    case screenshot
    case openDeepLink = "open_deep_link"
    case bootDevice = "boot_device"
}

public enum ControlLimits {
    public static let maxLogLines = 2_000
    public static let defaultLogLines = 200
    public static let maxMessageBytes = 16 * 1024 * 1024

    public static func clampedLogLines(_ requested: Int?) -> Int {
        min(max(requested ?? defaultLogLines, 1), maxLogLines)
    }
}
```

- [ ] **Step 5: Implement errors**

`Sources/LaunchdotCore/Control/ControlError.swift`:

```swift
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
```

- [ ] **Step 6: Implement models**

`Sources/LaunchdotCore/Control/ControlModels.swift`:

```swift
import Foundation

public struct ProjectSummary: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let root: String
    public let workingDirectory: String?
    public let provider: ProviderKind
    public let source: ConfigSource
    public let targets: [String]
}

extension ProjectSummary {
    init(_ detected: DetectedProject) {
        self.init(
            id: detected.project.id,
            name: detected.project.name,
            root: detected.project.root.path,
            workingDirectory: detected.project.workingDirectory,
            provider: detected.project.provider,
            source: detected.source,
            targets: detected.targets.map(\.name)
        )
    }
}

public struct DeviceSummary: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let platform: DevicePlatform
    public let kind: DeviceKind
    public let state: DeviceState
}

extension DeviceSummary {
    init(_ device: Device) {
        self.init(id: device.id, name: device.name, platform: device.platform, kind: device.kind, state: device.state)
    }
}

public enum SessionState: String, Codable, Sendable {
    case starting
    case building
    case running
    case reloading
    case stopped
    case failed
}

extension SessionState {
    init(_ status: RunStatus) {
        switch status {
        case .starting: self = .starting
        case .building: self = .building
        case .running: self = .running
        case .reloading: self = .reloading
        case .stopped: self = .stopped
        case .failed: self = .failed
        }
    }
}

public struct SessionSummary: Codable, Equatable, Sendable {
    public let id: String
    public let project: String
    public let target: String
    public let deviceId: String
    public let deviceName: String
    public let state: SessionState
    public let startedAtEpochSeconds: Int
    public let webURL: String?
    public let lastReloadMilliseconds: Int?
    public let failureSummary: String?
    public let isActive: Bool
}

public enum ReloadKind: String, Codable, Sendable {
    case reload
    case restart
}

public struct ReloadSummary: Codable, Equatable, Sendable {
    public let sessionId: String
    public let kind: ReloadKind
    public let durationMilliseconds: Int
}

public struct LogSummary: Codable, Equatable, Sendable {
    public let sessionId: String
    public let lines: [String]
    public let cursor: Int
}

public struct FileSummary: Codable, Equatable, Sendable {
    public let path: String
}

public struct MessageSummary: Codable, Equatable, Sendable {
    public let message: String
}

public struct RunParameters: Codable, Equatable, Sendable {
    public var project: String?
    public var target: String?
    public var device: String?
    public var workingDirectory: String?

    public init(project: String? = nil, target: String? = nil, device: String? = nil, workingDirectory: String? = nil) {
        self.project = project
        self.target = target
        self.device = device
        self.workingDirectory = workingDirectory
    }
}

public struct SessionParameters: Codable, Equatable, Sendable {
    public var session: String?

    public init(session: String? = nil) {
        self.session = session
    }
}

public struct ReadLogParameters: Codable, Equatable, Sendable {
    public var session: String?
    public var lines: Int?
    public var since: Int?

    public init(session: String? = nil, lines: Int? = nil, since: Int? = nil) {
        self.session = session
        self.lines = lines
        self.since = since
    }
}

public struct DeviceParameters: Codable, Equatable, Sendable {
    public var device: String?

    public init(device: String? = nil) {
        self.device = device
    }
}

public struct DeepLinkParameters: Codable, Equatable, Sendable {
    public var url: String
    public var device: String?

    public init(url: String, device: String? = nil) {
        self.url = url
        self.device = device
    }
}

public struct BootParameters: Codable, Equatable, Sendable {
    public var device: String

    public init(device: String) {
        self.device = device
    }
}

extension Duration {
    var wholeMilliseconds: Int {
        let parts = components
        return Int(parts.seconds) * 1_000 + Int(parts.attoseconds / 1_000_000_000_000_000)
    }
}
```

- [ ] **Step 7: Implement request and response enums**

`Sources/LaunchdotCore/Control/ControlRequest.swift`:

```swift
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
```

`Sources/LaunchdotCore/Control/ControlResponse.swift`:

```swift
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
```

`Sources/LaunchdotCore/Control/ControlCodec.swift`:

```swift
import Foundation

public enum ControlCodec {
    public static func encodeString<Value: Encodable>(_ value: Value) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    public static func encodeLine<Value: Encodable>(_ value: Value) throws -> String {
        try encodeString(value) + "\n"
    }

    public static func decode<Value: Decodable>(_ type: Value.Type, from line: String) throws -> Value {
        try JSONDecoder().decode(type, from: Data(line.utf8))
    }
}
```

- [ ] **Step 8: Run the test to verify it passes**

Run: `swift test --filter ControlProtocolTests`
Expected: `Executed 15 tests, with 0 failures`.

- [ ] **Step 9: Commit**

```bash
git add Sources/LaunchdotCore/Control Tests/LaunchdotCoreTests/Support/ControlFixtures.swift Tests/LaunchdotCoreTests/Control/ControlProtocolTests.swift
git commit -m "feat(control): add typed control request and response protocol"
```

---

### Task 3: Socket primitives

Darwin `socket`/`bind`/`listen`/`accept` with `DispatchSource` readiness is used instead of `NWListener`: it gives deterministic `chmod`, stale-socket handling and `FD_CLOEXEC`, and the kernel wakes us, so there is no polling. `sun_path` is 104 bytes including the NUL, so paths are validated, never truncated.

**Files:**
- Create: `Sources/LaunchdotCore/Control/Socket/SocketError.swift`, `SocketAddress.swift`, `SocketConnection.swift`
- Test: `Tests/LaunchdotCoreTests/Control/SocketConnectionTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/Control/SocketConnectionTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class SocketConnectionTests: XCTestCase {
    private func makePair(
        readerTimeoutSeconds: Int? = nil,
        readerMaxBytes: Int = ControlLimits.maxMessageBytes
    ) throws -> (reader: SocketConnection, writer: SocketConnection) {
        var descriptors: [Int32] = [0, 0]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0 else {
            throw SocketError.system(operation: .socket, code: errno)
        }
        if let readerTimeoutSeconds {
            try SocketFactory.setReceiveTimeout(descriptors[0], seconds: readerTimeoutSeconds)
        }
        return (
            SocketConnection(descriptor: descriptors[0], maxMessageBytes: readerMaxBytes),
            SocketConnection(descriptor: descriptors[1])
        )
    }

    func testAddressRejectsPathLongerThanSockaddr() {
        XCTAssertThrowsError(try SocketAddress.make(path: "/" + String(repeating: "a", count: 120))) {
            XCTAssertEqual($0 as? SocketError, .pathTooLong(length: 121, limit: 103))
        }
    }

    func testAddressAcceptsShortPath() {
        XCTAssertNoThrow(try SocketAddress.make(path: "/tmp/ld/s.sock"))
    }

    func testReadsLinesAcrossChunks() throws {
        let (reader, writer) = try makePair()
        try writer.writeBlocking("hel")
        try writer.writeBlocking("lo\nwor")
        XCTAssertEqual(try reader.readLineBlocking(), "hello")
        try writer.writeBlocking("ld\n")
        XCTAssertEqual(try reader.readLineBlocking(), "world")
    }

    func testReadsSeveralLinesFromOneChunk() throws {
        let (reader, writer) = try makePair()
        try writer.writeBlocking("one\ntwo\nthree\n")
        XCTAssertEqual(try reader.readLineBlocking(), "one")
        XCTAssertEqual(try reader.readLineBlocking(), "two")
        XCTAssertEqual(try reader.readLineBlocking(), "three")
    }

    func testLargeLineSpansManyReads() async throws {
        let (reader, writer) = try makePair()
        let big = String(repeating: "a", count: 1_048_576)
        let writing = Task { try await writer.write(big + "\n") }
        let received = try await reader.readLine()
        try await writing.value
        XCTAssertEqual(received?.count, 1_048_576)
    }

    func testEndOfStreamReturnsNil() throws {
        let (reader, writer) = try makePair()
        writer.close()
        XCTAssertNil(try reader.readLineBlocking())
    }

    func testTrailingPartialLineIsReturnedAtEndOfStream() throws {
        let (reader, writer) = try makePair()
        try writer.writeBlocking("tail")
        writer.close()
        XCTAssertEqual(try reader.readLineBlocking(), "tail")
        XCTAssertNil(try reader.readLineBlocking())
    }

    func testOversizedMessageThrows() throws {
        let (reader, writer) = try makePair(readerMaxBytes: 16)
        try writer.writeBlocking(String(repeating: "x", count: 100))
        XCTAssertThrowsError(try reader.readLineBlocking()) {
            XCTAssertEqual($0 as? SocketError, .messageTooLarge)
        }
    }

    func testReceiveTimeoutThrows() throws {
        let (reader, _) = try makePair(readerTimeoutSeconds: 1)
        XCTAssertThrowsError(try reader.readLineBlocking()) {
            XCTAssertEqual($0 as? SocketError, .timedOut)
        }
    }

    func testWriteAfterCloseThrows() throws {
        let (_, writer) = try makePair()
        writer.close()
        XCTAssertThrowsError(try writer.writeBlocking("x\n")) {
            XCTAssertEqual($0 as? SocketError, .closed)
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter SocketConnectionTests`
Expected: build failure, `cannot find 'SocketConnection' in scope`.

- [ ] **Step 3: Implement errors**

`Sources/LaunchdotCore/Control/Socket/SocketError.swift`:

```swift
import Darwin
import Foundation

public enum SocketOperation: String, Sendable {
    case socket, bind, listen, accept, connect, read, write, chmod, fcntl, setsockopt, stat
}

public enum SocketError: Error, Equatable, Sendable {
    case pathTooLong(length: Int, limit: Int)
    case alreadyRunning
    case pathOccupied(String)
    case system(operation: SocketOperation, code: Int32)
    case messageTooLarge
    case timedOut
    case closed
}

extension SocketError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .pathTooLong(let length, let limit):
            return "The socket path is \(length) bytes; the limit is \(limit)."
        case .alreadyRunning:
            return "Launchdot is already listening on this socket."
        case .pathOccupied(let path):
            return "\(path) exists and is not a socket."
        case .system(let operation, let code):
            return "\(operation.rawValue) failed: \(String(cString: strerror(code)))."
        case .messageTooLarge:
            return "The message exceeds the size limit."
        case .timedOut:
            return "Timed out waiting for Launchdot."
        case .closed:
            return "The connection is closed."
        }
    }
}
```

- [ ] **Step 4: Implement address and socket factory**

`Sources/LaunchdotCore/Control/Socket/SocketAddress.swift`:

```swift
import Darwin
import Foundation

enum SocketAddress {
    static func make(path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else {
            throw SocketError.pathTooLong(length: bytes.count, limit: capacity - 1)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { destination in
            destination.copyBytes(from: bytes)
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    static func withSockaddr<Output>(
        _ address: sockaddr_un,
        _ body: (UnsafePointer<sockaddr>, socklen_t) -> Output
    ) -> Output {
        var copy = address
        return withUnsafePointer(to: &copy) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { base in
                body(base, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }
}

enum SocketFactory {
    static func makeStreamSocket() throws -> Int32 {
        let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else {
            throw SocketError.system(operation: .socket, code: errno)
        }
        do {
            try harden(descriptor)
        } catch {
            Darwin.close(descriptor)
            throw error
        }
        return descriptor
    }

    static func harden(_ descriptor: Int32) throws {
        var enabled: Int32 = 1
        guard setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw SocketError.system(operation: .setsockopt, code: errno)
        }
        guard fcntl(descriptor, F_SETFD, FD_CLOEXEC) == 0 else {
            throw SocketError.system(operation: .fcntl, code: errno)
        }
    }

    static func setReceiveTimeout(_ descriptor: Int32, seconds: Int) throws {
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        guard setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0 else {
            throw SocketError.system(operation: .setsockopt, code: errno)
        }
    }

    static func setBlocking(_ descriptor: Int32, _ blocking: Bool) throws {
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0 else {
            throw SocketError.system(operation: .fcntl, code: errno)
        }
        let updated = blocking ? flags & ~O_NONBLOCK : flags | O_NONBLOCK
        guard fcntl(descriptor, F_SETFL, updated) == 0 else {
            throw SocketError.system(operation: .fcntl, code: errno)
        }
    }
}
```

- [ ] **Step 5: Implement the connection**

`Sources/LaunchdotCore/Control/Socket/SocketConnection.swift`:

```swift
import Darwin
import Foundation

final class SocketConnection: @unchecked Sendable {
    private static let chunkSize = 65_536

    private let descriptor: Int32
    private let maxMessageBytes: Int
    private let ioQueue: DispatchQueue
    private let stateLock = NSLock()
    private var closed = false
    private var splitter = LineSplitter()
    private var pendingLines: [String] = []
    private var bytesSinceLastLine = 0

    init(descriptor: Int32, maxMessageBytes: Int = ControlLimits.maxMessageBytes) {
        self.descriptor = descriptor
        self.maxMessageBytes = maxMessageBytes
        ioQueue = DispatchQueue(label: "launchdot.control.connection.\(descriptor)")
    }

    static func connect(to path: String, receiveTimeoutSeconds: Int) throws -> SocketConnection {
        let address = try SocketAddress.make(path: path)
        let descriptor = try SocketFactory.makeStreamSocket()
        let result = SocketAddress.withSockaddr(address) { Darwin.connect(descriptor, $0, $1) }
        guard result == 0 else {
            let code = errno
            Darwin.close(descriptor)
            throw SocketError.system(operation: .connect, code: code)
        }
        do {
            try SocketFactory.setReceiveTimeout(descriptor, seconds: receiveTimeoutSeconds)
        } catch {
            Darwin.close(descriptor)
            throw error
        }
        return SocketConnection(descriptor: descriptor)
    }

    private var isClosed: Bool {
        stateLock.withLock { closed }
    }

    func readLineBlocking() throws -> String? {
        while pendingLines.isEmpty {
            guard !isClosed else { return nil }
            var chunk = [UInt8](repeating: 0, count: Self.chunkSize)
            let count = chunk.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
            if count < 0 {
                let code = errno
                if code == EINTR { continue }
                if code == EAGAIN || code == EWOULDBLOCK { throw SocketError.timedOut }
                throw SocketError.system(operation: .read, code: code)
            }
            if count == 0 {
                pendingLines = splitter.flush()
                guard !pendingLines.isEmpty else { return nil }
                break
            }
            pendingLines = splitter.append(Data(chunk[0..<count]))
            if pendingLines.isEmpty {
                bytesSinceLastLine += count
                if bytesSinceLastLine > maxMessageBytes { throw SocketError.messageTooLarge }
            } else {
                bytesSinceLastLine = 0
            }
        }
        return pendingLines.removeFirst()
    }

    func writeBlocking(_ line: String) throws {
        let bytes = Array(line.utf8)
        var offset = 0
        while offset < bytes.count {
            guard !isClosed else { throw SocketError.closed }
            let written = bytes.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress! + offset, bytes.count - offset) }
            if written < 0 {
                let code = errno
                if code == EINTR { continue }
                throw SocketError.system(operation: .write, code: code)
            }
            offset += written
        }
    }

    func readLine() async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            ioQueue.async {
                continuation.resume(with: Result { try self.readLineBlocking() })
            }
        }
    }

    func write(_ line: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            ioQueue.async {
                continuation.resume(with: Result { try self.writeBlocking(line) })
            }
        }
    }

    func close() {
        let alreadyClosed = stateLock.withLock {
            let previous = closed
            closed = true
            return previous
        }
        guard !alreadyClosed else { return }
        Darwin.shutdown(descriptor, SHUT_RDWR)
        ioQueue.async {
            Darwin.close(self.descriptor)
        }
    }
}
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter SocketConnectionTests`
Expected: `Executed 10 tests, with 0 failures` (the timeout test takes about 1 s).

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/Control/Socket Tests/LaunchdotCoreTests/Control/SocketConnectionTests.swift
git commit -m "feat(control): add line-framed unix socket primitives"
```

---

### Task 4: ControlServer and ControlClient

Bind → `chmod 0600` → `listen`, so nobody can connect with the wrong mode. The directory is forced to `0700`. A pre-existing socket file is probed: `ECONNREFUSED`/`ENOENT` means stale and it is unlinked; a successful connect means another instance owns it and start fails with `.alreadyRunning`. Listening and accepted descriptors carry `FD_CLOEXEC` so spawned `flutter run` children never inherit them.

**Files:**
- Create: `Sources/LaunchdotCore/Control/ControlServer.swift`, `ControlClient.swift`
- Create: `Tests/LaunchdotCoreTests/Support/ControlFakes.swift`
- Test: `Tests/LaunchdotCoreTests/Control/ControlServerTests.swift`

- [ ] **Step 1: Write the test support**

`Tests/LaunchdotCoreTests/Support/ControlFakes.swift`:

```swift
import Foundation
@testable import LaunchdotCore

final class FakeControlHandler: ControlHandler, @unchecked Sendable {
    private let received = LockedValue<[ControlRequest]>([])
    private let reply: @Sendable (ControlRequest) async -> ControlResponse

    init(reply: @escaping @Sendable (ControlRequest) async -> ControlResponse = { _ in .sessions([]) }) {
        self.reply = reply
    }

    var requests: [ControlRequest] { received.value }

    func handle(_ request: ControlRequest) async -> ControlResponse {
        received.mutate { $0.append(request) }
        return await reply(request)
    }
}

final class ShortTempDirectory {
    let url: URL

    init() throws {
        let suffix = UUID().uuidString.prefix(8)
        url = URL(fileURLWithPath: "/tmp/ld-\(suffix)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    var socketURL: URL {
        url.appendingPathComponent("s.sock")
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
```

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/Control/ControlServerTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ControlServerTests: XCTestCase {
    private let sampleProject = ProjectSummary(
        id: "/work/demo", name: "demo", root: "/work/demo", workingDirectory: nil,
        provider: .flutter, source: .detected, targets: ["default"]
    )

    private func makeDirectory() throws -> ShortTempDirectory {
        let directory = try ShortTempDirectory()
        addTeardownBlock { directory.remove() }
        return directory
    }

    private func leaveStaleSocket(at url: URL) throws {
        let descriptor = try SocketFactory.makeStreamSocket()
        let address = try SocketAddress.make(path: url.path)
        let result = SocketAddress.withSockaddr(address) { Darwin.bind(descriptor, $0, $1) }
        XCTAssertEqual(result, 0)
        Darwin.close(descriptor)
    }

    func testRoundTripOverTheSocket() async throws {
        let directory = try makeDirectory()
        let project = sampleProject
        let handler = FakeControlHandler { _ in .projects([project]) }
        let server = ControlServer(socketURL: directory.socketURL, handler: handler)
        try await server.start()
        let response = try await ControlClient(socketURL: directory.socketURL).send(.listProjects)
        await server.stop()
        XCTAssertEqual(response, .projects([sampleProject]))
        XCTAssertEqual(handler.requests, [.listProjects])
    }

    func testSocketFileHasOwnerOnlyPermissions() async throws {
        let directory = try makeDirectory()
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await server.start()
        let attributes = try FileManager.default.attributesOfItem(atPath: directory.socketURL.path)
        await server.stop()
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o600)
    }

    func testDirectoryHasOwnerOnlyPermissions() async throws {
        let directory = try makeDirectory()
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await server.start()
        let attributes = try FileManager.default.attributesOfItem(atPath: directory.url.path)
        await server.stop()
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o700)
    }

    func testStaleSocketFileIsReplaced() async throws {
        let directory = try makeDirectory()
        try leaveStaleSocket(at: directory.socketURL)
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await server.start()
        let response = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
        await server.stop()
        XCTAssertEqual(response, .sessions([]))
    }

    func testSecondServerOnTheSamePathThrowsAlreadyRunning() async throws {
        let directory = try makeDirectory()
        let first = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await first.start()
        let second = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        do {
            try await second.start()
            XCTFail("Expected alreadyRunning")
        } catch {
            XCTAssertEqual(error as? SocketError, .alreadyRunning)
        }
        let response = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
        await first.stop()
        XCTAssertEqual(response, .sessions([]))
    }

    func testRegularFileAtThePathIsNotRemoved() async throws {
        let directory = try makeDirectory()
        FileManager.default.createFile(atPath: directory.socketURL.path, contents: Data("keep".utf8))
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        do {
            try await server.start()
            XCTFail("Expected pathOccupied")
        } catch {
            XCTAssertEqual(error as? SocketError, .pathOccupied(directory.socketURL.path))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.socketURL.path))
    }

    func testStopRemovesTheSocketFile() async throws {
        let directory = try makeDirectory()
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await server.start()
        await server.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.socketURL.path))
        do {
            _ = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
            XCTFail("Expected appNotRunning")
        } catch {
            XCTAssertEqual(error as? ControlClientError, .appNotRunning)
        }
    }

    func testClientReportsAppNotRunningWhenThereIsNoSocket() async throws {
        let directory = try makeDirectory()
        do {
            _ = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
            XCTFail("Expected appNotRunning")
        } catch {
            XCTAssertEqual(error as? ControlClientError, .appNotRunning)
        }
    }

    func testClientReportsAppNotRunningForAStaleSocket() async throws {
        let directory = try makeDirectory()
        try leaveStaleSocket(at: directory.socketURL)
        do {
            _ = try await ControlClient(socketURL: directory.socketURL).send(.listSessions)
            XCTFail("Expected appNotRunning")
        } catch {
            XCTAssertEqual(error as? ControlClientError, .appNotRunning)
        }
    }

    func testMalformedLineGetsInvalidRequestFailure() async throws {
        let directory = try makeDirectory()
        let server = ControlServer(socketURL: directory.socketURL, handler: FakeControlHandler())
        try await server.start()
        let connection = try SocketConnection.connect(to: directory.socketURL.path, receiveTimeoutSeconds: 5)
        defer { connection.close() }
        try await connection.write("not json\n")
        let reply = try await connection.readLine()
        await server.stop()
        let response = try ControlCodec.decode(ControlResponse.self, from: try XCTUnwrap(reply))
        guard case .failure(let error) = response else { return XCTFail("Expected failure") }
        XCTAssertEqual(error.code, .invalidRequest)
    }

    func testOneConnectionServesSeveralRequestsInOrder() async throws {
        let directory = try makeDirectory()
        let handler = FakeControlHandler { request in
            request == .listProjects ? .projects([]) : .devices([])
        }
        let server = ControlServer(socketURL: directory.socketURL, handler: handler)
        try await server.start()
        let connection = try SocketConnection.connect(to: directory.socketURL.path, receiveTimeoutSeconds: 5)
        defer { connection.close() }
        try await connection.write(#"{"command":"list_projects"}"# + "\n" + #"{"command":"list_devices"}"# + "\n")
        let first = try await connection.readLine()
        let second = try await connection.readLine()
        await server.stop()
        XCTAssertEqual(try ControlCodec.decode(ControlResponse.self, from: try XCTUnwrap(first)), .projects([]))
        XCTAssertEqual(try ControlCodec.decode(ControlResponse.self, from: try XCTUnwrap(second)), .devices([]))
        XCTAssertEqual(handler.requests, [.listProjects, .listDevices])
    }

    func testSlowRequestsRunConcurrently() async throws {
        let directory = try makeDirectory()
        let counters = LockedValue((active: 0, peak: 0))
        let handler = FakeControlHandler { _ in
            counters.mutate {
                $0.active += 1
                $0.peak = max($0.peak, $0.active)
            }
            try? await Task.sleep(for: .milliseconds(200))
            counters.mutate { $0.active -= 1 }
            return .sessions([])
        }
        let server = ControlServer(socketURL: directory.socketURL, handler: handler)
        try await server.start()
        let client = ControlClient(socketURL: directory.socketURL)
        try await withThrowingTaskGroup(of: ControlResponse.self) { group in
            for _ in 0..<4 {
                group.addTask { try await client.send(.listSessions) }
            }
            for try await _ in group {}
        }
        await server.stop()
        XCTAssertGreaterThanOrEqual(counters.value.peak, 2)
    }

    func testPathLongerThanSockaddrThrows() async {
        let url = URL(fileURLWithPath: "/tmp/" + String(repeating: "a", count: 120))
        let server = ControlServer(socketURL: url, handler: FakeControlHandler())
        do {
            try await server.start()
            XCTFail("Expected pathTooLong")
        } catch {
            XCTAssertEqual(error as? SocketError, .pathTooLong(length: 125, limit: 103))
        }
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter ControlServerTests`
Expected: build failure, `cannot find 'ControlServer' in scope`.

- [ ] **Step 4: Implement the server**

`Sources/LaunchdotCore/Control/ControlServer.swift`:

```swift
import Darwin
import Dispatch
import Foundation

public protocol ControlHandler: Sendable {
    func handle(_ request: ControlRequest) async -> ControlResponse
}

public actor ControlServer {
    private static let backlog: Int32 = 16

    private let socketURL: URL
    private let handler: any ControlHandler
    private let idleTimeoutSeconds: Int
    private var acceptSource: DispatchSourceRead?
    private var connections: [UUID: SocketConnection] = [:]

    public init(socketURL: URL, handler: any ControlHandler, idleTimeoutSeconds: Int = 30) {
        self.socketURL = socketURL
        self.handler = handler
        self.idleTimeoutSeconds = idleTimeoutSeconds
    }

    public func start() throws {
        guard acceptSource == nil else { return }
        let path = socketURL.path
        let address = try SocketAddress.make(path: path)
        try Self.prepareDirectory(socketURL.deletingLastPathComponent())
        try Self.removeStaleSocket(at: path)
        let descriptor = try SocketFactory.makeStreamSocket()
        var didBind = false
        do {
            let bound = SocketAddress.withSockaddr(address) { Darwin.bind(descriptor, $0, $1) }
            guard bound == 0 else { throw SocketError.system(operation: .bind, code: errno) }
            didBind = true
            guard Darwin.chmod(path, 0o600) == 0 else { throw SocketError.system(operation: .chmod, code: errno) }
            guard Darwin.listen(descriptor, Self.backlog) == 0 else { throw SocketError.system(operation: .listen, code: errno) }
            try SocketFactory.setBlocking(descriptor, false)
        } catch {
            Darwin.close(descriptor)
            if didBind { Darwin.unlink(path) }
            throw error
        }
        let source = DispatchSource.makeReadSource(
            fileDescriptor: descriptor,
            queue: DispatchQueue(label: "launchdot.control.accept")
        )
        source.setEventHandler { [weak self] in
            while true {
                let client = Darwin.accept(descriptor, nil, nil)
                if client < 0 { return }
                guard let server = self else {
                    Darwin.close(client)
                    return
                }
                Task { await server.adopt(client) }
            }
        }
        source.setCancelHandler {
            Darwin.close(descriptor)
        }
        acceptSource = source
        source.resume()
    }

    public func stop() {
        guard let source = acceptSource else { return }
        acceptSource = nil
        source.cancel()
        Darwin.unlink(socketURL.path)
        for connection in connections.values {
            connection.close()
        }
        connections.removeAll()
    }

    private func adopt(_ descriptor: Int32) {
        do {
            try SocketFactory.harden(descriptor)
            try SocketFactory.setBlocking(descriptor, true)
            try SocketFactory.setReceiveTimeout(descriptor, seconds: idleTimeoutSeconds)
        } catch {
            Darwin.close(descriptor)
            return
        }
        let connection = SocketConnection(descriptor: descriptor)
        let identifier = UUID()
        connections[identifier] = connection
        let handler = self.handler
        Task {
            await Self.serve(connection, handler: handler)
            connection.close()
            self.release(identifier)
        }
    }

    private func release(_ identifier: UUID) {
        connections.removeValue(forKey: identifier)
    }

    private static func serve(_ connection: SocketConnection, handler: any ControlHandler) async {
        do {
            while let line = try await connection.readLine() {
                if line.isEmpty { continue }
                let response = await respond(to: line, handler: handler)
                try await connection.write(try ControlCodec.encodeLine(response))
            }
        } catch {
            return
        }
    }

    private static func respond(to line: String, handler: any ControlHandler) async -> ControlResponse {
        guard let request = try? ControlCodec.decode(ControlRequest.self, from: line) else {
            return .failure(ControlError(.invalidRequest, "The request is not a valid control request."))
        }
        return await handler.handle(request)
    }

    private static func prepareDirectory(_ directory: URL) throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    private static func removeStaleSocket(at path: String) throws {
        var info = stat()
        guard Darwin.lstat(path, &info) == 0 else {
            if errno == ENOENT { return }
            throw SocketError.system(operation: .stat, code: errno)
        }
        guard (info.st_mode & S_IFMT) == S_IFSOCK else {
            throw SocketError.pathOccupied(path)
        }
        switch Result(catching: { try SocketConnection.connect(to: path, receiveTimeoutSeconds: 1) }) {
        case .success(let probe):
            probe.close()
            throw SocketError.alreadyRunning
        case .failure(let error):
            guard
                let socketError = error as? SocketError,
                case .system(operation: .connect, code: let code) = socketError,
                code == ECONNREFUSED || code == ENOENT
            else { throw error }
        }
        Darwin.unlink(path)
    }
}
```

- [ ] **Step 5: Implement the client**

`Sources/LaunchdotCore/Control/ControlClient.swift`:

```swift
import Darwin
import Foundation

public protocol ControlTransport: Sendable {
    func send(_ request: ControlRequest) async throws -> ControlResponse
}

public enum ControlClientError: Error, Equatable, Sendable {
    case appNotRunning
    case emptyResponse
    case malformedResponse
}

extension ControlClientError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .appNotRunning: return "Launchdot is not running."
        case .emptyResponse: return "Launchdot closed the connection without answering."
        case .malformedResponse: return "Launchdot sent a response this version cannot read."
        }
    }
}

public struct ControlClient: ControlTransport {
    private let socketURL: URL
    private let timeoutSeconds: Int

    public init(socketURL: URL, timeoutSeconds: Int = 120) {
        self.socketURL = socketURL
        self.timeoutSeconds = timeoutSeconds
    }

    public func send(_ request: ControlRequest) async throws -> ControlResponse {
        let line = try ControlCodec.encodeLine(request)
        let path = socketURL.path
        let timeout = timeoutSeconds
        let reply: String? = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try Self.exchange(path: path, line: line, timeout: timeout) })
            }
        }
        guard let reply else { throw ControlClientError.emptyResponse }
        do {
            return try ControlCodec.decode(ControlResponse.self, from: reply)
        } catch {
            throw ControlClientError.malformedResponse
        }
    }

    private static func exchange(path: String, line: String, timeout: Int) throws -> String? {
        let connection = try connect(path: path, timeout: timeout)
        defer { connection.close() }
        try connection.writeBlocking(line)
        return try connection.readLineBlocking()
    }

    private static func connect(path: String, timeout: Int) throws -> SocketConnection {
        do {
            return try SocketConnection.connect(to: path, receiveTimeoutSeconds: timeout)
        } catch SocketError.system(operation: .connect, code: let code) where code == ENOENT || code == ECONNREFUSED {
            throw ControlClientError.appNotRunning
        }
    }
}
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter ControlServerTests`
Expected: `Executed 13 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/Control/ControlServer.swift Sources/LaunchdotCore/Control/ControlClient.swift Tests/LaunchdotCoreTests/Support/ControlFakes.swift Tests/LaunchdotCoreTests/Control/ControlServerTests.swift
git commit -m "feat(control): add unix socket control server and client"
```

---

### Task 5: AppConnector — launch the app and retry

**Files:**
- Create: `Sources/LaunchdotCore/Control/AppConnector.swift`
- Test: `Tests/LaunchdotCoreTests/Control/AppConnectorTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class AppConnectorTests: XCTestCase {
    private final class ScriptedTransport: ControlTransport, @unchecked Sendable {
        private let outcomes: LockedValue<[Result<ControlResponse, Error>]>
        let calls = LockedValue(0)

        init(_ outcomes: [Result<ControlResponse, Error>]) {
            self.outcomes = LockedValue(outcomes)
        }

        func send(_ request: ControlRequest) async throws -> ControlResponse {
            calls.mutate { $0 += 1 }
            var next: Result<ControlResponse, Error>?
            outcomes.mutate { next = $0.isEmpty ? nil : $0.removeFirst() }
            return try (next ?? .failure(ControlClientError.appNotRunning)).get()
        }
    }

    private final class CountingLauncher: AppLaunching, @unchecked Sendable {
        let launches = LockedValue(0)
        private let failure: Error?

        init(failure: Error? = nil) {
            self.failure = failure
        }

        func launch() throws {
            launches.mutate { $0 += 1 }
            if let failure { throw failure }
        }
    }

    private let notRunning: Result<ControlResponse, Error> = .failure(ControlClientError.appNotRunning)
    private let success: Result<ControlResponse, Error> = .success(.sessions([]))
    private let tinyDelays: [Duration] = [.milliseconds(1), .milliseconds(1), .milliseconds(1)]

    func testSendsDirectlyWhenTheAppIsRunning() async throws {
        let transport = ScriptedTransport([success])
        let launcher = CountingLauncher()
        let response = try await AppConnector(transport: transport, launcher: launcher, retryDelays: tinyDelays).send(.listSessions)
        XCTAssertEqual(response, .sessions([]))
        XCTAssertEqual(launcher.launches.value, 0)
        XCTAssertEqual(transport.calls.value, 1)
    }

    func testLaunchesTheAppAndRetriesUntilTheSocketAppears() async throws {
        let transport = ScriptedTransport([notRunning, notRunning, notRunning, success])
        let launcher = CountingLauncher()
        let response = try await AppConnector(transport: transport, launcher: launcher, retryDelays: tinyDelays).send(.listSessions)
        XCTAssertEqual(response, .sessions([]))
        XCTAssertEqual(launcher.launches.value, 1)
        XCTAssertEqual(transport.calls.value, 4)
    }

    func testGivesUpAfterTheRetryBudget() async {
        let transport = ScriptedTransport([])
        let launcher = CountingLauncher()
        let connector = AppConnector(transport: transport, launcher: launcher, retryDelays: [.milliseconds(1), .milliseconds(1)])
        do {
            _ = try await connector.send(.listSessions)
            XCTFail("Expected appDidNotStart")
        } catch {
            XCTAssertEqual(error as? AppConnectorError, .appDidNotStart)
        }
        XCTAssertEqual(transport.calls.value, 3)
    }

    func testOtherErrorsAreNotRetried() async {
        let transport = ScriptedTransport([.failure(ControlClientError.malformedResponse)])
        let launcher = CountingLauncher()
        do {
            _ = try await AppConnector(transport: transport, launcher: launcher, retryDelays: tinyDelays).send(.listSessions)
            XCTFail("Expected malformedResponse")
        } catch {
            XCTAssertEqual(error as? ControlClientError, .malformedResponse)
        }
        XCTAssertEqual(launcher.launches.value, 0)
    }

    func testLauncherFailureIsPropagated() async {
        let transport = ScriptedTransport([notRunning])
        let launcher = CountingLauncher(failure: AppConnectorError.appNotInstalled("x"))
        do {
            _ = try await AppConnector(transport: transport, launcher: launcher, retryDelays: tinyDelays).send(.listSessions)
            XCTFail("Expected appNotInstalled")
        } catch {
            XCTAssertEqual(error as? AppConnectorError, .appNotInstalled("x"))
        }
    }

    func testOpenCommandArguments() {
        XCTAssertEqual(OpenCommandLauncher.arguments(bundleIdentifier: "com.example.app"), ["-g", "-b", "com.example.app"])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter AppConnectorTests`
Expected: build failure, `cannot find 'AppConnector' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Control/AppConnector.swift`:

```swift
import Foundation

public enum AppConnectorError: Error, Equatable, Sendable {
    case appNotInstalled(String)
    case appDidNotStart
}

extension AppConnectorError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .appNotInstalled(let identifier):
            return "Launchdot is not installed (no application with bundle identifier \(identifier))."
        case .appDidNotStart:
            return "Launchdot was started but did not begin listening in time."
        }
    }
}

public protocol AppLaunching: Sendable {
    func launch() throws
}

public struct OpenCommandLauncher: AppLaunching {
    private let bundleIdentifier: String

    public init(bundleIdentifier: String) {
        self.bundleIdentifier = bundleIdentifier
    }

    static func arguments(bundleIdentifier: String) -> [String] {
        ["-g", "-b", bundleIdentifier]
    }

    public func launch() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = Self.arguments(bundleIdentifier: bundleIdentifier)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw AppConnectorError.appNotInstalled(bundleIdentifier)
        }
    }
}

public struct AppConnector: ControlTransport {
    public static let defaultRetryDelays: [Duration] = [
        .milliseconds(100), .milliseconds(200), .milliseconds(400),
        .milliseconds(800), .milliseconds(1_600), .milliseconds(3_200)
    ]

    private let transport: any ControlTransport
    private let launcher: any AppLaunching
    private let retryDelays: [Duration]

    public init(
        transport: any ControlTransport,
        launcher: any AppLaunching,
        retryDelays: [Duration] = AppConnector.defaultRetryDelays
    ) {
        self.transport = transport
        self.launcher = launcher
        self.retryDelays = retryDelays
    }

    public func send(_ request: ControlRequest) async throws -> ControlResponse {
        do {
            return try await transport.send(request)
        } catch ControlClientError.appNotRunning {
        }
        try launcher.launch()
        for delay in retryDelays {
            try await Task.sleep(for: delay)
            do {
                return try await transport.send(request)
            } catch ControlClientError.appNotRunning {
                continue
            }
        }
        throw AppConnectorError.appDidNotStart
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter AppConnectorTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Control/AppConnector.swift Tests/LaunchdotCoreTests/Control/AppConnectorTests.swift
git commit -m "feat(control): launch the app and retry the connection with backoff"
```

---

### Task 6: ControlResolver — defaults for project, target, device, session

Project from the working directory matches on path-component boundaries after resolving symlinks, and the deepest match wins. Projects that share a root (a `projects:` list) are told apart by their run directory.

**Files:**
- Create: `Sources/LaunchdotCore/Control/ControlResolver.swift`
- Test: `Tests/LaunchdotCoreTests/Control/ControlResolverTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class ControlResolverTests: XCTestCase {
    private let isa = ControlFixtures.detected("isa-atende", root: "/work/isa", targets: ["dev", "stage"])
    private let demo = ControlFixtures.detected("demo", root: "/work/demo")

    private func code(_ body: () throws -> Void) -> ControlErrorCode? {
        do {
            try body()
            return nil
        } catch let error as ControlError {
            return error.code
        } catch {
            return nil
        }
    }

    private func project(_ reference: String? = nil, cwd: String? = nil, entries: [DetectedProject], recent: [Project] = []) throws -> DetectedProject {
        try ControlResolver.project(reference: reference, workingDirectory: cwd, entries: entries, recent: recent)
    }

    func testReferenceMatchesNameIgnoringCase() throws {
        XCTAssertEqual(try project("ISA-Atende", entries: [isa, demo]).project.name, "isa-atende")
    }

    func testReferenceMatchesRootPath() throws {
        XCTAssertEqual(try project("/work/demo/", entries: [isa, demo]).project.name, "demo")
    }

    func testUnknownReferenceListsKnownProjects() {
        XCTAssertThrowsError(try project("nope", entries: [isa, demo])) {
            let error = $0 as? ControlError
            XCTAssertEqual(error?.code, .projectNotFound)
            XCTAssertEqual(error?.details, ["isa-atende", "demo"])
        }
    }

    func testDeepestEnclosingProjectWins() throws {
        let outer = ControlFixtures.detected("outer", root: "/work/mono")
        let inner = ControlFixtures.detected("inner", root: "/work/mono/tools/cli")
        XCTAssertEqual(try project(cwd: "/work/mono/tools/cli/lib", entries: [outer, inner]).project.name, "inner")
        XCTAssertEqual(try project(cwd: "/work/mono/docs", entries: [outer, inner]).project.name, "outer")
    }

    func testPathBoundariesAreRespected() throws {
        let short = ControlFixtures.detected("proj", root: "/a/proj")
        let long = ControlFixtures.detected("project2", root: "/a/project2")
        XCTAssertEqual(try project(cwd: "/a/project2/lib", entries: [short, long]).project.name, "project2")
        XCTAssertEqual(code { _ = try project(cwd: "/a/proj-extras", entries: [short, long]) }, .ambiguousProject)
    }

    func testRunDirectoryDisambiguatesProjectsSharingARoot() throws {
        let api = ControlFixtures.detected("api", root: "/work/mono", workingDirectory: "services/api")
        let web = ControlFixtures.detected("web", root: "/work/mono", workingDirectory: "apps/web")
        XCTAssertEqual(try project(cwd: "/work/mono/apps/web/lib", entries: [api, web]).project.name, "web")
    }

    func testSharedRootWithoutRunDirectoryMatchIsAmbiguous() {
        let api = ControlFixtures.detected("api", root: "/work/mono", workingDirectory: "services/api")
        let web = ControlFixtures.detected("web", root: "/work/mono", workingDirectory: "apps/web")
        XCTAssertEqual(code { _ = try project(cwd: "/work/mono", entries: [api, web]) }, .ambiguousProject)
    }

    func testSharedNameIsNarrowedByWorkingDirectory() throws {
        let first = ControlFixtures.detected("app", root: "/work/one")
        let second = ControlFixtures.detected("app", root: "/work/two")
        XCTAssertEqual(try project("app", cwd: "/work/two/lib", entries: [first, second]).project.root.path, "/work/two")
        XCTAssertEqual(code { _ = try project("app", entries: [first, second]) }, .ambiguousProject)
    }

    func testRecentProjectIsUsedWithoutHint() throws {
        XCTAssertEqual(try project(entries: [isa, demo], recent: [demo.project]).project.name, "demo")
    }

    func testSingleKnownProjectIsTheDefault() throws {
        XCTAssertEqual(try project(entries: [demo]).project.name, "demo")
    }

    func testSeveralProjectsWithoutHintAreAmbiguous() {
        XCTAssertEqual(code { _ = try project(entries: [isa, demo]) }, .ambiguousProject)
    }

    func testEmptyCatalogReportsProjectNotFound() {
        XCTAssertEqual(code { _ = try project(entries: []) }, .projectNotFound)
    }

    func testSymlinkedWorkingDirectoryIsResolved() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ld-res-\(UUID().uuidString)")
        let real = base.appendingPathComponent("real")
        try FileManager.default.createDirectory(at: real.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: base.appendingPathComponent("link"), withDestinationURL: real)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        let entry = ControlFixtures.detected("linked", root: real.path)
        let found = try project(cwd: base.appendingPathComponent("link/sub").path, entries: [entry, demo])
        XCTAssertEqual(found.project.name, "linked")
    }

    func testTargetByNameIgnoringCase() throws {
        XCTAssertEqual(try ControlResolver.target(reference: "STAGE", in: isa, last: nil).name, "stage")
    }

    func testUnknownTargetListsNames() {
        XCTAssertThrowsError(try ControlResolver.target(reference: "prod", in: isa, last: nil)) {
            let error = $0 as? ControlError
            XCTAssertEqual(error?.code, .targetNotFound)
            XCTAssertEqual(error?.details, ["dev", "stage"])
        }
    }

    func testTargetDefaults() throws {
        XCTAssertEqual(try ControlResolver.target(reference: nil, in: isa, last: LastSelection(targetName: "stage", deviceId: "x")).name, "stage")
        XCTAssertEqual(try ControlResolver.target(reference: nil, in: isa, last: nil).name, "dev")
        XCTAssertEqual(try ControlResolver.target(reference: nil, in: demo, last: nil).name, "default")
        let withDefault = ControlFixtures.detected("x", root: "/x", targets: ["dev", "default", "prod"])
        XCTAssertEqual(try ControlResolver.target(reference: nil, in: withDefault, last: nil).name, "default")
    }

    private let iPhone = ControlFixtures.device("sim-1", name: "iPhone 17")
    private let iPhonePro = ControlFixtures.device("sim-2", name: "iPhone 17 Pro")
    private let pixel = ControlFixtures.device("emu-1", name: "Pixel 8", platform: .android, kind: .emulator)

    func testDeviceMatchingOrder() throws {
        let devices = [iPhone, iPhonePro, pixel]
        XCTAssertEqual(try ControlResolver.device(reference: "sim-2", among: devices).id, "sim-2")
        XCTAssertEqual(try ControlResolver.device(reference: "iphone 17", among: devices).id, "sim-1")
        XCTAssertEqual(try ControlResolver.device(reference: "pixel", among: devices).id, "emu-1")
    }

    func testAmbiguousSubstringListsCandidates() {
        XCTAssertThrowsError(try ControlResolver.device(reference: "iphone", among: [iPhone, iPhonePro, pixel])) {
            let error = $0 as? ControlError
            XCTAssertEqual(error?.code, .ambiguousDevice)
            XCTAssertEqual(error?.details, ["iPhone 17 (sim-1)", "iPhone 17 Pro (sim-2)"])
        }
    }

    func testUnknownDevice() {
        XCTAssertEqual(code { _ = try ControlResolver.device(reference: "galaxy", among: [iPhone, pixel]) }, .deviceNotFound)
    }

    func testDeviceDefaultsToPreferredThenSingle() throws {
        XCTAssertEqual(try ControlResolver.device(reference: nil, among: [iPhone, pixel], preferredID: "emu-1").id, "emu-1")
        XCTAssertEqual(try ControlResolver.device(reference: nil, among: [iPhone]).id, "sim-1")
    }

    func testNoDevicesAndManyDevicesWithoutHint() {
        XCTAssertEqual(code { _ = try ControlResolver.device(reference: nil, among: []) }, .deviceNotFound)
        XCTAssertEqual(code { _ = try ControlResolver.device(reference: nil, among: [iPhone, pixel]) }, .noDeviceSelected)
    }

    private let first = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    private let second = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000002")!
    private let third = UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000003")!

    func testSessionPrefixMatching() throws {
        let ids = [first, second, third]
        XCTAssertEqual(try ControlResolver.session(reference: "bbbb", ids: ids, activeID: nil), third)
        XCTAssertEqual(try ControlResolver.session(reference: "AAAAAAAA-0000-0000-0000-000000000002", ids: ids, activeID: nil), second)
        XCTAssertEqual(code { _ = try ControlResolver.session(reference: "aaaaaaaa", ids: ids, activeID: nil) }, .ambiguousSession)
        XCTAssertEqual(code { _ = try ControlResolver.session(reference: "cccc", ids: ids, activeID: nil) }, .sessionNotFound)
    }

    func testSessionDefaults() throws {
        XCTAssertEqual(try ControlResolver.session(reference: nil, ids: [first, third], activeID: third), third)
        XCTAssertEqual(try ControlResolver.session(reference: "  ", ids: [first], activeID: nil), first)
        XCTAssertEqual(code { _ = try ControlResolver.session(reference: nil, ids: [], activeID: nil) }, .noActiveSession)
        XCTAssertEqual(code { _ = try ControlResolver.session(reference: nil, ids: [first, third], activeID: nil) }, .noActiveSession)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ControlResolverTests`
Expected: build failure, `cannot find 'ControlResolver' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Control/ControlResolver.swift`:

```swift
import Foundation

enum PathMatching {
    static func normalized(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func same(_ lhs: String, _ rhs: String) -> Bool {
        normalized(lhs) == normalized(rhs)
    }

    static func isInside(_ path: String, directory: String) -> Bool {
        let target = normalized(path)
        let base = normalized(directory)
        return target == base || target.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }
}

enum ControlResolver {
    static let defaultTargetName = "default"

    static func cleaned(_ reference: String?) -> String? {
        guard let trimmed = reference?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    static func project(
        reference: String?,
        workingDirectory: String?,
        entries: [DetectedProject],
        recent: [Project]
    ) throws -> DetectedProject {
        guard !entries.isEmpty else {
            throw ControlError(.projectNotFound, "No projects are known to Launchdot. Add a scan root in Settings.")
        }
        let directory = cleaned(workingDirectory)
        if let reference = cleaned(reference) {
            return try named(reference, workingDirectory: directory, entries: entries)
        }
        if let directory, let found = try containing(directory, entries: entries) {
            return found
        }
        for candidate in recent {
            if let match = entries.first(where: { $0.project == candidate }) {
                return match
            }
        }
        if entries.count == 1 {
            return entries[0]
        }
        throw ControlError(
            .ambiguousProject,
            "Several projects are known. Pass a project name or run inside a project folder. Known projects:",
            details: entries.map(\.project.name)
        )
    }

    private static func named(_ reference: String, workingDirectory: String?, entries: [DetectedProject]) throws -> DetectedProject {
        let needle = reference.lowercased()
        var matches = entries.filter { $0.project.name.lowercased() == needle }
        if matches.isEmpty {
            matches = entries.filter {
                PathMatching.same($0.project.root.path, reference) || PathMatching.same($0.project.runDirectory.path, reference)
            }
        }
        guard !matches.isEmpty else {
            throw ControlError(.projectNotFound, "No project matches \"\(reference)\". Known projects:", details: entries.map(\.project.name))
        }
        if matches.count == 1 {
            return matches[0]
        }
        if let workingDirectory, let narrowed = try containing(workingDirectory, entries: matches) {
            return narrowed
        }
        throw ControlError(
            .ambiguousProject,
            "\"\(reference)\" matches several projects. Run inside the project folder or pass its path. Matches:",
            details: matches.map { $0.project.root.path }
        )
    }

    private static func containing(_ workingDirectory: String, entries: [DetectedProject]) throws -> DetectedProject? {
        let inside = entries.filter { PathMatching.isInside(workingDirectory, directory: $0.project.root.path) }
        guard !inside.isEmpty else { return nil }
        let insideRunDirectory = inside.filter { PathMatching.isInside(workingDirectory, directory: $0.project.runDirectory.path) }
        let usesRunDirectory = !insideRunDirectory.isEmpty
        let pool = usesRunDirectory ? insideRunDirectory : inside
        let anchor: (DetectedProject) -> Int = {
            PathMatching.normalized(usesRunDirectory ? $0.project.runDirectory.path : $0.project.root.path).count
        }
        let deepest = pool.map(anchor).max() ?? 0
        let best = pool.filter { anchor($0) == deepest }
        guard best.count == 1 else {
            throw ControlError(
                .ambiguousProject,
                "The current directory belongs to several projects. Pass a project name. Matches:",
                details: best.map(\.project.name)
            )
        }
        return best[0]
    }

    static func target(reference: String?, in detected: DetectedProject, last: LastSelection?) throws -> Target {
        let names = detected.targets.map(\.name)
        if let reference = cleaned(reference) {
            guard let found = detected.targets.first(where: { $0.name.caseInsensitiveCompare(reference) == .orderedSame }) else {
                throw ControlError(.targetNotFound, "\(detected.project.name) has no target \"\(reference)\". Targets:", details: names)
            }
            return found
        }
        if let last, let found = detected.targets.first(where: { $0.name == last.targetName }) {
            return found
        }
        if detected.targets.count == 1 {
            return detected.targets[0]
        }
        if let found = detected.targets.first(where: { $0.name == defaultTargetName }) {
            return found
        }
        guard let first = detected.targets.first else {
            throw ControlError(.targetNotFound, "\(detected.project.name) has no targets.")
        }
        return first
    }

    static func device(reference: String?, among devices: [Device], preferredID: String? = nil) throws -> Device {
        if let reference = cleaned(reference) {
            return try matching(reference, in: devices)
        }
        if let preferredID, let preferred = devices.first(where: { $0.id == preferredID }) {
            return preferred
        }
        switch devices.count {
        case 1:
            return devices[0]
        case 0:
            throw ControlError(.deviceNotFound, "No device is available.")
        default:
            throw ControlError(.noDeviceSelected, "Several devices are available. Pass a device. Devices:", details: devices.map(\.name))
        }
    }

    private static func matching(_ reference: String, in devices: [Device]) throws -> Device {
        if let byID = devices.first(where: { $0.id == reference }) {
            return byID
        }
        let needle = reference.lowercased()
        let exact = devices.filter { $0.name.lowercased() == needle }
        if exact.count == 1 {
            return exact[0]
        }
        let candidates = exact.isEmpty ? devices.filter { $0.name.lowercased().contains(needle) } : exact
        switch candidates.count {
        case 0:
            throw ControlError(.deviceNotFound, "No device matches \"\(reference)\". Devices:", details: devices.map(\.name))
        case 1:
            return candidates[0]
        default:
            throw ControlError(
                .ambiguousDevice,
                "\"\(reference)\" matches several devices. Use the device id. Matches:",
                details: candidates.map { "\($0.name) (\($0.id))" }
            )
        }
    }

    static func session(reference: String?, ids: [UUID], activeID: UUID?) throws -> UUID {
        if let reference = cleaned(reference) {
            let needle = reference.lowercased()
            let matches = ids.filter { $0.uuidString.lowercased().hasPrefix(needle) }
            switch matches.count {
            case 1:
                return matches[0]
            case 0:
                throw ControlError(.sessionNotFound, "No session matches \"\(reference)\". Sessions:", details: ids.map(shortID))
            default:
                throw ControlError(
                    .ambiguousSession,
                    "\"\(reference)\" matches several sessions. Use a longer prefix. Matches:",
                    details: matches.map { $0.uuidString.lowercased() }
                )
            }
        }
        if let activeID, ids.contains(activeID) {
            return activeID
        }
        if ids.count == 1 {
            return ids[0]
        }
        throw ControlError(
            .noActiveSession,
            ids.isEmpty ? "No session is running." : "No active session. Pass a session id. Sessions:",
            details: ids.map(shortID)
        )
    }

    private static func shortID(_ id: UUID) -> String {
        String(id.uuidString.lowercased().prefix(8))
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ControlResolverTests`
Expected: `Executed 23 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Control/ControlResolver.swift Tests/LaunchdotCoreTests/Control/ControlResolverTests.swift
git commit -m "feat(control): resolve project, target, device and session defaults"
```

---

### Task 7: SessionLog cursor window and SessionStore durations (edits on top of Plan 05)

`read_log --since` needs a monotonic line counter, and `hot_reload` needs the reload duration synchronously (the `.reloaded` event reaches the session through Plan 05's `EventBatcher` on another task, so reading `session.lastReload` right after `reload` would race).

Plan 05 runs before this plan and already changed both files: `SessionLog` counts lines in `totalLineCount` and appends in batches (Plan 05 Task 2), and `SessionStore` pumps events through `EventBatcher` into `RunSession.applyBatch`, the `SessionLogWriter` and the notification sink, marks user stops, and has `reloadAll(in:)` (Plan 05 Tasks 6 and 10). The diffs below are against that code and keep all of it; `RunSession.swift` is not touched.

**Files:**
- Modify: `Sources/LaunchdotCore/Sessions/SessionLog.swift`
- Modify: `Sources/LaunchdotCore/Sessions/SessionStore.swift`
- Test: `Tests/LaunchdotCoreTests/Control/SessionLogWindowTests.swift`
- Test: `Tests/LaunchdotCoreTests/Control/SessionStoreDurationTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/Control/SessionLogWindowTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
final class SessionLogWindowTests: XCTestCase {
    private func makeLog(count: Int) -> SessionLog {
        let log = SessionLog()
        log.append(contentsOf: (0..<count).map { "l\($0)" })
        return log
    }

    func testWindowWithoutCursorReturnsNewestLines() {
        let window = makeLog(count: 10).window(after: nil, limit: 3)
        XCTAssertEqual(window, LogWindow(lines: ["l7", "l8", "l9"], cursor: 10))
    }

    func testWindowAfterCursorReturnsOnlyNewerLines() {
        let log = makeLog(count: 10)
        XCTAssertEqual(log.window(after: 7, limit: 100), LogWindow(lines: ["l7", "l8", "l9"], cursor: 10))
        XCTAssertEqual(log.window(after: 10, limit: 100), LogWindow(lines: [], cursor: 10))
    }

    func testCursorOlderThanTheBufferReturnsOldestAvailable() {
        let log = makeLog(count: SessionLog.capacity + 5)
        let window = log.window(after: 2, limit: 3)
        XCTAssertEqual(window.lines, ["l\(SessionLog.capacity + 2)", "l\(SessionLog.capacity + 3)", "l\(SessionLog.capacity + 4)"])
        XCTAssertEqual(window.cursor, SessionLog.capacity + 5)
        XCTAssertEqual(log.window(after: 2, limit: SessionLog.capacity * 2).lines.first, "l5")
    }

    func testCursorInTheFutureReturnsNothing() {
        XCTAssertEqual(makeLog(count: 3).window(after: 99, limit: 10), LogWindow(lines: [], cursor: 3))
    }
}
```

`Tests/LaunchdotCoreTests/Control/SessionStoreDurationTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
final class SessionStoreDurationTests: XCTestCase {
    private let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
    private let device = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)

    private func startSession(_ store: SessionStore) async throws -> RunSession {
        let handle = FakeRunHandle(reloadDuration: .milliseconds(250))
        let session = try await store.start(project: project, target: Target(name: "dev"), device: device, provider: FakeProvider(handles: [handle]))
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { session.status == .running } }
        return session
    }

    func testReloadReturnsTheHandleDuration() async throws {
        let store = SessionStore()
        let session = try await startSession(store)
        let duration = try await store.reload(session)
        XCTAssertEqual(duration, .milliseconds(250))
        await store.stop(session)
    }

    func testRestartReturnsTheHandleDuration() async throws {
        let store = SessionStore()
        let session = try await startSession(store)
        let duration = try await store.restart(session)
        XCTAssertEqual(duration, .milliseconds(250))
        await store.stop(session)
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter SessionLogWindowTests`
Expected: build failure, `cannot find 'LogWindow' in scope`.

- [ ] **Step 3: Add the cursor window to SessionLog**

In `Sources/LaunchdotCore/Sessions/SessionLog.swift` (Plan 05 Task 2 version), before:

```swift
import Observation

@MainActor
@Observable
public final class SessionLog {
```

after:

```swift
import Observation

public struct LogWindow: Equatable, Sendable {
    public let lines: [String]
    public let cursor: Int
}

@MainActor
@Observable
public final class SessionLog {
```

and before:

```swift
    func append(contentsOf newLines: [String]) {
        guard !newLines.isEmpty else { return }
        lines.append(contentsOf: newLines)
        totalLineCount += newLines.count
    }
}
```

after:

```swift
    func append(contentsOf newLines: [String]) {
        guard !newLines.isEmpty else { return }
        lines.append(contentsOf: newLines)
        totalLineCount += newLines.count
    }

    public func window(after cursor: Int?, limit: Int) -> LogWindow {
        let available = lines.elements
        let oldestCursor = totalLineCount - available.count
        let startOffset = cursor.map { min(max($0 - oldestCursor, 0), available.count) } ?? 0
        return LogWindow(lines: Array(available[startOffset...].suffix(limit)), cursor: totalLineCount)
    }
}
```

The cursor is Plan 05's `totalLineCount` (lines ever appended, never reset by the ring buffer), so `read_log` and the log view share one counter.

- [ ] **Step 4: Make reload and restart return the duration**

In `Sources/LaunchdotCore/Sessions/SessionStore.swift` (Plan 05 Task 6 version, with Plan 05 Task 10's `reloadAll(in:)`), before:

```swift
    public func reload(_ session: RunSession) async throws {
        session.markReloading()
        do {
            _ = try await session.handle.hotReload()
        } catch {
            session.markReloadFailed()
            throw error
        }
    }

    public func restart(_ session: RunSession) async throws {
        session.markReloading()
        do {
            _ = try await session.handle.hotRestart()
        } catch {
            session.markReloadFailed()
            throw error
        }
    }

    public func reloadAll(in project: Project) async {
        let targets = SessionGrouping.reloadableSessions(of: project, in: sessions)
        let tasks = targets.map { session in
            Task { try? await self.reload(session) }
        }
```

after:

```swift
    @discardableResult
    public func reload(_ session: RunSession) async throws -> Duration {
        session.markReloading()
        do {
            return try await session.handle.hotReload()
        } catch {
            session.markReloadFailed()
            throw error
        }
    }

    @discardableResult
    public func restart(_ session: RunSession) async throws -> Duration {
        session.markReloading()
        do {
            return try await session.handle.hotRestart()
        } catch {
            session.markReloadFailed()
            throw error
        }
    }

    public func reloadAll(in project: Project) async {
        let targets = SessionGrouping.reloadableSessions(of: project, in: sessions)
        let tasks = targets.map { session in
            Task { _ = try? await self.reload(session) }
        }
```

`@discardableResult` keeps every existing caller compiling unchanged: Plan 04's `AppModel.reloadActive()`/`restartActive()` (`try await sessions.reload(session)`), Plan 05's `SessionActions` (`perform { try await self.model.sessions.reload(session) }`, a single-expression closure in a `Void` context) and Plan 01/05 tests. The `_ =` in `reloadAll` keeps its tasks `Task<Void, Never>`, so `await task.value` stays a `Void` expression.

- [ ] **Step 5: Run the tests**

Run: `swift test --filter SessionLogWindowTests && swift test --filter SessionStoreDurationTests && swift test --filter SessionStoreTests && swift test --filter SessionStoreLoggingTests && swift test --filter SessionApplyBatchTests`
Expected: `Executed 4 tests`, `Executed 2 tests`, `Executed 6 tests`, `Executed 6 tests`, `Executed 6 tests`, all with 0 failures.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Sessions Tests/LaunchdotCoreTests/Control/SessionLogWindowTests.swift Tests/LaunchdotCoreTests/Control/SessionStoreDurationTests.swift
git commit -m "feat(core): add log cursor window and reload durations for the control surface"
```

---

### Task 8: ControlSources and LiveControlHandler

`LiveControlHandler` is the app-side `ControlHandler`. It never touches `AppModel`; everything it needs arrives through `ControlSources` closures that the `AppDelegate` composition root builds through `ControlBootstrap` (Task 15), so tests build them from literals. `run` returns as soon as the session exists (status `starting`), not after the build.

**Files:**
- Create: `Sources/LaunchdotCore/Control/ControlSources.swift`, `LiveControlHandler.swift`
- Modify: `Tests/LaunchdotCoreTests/Support/Fakes.swift` (Plan 01)
- Create: `Tests/LaunchdotCoreTests/Support/ControlHarness.swift`
- Test: `Tests/LaunchdotCoreTests/Control/LiveControlHandlerTests.swift`
- Test: `Tests/LaunchdotCoreTests/Control/ControlEndToEndTests.swift`

- [ ] **Step 1: Let FakeProvider hand out any RunHandle**

In `Tests/LaunchdotCoreTests/Support/Fakes.swift` (Plan 01 Task 9; no later plan changes `FakeProvider`, and `Provider` keeps Plan 01's two requirements), change the three `FakeRunHandle` mentions inside `FakeProvider` to `any RunHandle`. Existing call sites (`FakeProvider(handles: [handle])` with `FakeRunHandle` values) keep compiling. Before:

```swift
final class FakeProvider: Provider, @unchecked Sendable {
    let kind: ProviderKind = .flutter
    private let handles: LockedValue<[FakeRunHandle]>

    init(handles: [FakeRunHandle]) {
        self.handles = LockedValue(handles)
    }

    func run(project: Project, target: Target, device: Device) async throws -> any RunHandle {
        var next: FakeRunHandle?
        handles.mutate { next = $0.removeFirst() }
        return next!
    }
}
```

After:

```swift
final class FakeProvider: Provider, @unchecked Sendable {
    let kind: ProviderKind = .flutter
    private let handles: LockedValue<[any RunHandle]>

    init(handles: [any RunHandle]) {
        self.handles = LockedValue(handles)
    }

    func run(project: Project, target: Target, device: Device) async throws -> any RunHandle {
        var next: (any RunHandle)?
        handles.mutate { next = $0.removeFirst() }
        return next!
    }
}
```

- [ ] **Step 2: Write the harness**

`Tests/LaunchdotCoreTests/Support/ControlHarness.swift`:

```swift
import Foundation
@testable import LaunchdotCore

enum ControlHarnessError: Error {
    case runFailed(ControlResponse)
}

@MainActor
struct ControlHarness {
    static let project = ControlFixtures.detected("demo", root: "/work/demo", targets: ["dev"])
    static let iPhone = ControlFixtures.device("sim-1", name: "iPhone 17")
    static let pixel = ControlFixtures.device("emu-1", name: "Pixel 8", platform: .android, kind: .emulator, state: .available)
    static let screenshotURL = URL(fileURLWithPath: "/tmp/shot.png")

    let handler: LiveControlHandler
    let store: SessionStore
    let activeID: LockedValue<UUID?>
    let performed: LockedValue<[DeviceAction]>
    let remembered: LockedValue<[String]>

    static func make(
        handles: [any RunHandle] = [],
        devices: [Device] = [iPhone, pixel],
        supportsActions: Bool = true,
        lastSelection: LastSelection? = nil
    ) -> ControlHarness {
        let store = SessionStore()
        let activeID = LockedValue<UUID?>(nil)
        let performed = LockedValue<[DeviceAction]>([])
        let remembered = LockedValue<[String]>([])
        let provider = FakeProvider(handles: handles)
        let known = project
        let sources = ControlSources(
            projects: { [known] },
            devices: { devices },
            provider: { _ in provider },
            lastSelection: { _ in lastSelection },
            rememberSelection: { project, target, device in
                remembered.mutate { $0.append("\(project.name)/\(target.name)/\(device.id)") }
            },
            activeSessionID: { activeID.value },
            supports: { _, _ in supportsActions },
            perform: { action, _ in
                performed.mutate { $0.append(action) }
                return action == .screenshot ? .file(screenshotURL) : .done
            }
        )
        return ControlHarness(
            handler: LiveControlHandler(sessions: store, sources: sources),
            store: store,
            activeID: activeID,
            performed: performed,
            remembered: remembered
        )
    }

    func run(cwd: String = "/work/demo") async throws -> SessionSummary {
        let response = await handler.handle(.run(RunParameters(workingDirectory: cwd)))
        guard case .session(let summary) = response else { throw ControlHarnessError.runFailed(response) }
        activeID.mutate { $0 = UUID(uuidString: summary.id) }
        return summary
    }
}
```

- [ ] **Step 3: Write the failing tests**

`Tests/LaunchdotCoreTests/Control/LiveControlHandlerTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

private final class FailingReloadHandle: RunHandle, @unchecked Sendable {
    let events = AsyncStream<RunEvent> { _ in }

    func hotReload() async throws -> Duration {
        throw FlutterRunError.requestFailed("Compilation failed")
    }

    func hotRestart() async throws -> Duration {
        throw FlutterRunError.requestFailed("Compilation failed")
    }

    func stop() async {}
}

@MainActor
final class LiveControlHandlerTests: XCTestCase {
    private func failureCode(_ response: ControlResponse) -> ControlErrorCode? {
        if case .failure(let error) = response { return error.code }
        return nil
    }

    func testListProjectsSummarizesTargets() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.listProjects)
        XCTAssertEqual(response, .projects([ProjectSummary(ControlHarness.project)]))
    }

    func testListDevicesIncludesBootableEmulators() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.listDevices)
        XCTAssertEqual(response, .devices([DeviceSummary(ControlHarness.iPhone), DeviceSummary(ControlHarness.pixel)]))
    }

    func testRunStartsASessionOnTheOnlyBootedDevice() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let response = await harness.handler.handle(.run(RunParameters(workingDirectory: "/work/demo/lib")))
        guard case .session(let summary) = response else { return XCTFail("Expected session, got \(response)") }
        XCTAssertEqual(summary.project, "demo")
        XCTAssertEqual(summary.target, "dev")
        XCTAssertEqual(summary.deviceId, "sim-1")
        XCTAssertEqual(summary.state, .starting)
        XCTAssertEqual(harness.store.sessions.count, 1)
        XCTAssertEqual(harness.remembered.value, ["demo/dev/sim-1"])
    }

    func testRunWithAnUnbootedDeviceExplainsHowToBootIt() async {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let response = await harness.handler.handle(.run(RunParameters(project: "demo", device: "Pixel 8")))
        guard case .failure(let error) = response else { return XCTFail("Expected failure") }
        XCTAssertEqual(error.code, .deviceNotFound)
        XCTAssertTrue(error.message.contains("not booted"))
        XCTAssertTrue(harness.store.sessions.isEmpty)
    }

    func testRunWithAnUnknownProjectFails() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.run(RunParameters(project: "ghost")))
        XCTAssertEqual(failureCode(response), .projectNotFound)
    }

    func testListSessionsMarksTheActiveSession() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let started = try await harness.run()
        let response = await harness.handler.handle(.listSessions)
        XCTAssertEqual(response, .sessions([started.withActive(true)]))
    }

    func testHotReloadUsesTheActiveSession() async throws {
        let handle = FakeRunHandle()
        let harness = ControlHarness.make(handles: [handle])
        let started = try await harness.run()
        let response = await harness.handler.handle(.hotReload(SessionParameters()))
        XCTAssertEqual(response, .reloaded(ReloadSummary(sessionId: started.id, kind: .reload, durationMilliseconds: 120)))
        XCTAssertEqual(handle.reloadCount.value, 1)
    }

    func testHotRestartReportsTheRestartKind() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let started = try await harness.run()
        let response = await harness.handler.handle(.hotRestart(SessionParameters(session: String(started.id.prefix(8)))))
        XCTAssertEqual(response, .reloaded(ReloadSummary(sessionId: started.id, kind: .restart, durationMilliseconds: 120)))
    }

    func testHotReloadWithoutSessionsFails() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.hotReload(SessionParameters()))
        XCTAssertEqual(failureCode(response), .noActiveSession)
    }

    func testReloadFailureCarriesTheRecentLog() async throws {
        let harness = ControlHarness.make(handles: [FailingReloadHandle()])
        _ = try await harness.run()
        harness.store.sessions[0].apply(.log("lib/main.dart:3:1: Error: Expected ';'"))
        let response = await harness.handler.handle(.hotReload(SessionParameters()))
        XCTAssertEqual(
            response,
            .failure(ControlError(.actionFailed, "Compilation failed", details: ["lib/main.dart:3:1: Error: Expected ';'"]))
        )
    }

    func testStopStopsTheSession() async throws {
        let handle = FakeRunHandle()
        let harness = ControlHarness.make(handles: [handle])
        _ = try await harness.run()
        let response = await harness.handler.handle(.stop(SessionParameters()))
        XCTAssertEqual(response, .done(MessageSummary(message: "Stopped demo dev on iPhone 17.")))
        XCTAssertEqual(handle.stopCount.value, 1)
    }

    func testReadLogReturnsTheTailAndCursor() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let started = try await harness.run()
        for index in 0..<5 {
            harness.store.sessions[0].apply(.log("l\(index)"))
        }
        let response = await harness.handler.handle(.readLog(ReadLogParameters(lines: 2)))
        XCTAssertEqual(response, .log(LogSummary(sessionId: started.id, lines: ["l3", "l4"], cursor: 5)))
    }

    func testReadLogSinceCursorReturnsOnlyNewerLines() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        let started = try await harness.run()
        for index in 0..<5 {
            harness.store.sessions[0].apply(.log("l\(index)"))
        }
        let newer = await harness.handler.handle(.readLog(ReadLogParameters(since: 3)))
        XCTAssertEqual(newer, .log(LogSummary(sessionId: started.id, lines: ["l3", "l4"], cursor: 5)))
        let none = await harness.handler.handle(.readLog(ReadLogParameters(since: 5)))
        XCTAssertEqual(none, .log(LogSummary(sessionId: started.id, lines: [], cursor: 5)))
    }

    func testReadLogIsClampedToTwoThousandLines() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        _ = try await harness.run()
        for index in 0..<2_500 {
            harness.store.sessions[0].apply(.log("l\(index)"))
        }
        let response = await harness.handler.handle(.readLog(ReadLogParameters(lines: 10_000)))
        guard case .log(let log) = response else { return XCTFail("Expected log") }
        XCTAssertEqual(log.lines.count, 2_000)
        XCTAssertEqual(log.lines.last, "l2499")
    }

    func testScreenshotDefaultsToTheActiveSessionDevice() async throws {
        let harness = ControlHarness.make(handles: [FakeRunHandle()])
        _ = try await harness.run()
        let response = await harness.handler.handle(.screenshot(DeviceParameters()))
        XCTAssertEqual(response, .file(FileSummary(path: "/tmp/shot.png")))
        XCTAssertEqual(harness.performed.value, [.screenshot])
    }

    func testScreenshotOnAnUnsupportedDeviceFails() async {
        let harness = ControlHarness.make(supportsActions: false)
        let response = await harness.handler.handle(.screenshot(DeviceParameters(device: "iPhone 17")))
        XCTAssertEqual(failureCode(response), .unsupported)
        XCTAssertTrue(harness.performed.value.isEmpty)
    }

    func testDeepLinkRejectsAnInvalidURL() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.openDeepLink(DeepLinkParameters(url: "not a url")))
        XCTAssertEqual(failureCode(response), .invalidRequest)
    }

    func testDeepLinkOpensOnTheNamedDevice() async throws {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.openDeepLink(DeepLinkParameters(url: "myapp://home", device: "iphone")))
        XCTAssertEqual(response, .done(MessageSummary(message: "Opened myapp://home on iPhone 17.")))
        XCTAssertEqual(harness.performed.value, [.openDeepLink(try XCTUnwrap(URL(string: "myapp://home")))])
    }

    func testBootStartsAnAvailableEmulator() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.bootDevice(BootParameters(device: "Pixel 8")))
        XCTAssertEqual(response, .done(MessageSummary(message: "Booted Pixel 8.")))
        XCTAssertEqual(harness.performed.value, [.boot])
    }

    func testBootOfABootedDeviceIsANoOp() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.bootDevice(BootParameters(device: "iPhone 17")))
        XCTAssertEqual(response, .done(MessageSummary(message: "iPhone 17 is already booted.")))
        XCTAssertTrue(harness.performed.value.isEmpty)
    }

    func testBootWithoutADeviceIsInvalid() async {
        let harness = ControlHarness.make()
        let response = await harness.handler.handle(.bootDevice(BootParameters(device: "  ")))
        XCTAssertEqual(failureCode(response), .invalidRequest)
    }
}

private extension SessionSummary {
    func withActive(_ active: Bool) -> SessionSummary {
        SessionSummary(
            id: id, project: project, target: target, deviceId: deviceId, deviceName: deviceName,
            state: state, startedAtEpochSeconds: startedAtEpochSeconds, webURL: webURL,
            lastReloadMilliseconds: lastReloadMilliseconds, failureSummary: failureSummary, isActive: active
        )
    }
}
```

`Tests/LaunchdotCoreTests/Control/ControlEndToEndTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
final class ControlEndToEndTests: XCTestCase {
    func testRunReloadLogAndStopOverTheSocket() async throws {
        let directory = try ShortTempDirectory()
        addTeardownBlock { directory.remove() }
        let handle = FakeRunHandle()
        let harness = ControlHarness.make(handles: [handle])
        let server = ControlServer(socketURL: directory.socketURL, handler: harness.handler)
        try await server.start()
        let client = ControlClient(socketURL: directory.socketURL)

        let started = try await client.send(.run(RunParameters(workingDirectory: "/work/demo")))
        guard case .session(let summary) = started else { return XCTFail("Expected session, got \(started)") }
        harness.activeID.mutate { $0 = UUID(uuidString: summary.id) }

        handle.emit(.log("flutter: hello"))
        try await eventually { await MainActor.run { harness.store.sessions.first?.log.lines.count == 1 } }

        let reloaded = try await client.send(.hotReload(SessionParameters()))
        XCTAssertEqual(reloaded, .reloaded(ReloadSummary(sessionId: summary.id, kind: .reload, durationMilliseconds: 120)))

        let log = try await client.send(.readLog(ReadLogParameters()))
        guard case .log(let window) = log else { return XCTFail("Expected log, got \(log)") }
        XCTAssertTrue(window.lines.contains("flutter: hello"))

        let stopped = try await client.send(.stop(SessionParameters()))
        XCTAssertEqual(stopped, .done(MessageSummary(message: "Stopped demo dev on iPhone 17.")))
        XCTAssertEqual(handle.stopCount.value, 1)
        await server.stop()
    }
}
```

- [ ] **Step 4: Run the tests to verify they fail**

Run: `swift test --filter LiveControlHandlerTests`
Expected: build failure, `cannot find 'ControlSources' in scope`.

- [ ] **Step 5: Implement ControlSources**

`Sources/LaunchdotCore/Control/ControlSources.swift`:

```swift
import Foundation

public struct ControlSources: Sendable {
    public var projects: @Sendable () async -> [DetectedProject]
    public var devices: @Sendable () async -> [Device]
    public var provider: @Sendable (Project) async -> (any Provider)?
    public var lastSelection: @Sendable (Project) -> LastSelection?
    public var rememberSelection: @Sendable (Project, Target, Device) -> Void
    public var activeSessionID: @MainActor @Sendable () -> UUID?
    public var supports: @Sendable (DeviceAction, Device) -> Bool
    public var perform: @Sendable (DeviceAction, Device) async throws -> DeviceActionResult

    public init(
        projects: @escaping @Sendable () async -> [DetectedProject],
        devices: @escaping @Sendable () async -> [Device],
        provider: @escaping @Sendable (Project) async -> (any Provider)?,
        lastSelection: @escaping @Sendable (Project) -> LastSelection?,
        rememberSelection: @escaping @Sendable (Project, Target, Device) -> Void,
        activeSessionID: @escaping @MainActor @Sendable () -> UUID?,
        supports: @escaping @Sendable (DeviceAction, Device) -> Bool,
        perform: @escaping @Sendable (DeviceAction, Device) async throws -> DeviceActionResult
    ) {
        self.projects = projects
        self.devices = devices
        self.provider = provider
        self.lastSelection = lastSelection
        self.rememberSelection = rememberSelection
        self.activeSessionID = activeSessionID
        self.supports = supports
        self.perform = perform
    }
}
```

- [ ] **Step 6: Implement LiveControlHandler**

`Sources/LaunchdotCore/Control/LiveControlHandler.swift`:

```swift
import Foundation

enum ControlErrorMessage {
    static func describe(_ error: Error) -> String {
        if let flutter = error as? FlutterRunError {
            switch flutter {
            case .notRunning: return "The session is not running."
            case .requestFailed(let message): return message
            case .processExited: return "The flutter process exited."
            }
        }
        return error.localizedDescription
    }
}

extension SessionSummary {
    @MainActor
    init(_ session: RunSession, isActive: Bool) {
        self.init(
            id: session.id.uuidString.lowercased(),
            project: session.project.name,
            target: session.target.name,
            deviceId: session.device.id,
            deviceName: session.device.name,
            state: SessionState(session.status),
            startedAtEpochSeconds: Int(session.startedAt.timeIntervalSince1970),
            webURL: session.webURL?.absoluteString,
            lastReloadMilliseconds: session.lastReload?.wholeMilliseconds,
            failureSummary: session.failureSummary,
            isActive: isActive
        )
    }
}

@MainActor
public final class LiveControlHandler: ControlHandler {
    private static let failureLogLines = 20

    private let sessions: SessionStore
    private let sources: ControlSources
    private var lastRunProject: Project?

    public init(sessions: SessionStore, sources: ControlSources) {
        self.sessions = sessions
        self.sources = sources
    }

    public func handle(_ request: ControlRequest) async -> ControlResponse {
        do {
            return try await respond(to: request)
        } catch let error as ControlError {
            return .failure(error)
        } catch {
            return .failure(ControlError(.actionFailed, ControlErrorMessage.describe(error)))
        }
    }

    private func respond(to request: ControlRequest) async throws -> ControlResponse {
        switch request {
        case .listProjects:
            return .projects(await sources.projects().map { ProjectSummary($0) })
        case .listDevices:
            return .devices(await sources.devices().map { DeviceSummary($0) })
        case .listSessions:
            let activeID = sources.activeSessionID()
            return .sessions(sessions.sessions.map { SessionSummary($0, isActive: $0.id == activeID) })
        case .run(let parameters):
            return try await run(parameters)
        case .hotReload(let parameters):
            return try await reload(parameters, kind: .reload)
        case .hotRestart(let parameters):
            return try await reload(parameters, kind: .restart)
        case .stop(let parameters):
            return try await stop(parameters)
        case .readLog(let parameters):
            return try readLog(parameters)
        case .screenshot(let parameters):
            return try await screenshot(parameters)
        case .openDeepLink(let parameters):
            return try await openDeepLink(parameters)
        case .bootDevice(let parameters):
            return try await boot(parameters)
        }
    }

    private var recentProjects: [Project] {
        [lastRunProject].compactMap { $0 } + sessions.sessions.reversed().map(\.project)
    }

    private func run(_ parameters: RunParameters) async throws -> ControlResponse {
        let detected = try ControlResolver.project(
            reference: parameters.project,
            workingDirectory: parameters.workingDirectory,
            entries: await sources.projects(),
            recent: recentProjects
        )
        let last = sources.lastSelection(detected.project)
        let target = try ControlResolver.target(reference: parameters.target, in: detected, last: last)
        let device = try await bootedDevice(reference: parameters.device, preferredID: last?.deviceId)
        guard let provider = await sources.provider(detected.project) else {
            throw ControlError(.unsupported, "No provider is available for \(detected.project.provider.rawValue) projects.")
        }
        let session = try await sessions.start(project: detected.project, target: target, device: device, provider: provider)
        sources.rememberSelection(detected.project, target, device)
        lastRunProject = detected.project
        return .session(SessionSummary(session, isActive: session.id == sources.activeSessionID()))
    }

    private func reload(_ parameters: SessionParameters, kind: ReloadKind) async throws -> ControlResponse {
        let session = try resolveSession(parameters.session)
        do {
            let duration: Duration
            switch kind {
            case .reload: duration = try await sessions.reload(session)
            case .restart: duration = try await sessions.restart(session)
            }
            return .reloaded(ReloadSummary(
                sessionId: session.id.uuidString.lowercased(),
                kind: kind,
                durationMilliseconds: duration.wholeMilliseconds
            ))
        } catch {
            throw ControlError(
                .actionFailed,
                ControlErrorMessage.describe(error),
                details: Array(session.log.lines.suffix(Self.failureLogLines))
            )
        }
    }

    private func stop(_ parameters: SessionParameters) async throws -> ControlResponse {
        let session = try resolveSession(parameters.session)
        await sessions.stop(session)
        return .done(MessageSummary(message: "Stopped \(session.project.name) \(session.target.name) on \(session.device.name)."))
    }

    private func readLog(_ parameters: ReadLogParameters) throws -> ControlResponse {
        let session = try resolveSession(parameters.session)
        let window = session.log.window(after: parameters.since, limit: ControlLimits.clampedLogLines(parameters.lines))
        return .log(LogSummary(sessionId: session.id.uuidString.lowercased(), lines: window.lines, cursor: window.cursor))
    }

    private func screenshot(_ parameters: DeviceParameters) async throws -> ControlResponse {
        let device = try await actionDevice(parameters.device)
        try requireSupport(.screenshot, on: device, label: "screenshots")
        switch try await sources.perform(.screenshot, device) {
        case .file(let url):
            return .file(FileSummary(path: url.path))
        case .done:
            throw ControlError(.actionFailed, "The screenshot produced no file.")
        }
    }

    private func openDeepLink(_ parameters: DeepLinkParameters) async throws -> ControlResponse {
        guard let url = URL(string: parameters.url), url.scheme != nil else {
            throw ControlError(.invalidRequest, "\"\(parameters.url)\" is not a valid URL.")
        }
        let device = try await actionDevice(parameters.device)
        try requireSupport(.openDeepLink(url), on: device, label: "deep links")
        _ = try await sources.perform(.openDeepLink(url), device)
        return .done(MessageSummary(message: "Opened \(parameters.url) on \(device.name)."))
    }

    private func boot(_ parameters: BootParameters) async throws -> ControlResponse {
        guard ControlResolver.cleaned(parameters.device) != nil else {
            throw ControlError(.invalidRequest, "boot_device requires a device.")
        }
        let device = try ControlResolver.device(reference: parameters.device, among: await sources.devices())
        if device.state == .booted {
            return .done(MessageSummary(message: "\(device.name) is already booted."))
        }
        try requireSupport(.boot, on: device, label: "booting")
        _ = try await sources.perform(.boot, device)
        return .done(MessageSummary(message: "Booted \(device.name)."))
    }

    private func resolveSession(_ reference: String?) throws -> RunSession {
        let id = try ControlResolver.session(
            reference: reference,
            ids: sessions.sessions.map(\.id),
            activeID: sources.activeSessionID()
        )
        guard let session = sessions.sessions.first(where: { $0.id == id }) else {
            throw ControlError(.sessionNotFound, "The session no longer exists.")
        }
        return session
    }

    private func bootedDevice(reference: String?, preferredID: String? = nil) async throws -> Device {
        let all = await sources.devices()
        let booted = all.filter { $0.state == .booted }
        do {
            return try ControlResolver.device(reference: reference, among: booted, preferredID: preferredID)
        } catch let error as ControlError where error.code == .deviceNotFound {
            if let reference, let match = try? ControlResolver.device(reference: reference, among: all), match.state != .booted {
                throw ControlError(.deviceNotFound, "\(match.name) is not booted. Boot it first.")
            }
            throw error
        }
    }

    private func actionDevice(_ reference: String?) async throws -> Device {
        if ControlResolver.cleaned(reference) == nil, let session = try? resolveSession(nil) {
            return session.device
        }
        return try await bootedDevice(reference: reference)
    }

    private func requireSupport(_ action: DeviceAction, on device: Device, label: String) throws {
        guard sources.supports(action, device) else {
            throw ControlError(.unsupported, "\(device.name) does not support \(label).")
        }
    }
}
```

- [ ] **Step 7: Run the tests to verify they pass**

Run: `swift test --filter LiveControlHandlerTests && swift test --filter ControlEndToEndTests`
Expected: `Executed 21 tests, with 0 failures` and `Executed 1 test, with 0 failures`.

- [ ] **Step 8: Commit**

```bash
git add Sources/LaunchdotCore/Control/ControlSources.swift Sources/LaunchdotCore/Control/LiveControlHandler.swift Tests/LaunchdotCoreTests/Support Tests/LaunchdotCoreTests/Control/LiveControlHandlerTests.swift Tests/LaunchdotCoreTests/Control/ControlEndToEndTests.swift
git commit -m "feat(control): add live control handler over sessions and device actions"
```

---

### Task 9: CLIInstaller

> **Already landed by Plan 10.** Plan 10's branch (`plan/10-shortcuts-menubar-settings`) committed `Sources/LaunchdotCore/Control/CLIInstaller.swift` and `Tests/LaunchdotCoreTests/Control/CLIInstallerTests.swift` with exactly the code below (commit `feat(control): add CLI installer that links the helper into ~/.local/bin`). Do not re-create them: confirm both files exist and match, run `swift test --filter CLIInstallerTests`, and skip the commit step.

Installs a symlink `~/.local/bin/launchdot` pointing at the helper embedded in the app (`Contents/Helpers/launchdot`). It replaces its own or any stale symlink, never overwrites a regular file, and uninstall only removes a link that points at this app's helper.

**Files:**
- Create: `Sources/LaunchdotCore/Control/CLIInstaller.swift`
- Test: `Tests/LaunchdotCoreTests/Control/CLIInstallerTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class CLIInstallerTests: XCTestCase {
    private func makeInstaller(withHelper: Bool = true) throws -> (installer: CLIInstaller, helper: URL, binDirectory: URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ld-cli-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        let helper = base.appendingPathComponent("Helpers/launchdot")
        if withHelper {
            try FileManager.default.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: helper.path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
        }
        let bin = base.appendingPathComponent("home/.local/bin", isDirectory: true)
        return (CLIInstaller(helperURL: helper, installDirectory: bin), helper, bin)
    }

    func testInstallCreatesTheDirectoryAndSymlink() throws {
        let (installer, helper, _) = try makeInstaller()
        XCTAssertEqual(installer.status(), .notInstalled)
        let link = try installer.install()
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), helper.path)
        XCTAssertEqual(installer.status(), .installed)
    }

    func testInstallReplacesAnExistingSymlink() throws {
        let (installer, helper, bin) = try makeInstaller()
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: installer.linkURL, withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
        XCTAssertEqual(installer.status(), .pointsElsewhere(URL(fileURLWithPath: "/usr/bin/true")))
        try installer.install()
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: installer.linkURL.path), helper.path)
    }

    func testInstallRefusesToOverwriteARegularFile() throws {
        let (installer, _, bin) = try makeInstaller()
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: installer.linkURL.path, contents: Data("mine".utf8))
        XCTAssertEqual(installer.status(), .blockedByFile)
        XCTAssertThrowsError(try installer.install()) {
            XCTAssertEqual($0 as? CLIInstallError, .blockedByExistingFile(installer.linkURL))
        }
        XCTAssertEqual(try String(contentsOf: installer.linkURL, encoding: .utf8), "mine")
    }

    func testInstallFailsWithoutTheHelper() throws {
        let (installer, helper, _) = try makeInstaller(withHelper: false)
        XCTAssertFalse(installer.isHelperAvailable)
        XCTAssertThrowsError(try installer.install()) {
            XCTAssertEqual($0 as? CLIInstallError, .helperMissing(helper))
        }
    }

    func testUninstallRemovesOnlyItsOwnLink() throws {
        let (installer, _, _) = try makeInstaller()
        try installer.install()
        try installer.uninstall()
        XCTAssertEqual(installer.status(), .notInstalled)

        try FileManager.default.createSymbolicLink(at: installer.linkURL, withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
        try installer.uninstall()
        XCTAssertEqual(installer.status(), .pointsElsewhere(URL(fileURLWithPath: "/usr/bin/true")))
    }

    func testPathDetection() throws {
        let (installer, _, bin) = try makeInstaller()
        XCTAssertTrue(installer.isInstallDirectoryOnPath("/usr/bin:\(bin.path):/bin"))
        XCTAssertTrue(installer.isInstallDirectoryOnPath("\(bin.path)/"))
        XCTAssertFalse(installer.isInstallDirectoryOnPath("/usr/bin:/bin"))
        XCTAssertFalse(installer.isInstallDirectoryOnPath(""))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter CLIInstallerTests`
Expected: build failure, `cannot find 'CLIInstaller' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Control/CLIInstaller.swift`:

```swift
import Foundation

public enum CLIInstallStatus: Equatable, Sendable {
    case notInstalled
    case installed
    case pointsElsewhere(URL)
    case blockedByFile
}

public enum CLIInstallError: Error, Equatable, Sendable {
    case helperMissing(URL)
    case blockedByExistingFile(URL)
}

extension CLIInstallError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .helperMissing(let url):
            return "The command line tool is not bundled with this build (\(url.path))."
        case .blockedByExistingFile(let url):
            return "\(url.path) already exists and is not a symlink. Remove it and try again."
        }
    }
}

public struct CLIInstaller: Sendable {
    public static let commandName = "launchdot"

    public let helperURL: URL
    public let installDirectory: URL

    public init(helperURL: URL, installDirectory: URL) {
        self.helperURL = helperURL
        self.installDirectory = installDirectory
    }

    public static func standard(
        bundle: Bundle = .main,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> CLIInstaller {
        CLIInstaller(
            helperURL: bundle.bundleURL.appendingPathComponent("Contents/Helpers/\(commandName)"),
            installDirectory: home.appendingPathComponent(".local/bin", isDirectory: true)
        )
    }

    public var linkURL: URL {
        installDirectory.appendingPathComponent(Self.commandName)
    }

    public var isHelperAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: helperURL.path)
    }

    public func isInstallDirectoryOnPath(_ searchPath: String) -> Bool {
        let target = installDirectory.standardizedFileURL.path
        return searchPath.split(separator: ":").contains {
            URL(fileURLWithPath: String($0)).standardizedFileURL.path == target
        }
    }

    public func status() -> CLIInstallStatus {
        switch Self.entry(at: linkURL) {
        case .missing:
            return .notInstalled
        case .symlink(let destination):
            return destination == helperURL.path ? .installed : .pointsElsewhere(URL(fileURLWithPath: destination))
        case .other:
            return .blockedByFile
        }
    }

    @discardableResult
    public func install() throws -> URL {
        guard isHelperAvailable else {
            throw CLIInstallError.helperMissing(helperURL)
        }
        try FileManager.default.createDirectory(at: installDirectory, withIntermediateDirectories: true)
        switch Self.entry(at: linkURL) {
        case .missing:
            break
        case .symlink:
            try FileManager.default.removeItem(at: linkURL)
        case .other:
            throw CLIInstallError.blockedByExistingFile(linkURL)
        }
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: helperURL)
        return linkURL
    }

    public func uninstall() throws {
        guard status() == .installed else { return }
        try FileManager.default.removeItem(at: linkURL)
    }

    private enum Entry {
        case missing
        case symlink(destination: String)
        case other
    }

    private static func entry(at url: URL) -> Entry {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            return .missing
        }
        guard (attributes[.type] as? FileAttributeType) == .typeSymbolicLink else {
            return .other
        }
        let destination = (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) ?? ""
        return .symlink(destination: destination)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter CLIInstallerTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Control/CLIInstaller.swift Tests/LaunchdotCoreTests/Control/CLIInstallerTests.swift
git commit -m "feat(control): add CLI installer that links the helper into ~/.local/bin"
```

---

### Task 10: ControlTextFormatter

**Files:**
- Create: `Sources/LaunchdotCore/Control/ControlTextFormatter.swift`
- Test: `Tests/LaunchdotCoreTests/Control/ControlTextFormatterTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class ControlTextFormatterTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_010_000)

    private func cells(_ line: String) -> [String] {
        line.components(separatedBy: "  ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func column(_ needle: String, in line: String) -> Int? {
        line.range(of: needle).map { line.distance(from: line.startIndex, to: $0.lowerBound) }
    }

    func testProjectsTable() {
        let projects = [
            ProjectSummary(id: "/work/isa", name: "isa-atende", root: "/work/isa", workingDirectory: "packages/app", provider: .flutter, source: .file, targets: ["dev", "stage"]),
            ProjectSummary(id: "/work/demo", name: "demo", root: "/work/demo", workingDirectory: nil, provider: .flutter, source: .detected, targets: ["default"])
        ]
        let lines = ControlTextFormatter.render(.projects(projects), now: now).components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(cells(lines[0]), ["NAME", "PROVIDER", "TARGETS", "ROOT"])
        XCTAssertEqual(cells(lines[1]), ["isa-atende", "flutter", "dev,stage", "/work/isa"])
        XCTAssertEqual(cells(lines[2]), ["demo", "flutter", "default", "/work/demo"])
        XCTAssertEqual(column("PROVIDER", in: lines[0]), column("flutter", in: lines[1]))
        XCTAssertEqual(column("ROOT", in: lines[0]), column("/work/demo", in: lines[2]))
    }

    func testSessionsTable() {
        let running = SessionSummary(
            id: "0a1b2c3d-0000-0000-0000-000000000001", project: "demo", target: "dev", deviceId: "sim-1", deviceName: "iPhone 17",
            state: .running, startedAtEpochSeconds: 1_700_010_000 - 4_320, webURL: nil, lastReloadMilliseconds: 312, failureSummary: nil, isActive: true
        )
        let building = SessionSummary(
            id: "ffee0011-0000-0000-0000-000000000002", project: "isa-atende", target: "field", deviceId: "emu-1", deviceName: "Pixel 8",
            state: .building, startedAtEpochSeconds: 1_700_010_000 - 45, webURL: nil, lastReloadMilliseconds: nil, failureSummary: nil, isActive: false
        )
        let lines = ControlTextFormatter.render(.sessions([running, building]), now: now).components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(cells(lines[0]), ["ID", "STATE", "PROJECT", "TARGET", "DEVICE", "UPTIME", "RELOAD"])
        XCTAssertEqual(cells(lines[1]), ["*0a1b2c3d", "running", "demo", "dev", "iPhone 17", "1h 12m", "312ms"])
        XCTAssertEqual(cells(lines[2]), ["ffee0011", "building", "isa-atende", "field", "Pixel 8", "45s", "-"])
        XCTAssertTrue(lines[1].hasPrefix("*0a1b2c3d"))
        XCTAssertTrue(lines[2].hasPrefix(" ffee0011"))
        XCTAssertEqual(column("STATE", in: lines[0]), column("running", in: lines[1]))
        XCTAssertEqual(column("STATE", in: lines[0]), column("building", in: lines[2]))
    }

    func testDevicesTable() {
        let devices = [DeviceSummary(id: "emu-1", name: "Pixel 8", platform: .android, kind: .emulator, state: .available)]
        let lines = ControlTextFormatter.render(.devices(devices), now: now).components(separatedBy: "\n")
        XCTAssertEqual(cells(lines[0]), ["ID", "NAME", "PLATFORM", "KIND", "STATE"])
        XCTAssertEqual(cells(lines[1]), ["emu-1", "Pixel 8", "android", "emulator", "available"])
    }

    func testEmptyListsSayWhatIsMissing() {
        XCTAssertEqual(ControlTextFormatter.render(.sessions([]), now: now), "No sessions.")
        XCTAssertEqual(ControlTextFormatter.render(.projects([]), now: now), "No projects.")
        XCTAssertEqual(ControlTextFormatter.render(.devices([]), now: now), "No devices.")
    }

    func testReloadAndRestartLines() {
        XCTAssertEqual(ControlTextFormatter.render(.reloaded(ReloadSummary(sessionId: "s", kind: .reload, durationMilliseconds: 312)), now: now), "Hot reload in 312 ms")
        XCTAssertEqual(ControlTextFormatter.render(.reloaded(ReloadSummary(sessionId: "s", kind: .restart, durationMilliseconds: 2_100)), now: now), "Hot restart in 2100 ms")
    }

    func testLogFileDoneAndFailure() {
        XCTAssertEqual(ControlTextFormatter.render(.log(LogSummary(sessionId: "s", lines: ["a", "b"], cursor: 2)), now: now), "a\nb")
        XCTAssertEqual(ControlTextFormatter.render(.file(FileSummary(path: "/tmp/x.png")), now: now), "/tmp/x.png")
        XCTAssertEqual(ControlTextFormatter.render(.done(MessageSummary(message: "Booted")), now: now), "Booted")
        XCTAssertEqual(
            ControlTextFormatter.render(.failure(ControlError(.deviceNotFound, "No device matches \"x\". Devices:", details: ["a", "b"])), now: now),
            "error: No device matches \"x\". Devices:\na\nb"
        )
    }

    func testUptimeBoundaries() {
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: 0), "0s")
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: 59), "59s")
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: 60), "1m")
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: 3_599), "59m")
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: 3_600), "1h 0m")
        XCTAssertEqual(ControlTextFormatter.uptime(seconds: -5), "0s")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ControlTextFormatterTests`
Expected: build failure, `cannot find 'ControlTextFormatter' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Control/ControlTextFormatter.swift`:

```swift
import Foundation

public enum ControlTextFormatter {
    public static func render(_ response: ControlResponse, now: Date) -> String {
        switch response {
        case .projects(let projects):
            return table(
                headers: ["NAME", "PROVIDER", "TARGETS", "ROOT"],
                rows: projects.map { [$0.name, $0.provider.rawValue, $0.targets.joined(separator: ","), $0.root] },
                empty: "No projects."
            )
        case .devices(let devices):
            return table(
                headers: ["ID", "NAME", "PLATFORM", "KIND", "STATE"],
                rows: devices.map { [$0.id, $0.name, $0.platform.rawValue, $0.kind.rawValue, $0.state.rawValue] },
                empty: "No devices."
            )
        case .sessions(let sessions):
            return sessionTable(sessions, now: now)
        case .session(let session):
            return sessionTable([session], now: now)
        case .reloaded(let reload):
            let label = reload.kind == .reload ? "Hot reload" : "Hot restart"
            return "\(label) in \(reload.durationMilliseconds) ms"
        case .log(let log):
            return log.lines.joined(separator: "\n")
        case .file(let file):
            return file.path
        case .done(let message):
            return message.message
        case .failure(let error):
            return "error: " + error.renderedMessage
        }
    }

    static func uptime(seconds: Int) -> String {
        let clamped = max(seconds, 0)
        if clamped < 60 { return "\(clamped)s" }
        if clamped < 3_600 { return "\(clamped / 60)m" }
        return "\(clamped / 3_600)h \((clamped % 3_600) / 60)m"
    }

    private static func sessionTable(_ sessions: [SessionSummary], now: Date) -> String {
        let nowSeconds = Int(now.timeIntervalSince1970)
        return table(
            headers: [" ID", "STATE", "PROJECT", "TARGET", "DEVICE", "UPTIME", "RELOAD"],
            rows: sessions.map { session in
                [
                    (session.isActive ? "*" : " ") + String(session.id.prefix(8)),
                    session.state.rawValue,
                    session.project,
                    session.target,
                    session.deviceName,
                    uptime(seconds: nowSeconds - session.startedAtEpochSeconds),
                    session.lastReloadMilliseconds.map { "\($0)ms" } ?? "-"
                ]
            },
            empty: "No sessions."
        )
    }

    static func table(headers: [String], rows: [[String]], empty: String) -> String {
        guard !rows.isEmpty else { return empty }
        let all = [headers] + rows
        let widths = headers.indices.map { column in all.map { $0[column].count }.max() ?? 0 }
        return all.map { row in
            row.enumerated().map { index, cell in
                index == row.count - 1 ? cell : cell.padding(toLength: widths[index], withPad: " ", startingAt: 0)
            }.joined(separator: "  ")
        }.joined(separator: "\n")
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ControlTextFormatterTests`
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Control/ControlTextFormatter.swift Tests/LaunchdotCoreTests/Control/ControlTextFormatterTests.swift
git commit -m "feat(control): format control responses as terminal tables"
```

---

### Task 11: MCP wire types, tool catalog and request mapping

Everything is typed: JSON-RPC envelopes are generic structs, the JSON Schema in `tools/list` is modeled with `MCPInputSchema`/`MCPSchemaProperty`, tool names are `ControlCommand` cases, tool arguments are one `MCPToolArguments` struct keyed by the `MCPArgument` enum. `MCPToolCallParams` decodes `name` into the enum first and `arguments` second.

**Files:**
- Create: `Sources/LaunchdotCore/Control/MCP/JSONRPC.swift`, `MCPModels.swift`, `MCPToolCatalog.swift`
- Test: `Tests/LaunchdotCoreTests/Control/MCPToolCatalogTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter MCPToolCatalogTests`
Expected: build failure, `cannot find 'MCPToolCatalog' in scope`.

- [ ] **Step 3: Implement JSON-RPC types**

`Sources/LaunchdotCore/Control/MCP/JSONRPC.swift`:

```swift
import Foundation

enum JSONRPCErrorCode: Int, Sendable {
    case parseError = -32700
    case invalidRequest = -32600
    case methodNotFound = -32601
    case invalidParams = -32602
    case internalError = -32603
}

enum JSONRPCID: Codable, Hashable, Sendable {
    case number(Int)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) {
            self = .number(number)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        }
    }
}

struct JSONRPCEnvelope: Decodable {
    let id: JSONRPCID?
    let method: String?
}

struct JSONRPCRequest<Params: Decodable>: Decodable {
    let id: JSONRPCID?
    let method: String
    let params: Params?
}

struct JSONRPCErrorBody: Codable, Equatable {
    let code: Int
    let message: String
}

struct JSONRPCSuccess<Payload: Codable>: Codable {
    var jsonrpc: String
    let id: JSONRPCID
    let result: Payload

    init(id: JSONRPCID, result: Payload) {
        jsonrpc = "2.0"
        self.id = id
        self.result = result
    }
}

struct JSONRPCFailure: Codable {
    private enum CodingKeys: String, CodingKey {
        case jsonrpc, id, error
    }

    var jsonrpc: String
    let id: JSONRPCID?
    let error: JSONRPCErrorBody

    init(id: JSONRPCID?, code: JSONRPCErrorCode, message: String) {
        jsonrpc = "2.0"
        self.id = id
        error = JSONRPCErrorBody(code: code.rawValue, message: message)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        jsonrpc = try container.decode(String.self, forKey: .jsonrpc)
        id = try container.decodeIfPresent(JSONRPCID.self, forKey: .id)
        error = try container.decode(JSONRPCErrorBody.self, forKey: .error)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(jsonrpc, forKey: .jsonrpc)
        try container.encode(id, forKey: .id)
        try container.encode(error, forKey: .error)
    }
}
```

- [ ] **Step 4: Implement MCP models**

`Sources/LaunchdotCore/Control/MCP/MCPModels.swift`:

```swift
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
```

- [ ] **Step 5: Implement the catalog and mapping**

`Sources/LaunchdotCore/Control/MCP/MCPToolCatalog.swift`:

```swift
import Foundation

private struct ArgumentSpec {
    let argument: MCPArgument
    let type: MCPSchemaType
    let description: String
    var isRequired = false
    var minimum: Int?
    var maximum: Int?

    static func text(_ argument: MCPArgument, _ description: String, required: Bool = false) -> ArgumentSpec {
        ArgumentSpec(argument: argument, type: .string, description: description, isRequired: required)
    }

    static func integer(_ argument: MCPArgument, _ description: String, minimum: Int, maximum: Int? = nil) -> ArgumentSpec {
        ArgumentSpec(argument: argument, type: .integer, description: description, minimum: minimum, maximum: maximum)
    }
}

enum MCPToolCatalog {
    static var definitions: [MCPToolDefinition] {
        ControlCommand.allCases.map(definition(for:))
    }

    static func definition(for tool: ControlCommand) -> MCPToolDefinition {
        let session = ArgumentSpec.text(.session, "Session id or unique id prefix. Defaults to the active session.")
        let device = ArgumentSpec.text(.device, "Device id or name. Defaults to the active session's device.")
        switch tool {
        case .listProjects:
            return make(tool, "List the projects Launchdot knows about, with their run targets.", [])
        case .listDevices:
            return make(tool, "List connected devices plus emulators and simulators that can be booted. State is booted, offline or available.", [])
        case .listSessions:
            return make(tool, "List running and recently finished run sessions with their status.", [])
        case .run:
            return make(tool, "Start a run session on a booted device. Omitted arguments use the project containing the working directory and the last used target and device.", [
                .text(.project, "Project name or path."),
                .text(.target, "Target name, for example dev."),
                .text(.device, "Device id or name. The device must be booted.")
            ])
        case .hotReload:
            return make(tool, "Hot reload a session. Returns the reload duration, or the error and recent log lines when it fails.", [session])
        case .hotRestart:
            return make(tool, "Hot restart a session. Returns the restart duration, or the error and recent log lines when it fails.", [session])
        case .stop:
            return make(tool, "Stop a session.", [session])
        case .readLog:
            return make(tool, "Read the tail of a session log. Returns the lines and a cursor; pass the cursor back as since to read only newer lines.", [
                session,
                .integer(.lines, "Number of lines to return, newest last.", minimum: 1, maximum: ControlLimits.maxLogLines),
                .integer(.since, "Cursor returned by a previous read_log call. Only newer lines are returned.", minimum: 0)
            ])
        case .screenshot:
            return make(tool, "Take a screenshot of a device. Returns the image and the saved file path.", [device])
        case .openDeepLink:
            return make(tool, "Open a deep link or URL on a device.", [
                .text(.url, "The URL to open, for example myapp://orders/42.", required: true),
                device
            ])
        case .bootDevice:
            return make(tool, "Boot an emulator or simulator.", [
                .text(.device, "Device id or name of an emulator or simulator.", required: true)
            ])
        }
    }

    private static func make(_ tool: ControlCommand, _ description: String, _ arguments: [ArgumentSpec]) -> MCPToolDefinition {
        let required = arguments.filter(\.isRequired).map(\.argument.rawValue)
        return MCPToolDefinition(
            name: tool.rawValue,
            description: description,
            inputSchema: MCPInputSchema(
                type: .object,
                properties: Dictionary(uniqueKeysWithValues: arguments.map {
                    (
                        $0.argument.rawValue,
                        MCPSchemaProperty(type: $0.type, description: $0.description, minimum: $0.minimum, maximum: $0.maximum)
                    )
                }),
                required: required.isEmpty ? nil : required,
                additionalProperties: false
            )
        )
    }
}

enum MCPToolMapping {
    static func request(for tool: ControlCommand, arguments: MCPToolArguments, workingDirectory: String) throws -> ControlRequest {
        switch tool {
        case .listProjects:
            return .listProjects
        case .listDevices:
            return .listDevices
        case .listSessions:
            return .listSessions
        case .run:
            return .run(RunParameters(
                project: arguments.project,
                target: arguments.target,
                device: arguments.device,
                workingDirectory: workingDirectory
            ))
        case .hotReload:
            return .hotReload(SessionParameters(session: arguments.session))
        case .hotRestart:
            return .hotRestart(SessionParameters(session: arguments.session))
        case .stop:
            return .stop(SessionParameters(session: arguments.session))
        case .readLog:
            return .readLog(ReadLogParameters(
                session: arguments.session,
                lines: arguments.lines.map { ControlLimits.clampedLogLines($0) },
                since: arguments.since
            ))
        case .screenshot:
            return .screenshot(DeviceParameters(device: arguments.device))
        case .openDeepLink:
            guard let url = arguments.url else { throw MCPToolCallError.missingArgument(.url) }
            return .openDeepLink(DeepLinkParameters(url: url, device: arguments.device))
        case .bootDevice:
            guard let device = arguments.device else { throw MCPToolCallError.missingArgument(.device) }
            return .bootDevice(BootParameters(device: device))
        }
    }
}
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter MCPToolCatalogTests`
Expected: `Executed 9 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/Control/MCP Tests/LaunchdotCoreTests/Control/MCPToolCatalogTests.swift
git commit -m "feat(control): add typed MCP wire models, tool catalog and request mapping"
```

---

### Task 12: MCPServer

`handle(line:)` takes one newline-delimited JSON-RPC message and returns the response line, or `nil` for notifications (any message without an `id`, even unknown methods). Error codes: unparseable → -32700 with `"id":null`, not a request object → -32600, unknown method → -32601, bad or missing arguments and unknown tool → -32602. A tool that fails while executing returns a normal result with `isError: true`. The server asks for no data it does not use: screenshots are read from disk by this process and returned as an image block, so the app never holds image bytes.

**Files:**
- Create: `Sources/LaunchdotCore/Control/MCP/MCPServer.swift`
- Test: `Tests/LaunchdotCoreTests/Control/MCPServerTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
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
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter MCPServerTests`
Expected: build failure, `cannot find 'MCPServer' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Control/MCP/MCPServer.swift`:

```swift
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
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter MCPServerTests`
Expected: `Executed 23 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Control/MCP/MCPServer.swift Tests/LaunchdotCoreTests/Control/MCPServerTests.swift
git commit -m "feat(control): add stdio MCP server dispatcher with typed JSON-RPC"
```

---

### Task 13: `launchdot` subcommands and the MCP stdio loop

The executable only parses arguments, builds a `ControlRequest`, sends it through `AppConnector` (which launches the app with `open -g -b` when the socket is not there) and prints the result. A path-like project argument (`.`, `./x`, `/abs`, `~/x`) is sent as the working directory so the app resolves it against known project roots. `launchdot mcp` reads newline-delimited JSON-RPC from stdin until EOF and writes only JSON-RPC to stdout; the app is launched on the first tool call, not at `initialize`.

**Files:**
- Create: `Sources/launchdot-cli/CLIRunner.swift`
- Create: `Sources/launchdot-cli/Commands.swift`
- Modify: `Sources/launchdot-cli/LaunchdotCommand.swift`

- [ ] **Step 1: Write the runner**

`Sources/launchdot-cli/CLIRunner.swift`:

```swift
import ArgumentParser
import Foundation
import LaunchdotCore

struct OutputOptions: ParsableArguments {
    @Flag(name: .long, help: "Print the raw JSON response.")
    var json = false
}

enum StandardStream {
    case output
    case error

    func write(_ text: String) {
        let terminated = text.hasSuffix("\n") ? text : text + "\n"
        let handle = self == .output ? FileHandle.standardOutput : FileHandle.standardError
        handle.write(Data(terminated.utf8))
    }
}

enum CLIRunner {
    static func makeConnector() -> AppConnector {
        AppConnector(
            transport: ControlClient(socketURL: ControlPaths.socketURL()),
            launcher: OpenCommandLauncher(bundleIdentifier: ControlPaths.appBundleIdentifier)
        )
    }

    static func execute(_ request: ControlRequest, output: OutputOptions) async throws {
        let response: ControlResponse
        do {
            response = try await makeConnector().send(request)
        } catch {
            StandardStream.error.write("launchdot: \(error.localizedDescription)")
            throw ExitCode.failure
        }
        if case .failure(let failure) = response {
            StandardStream.error.write("launchdot: " + failure.renderedMessage)
            throw ExitCode.failure
        }
        if output.json {
            StandardStream.output.write(try ControlCodec.encodeString(response))
            return
        }
        let text = ControlTextFormatter.render(response, now: Date())
        if !text.isEmpty {
            StandardStream.output.write(text)
        }
        if case .log(let log) = response {
            StandardStream.error.write("cursor: \(log.cursor)")
        }
    }

    static var currentDirectory: String {
        FileManager.default.currentDirectoryPath
    }

    static func absolutePathIfPathLike(_ value: String) -> String? {
        guard value.hasPrefix(".") || value.hasPrefix("/") || value.hasPrefix("~") else { return nil }
        let expanded = (value as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, relativeTo: URL(fileURLWithPath: currentDirectory)).standardizedFileURL.path
    }
}
```

- [ ] **Step 2: Write the subcommands**

`Sources/launchdot-cli/Commands.swift`:

```swift
import ArgumentParser
import Foundation
import LaunchdotCore

struct Projects: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "List projects and their targets.")

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.listProjects, output: output)
    }
}

struct Devices: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "List devices, emulators and simulators.")

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.listDevices, output: output)
    }
}

struct Sessions: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "List run sessions.")

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.listSessions, output: output)
    }
}

struct Run: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Start a session. Defaults to the project in the current directory and the last used target and device.")

    @Argument(help: "Project name or path.")
    var project: String?

    @Option(name: .shortAndLong, help: "Target name.")
    var target: String?

    @Option(name: .shortAndLong, help: "Device id or name (must be booted).")
    var device: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        var parameters = RunParameters(target: target, device: device, workingDirectory: CLIRunner.currentDirectory)
        if let project {
            if let path = CLIRunner.absolutePathIfPathLike(project) {
                parameters.workingDirectory = path
            } else {
                parameters.project = project
            }
        }
        try await CLIRunner.execute(.run(parameters), output: output)
    }
}

struct Reload: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Hot reload a session.")

    @Argument(help: "Session id or prefix. Defaults to the active session.")
    var session: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.hotReload(SessionParameters(session: session)), output: output)
    }
}

struct Restart: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Hot restart a session.")

    @Argument(help: "Session id or prefix. Defaults to the active session.")
    var session: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.hotRestart(SessionParameters(session: session)), output: output)
    }
}

struct Stop: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Stop a session.")

    @Argument(help: "Session id or prefix. Defaults to the active session.")
    var session: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.stop(SessionParameters(session: session)), output: output)
    }
}

struct Log: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Print the tail of a session log. The cursor for --since is printed on stderr.")

    @Argument(help: "Session id or prefix. Defaults to the active session.")
    var session: String?

    @Option(name: [.customShort("n"), .long], help: "Number of lines (at most 2000).")
    var lines: Int?

    @Option(help: "Only lines after this cursor.")
    var since: Int?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        let parameters = ReadLogParameters(session: session, lines: lines, since: since)
        try await CLIRunner.execute(.readLog(parameters), output: output)
    }
}

struct Screenshot: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Take a screenshot and print the saved file path.")

    @Argument(help: "Device id or name. Defaults to the active session's device.")
    var device: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.screenshot(DeviceParameters(device: device)), output: output)
    }
}

struct Link: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Open a deep link on a device.")

    @Argument(help: "The URL to open.")
    var url: String

    @Argument(help: "Device id or name. Defaults to the active session's device.")
    var device: String?

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.openDeepLink(DeepLinkParameters(url: url, device: device)), output: output)
    }
}

struct Boot: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Boot an emulator or simulator.")

    @Argument(help: "Device id or name.")
    var device: String

    @OptionGroup var output: OutputOptions

    func run() async throws {
        try await CLIRunner.execute(.bootDevice(BootParameters(device: device)), output: output)
    }
}

struct Mcp: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Run the MCP server over stdio for coding agents.")

    func run() async throws {
        let server = MCPServer(
            transport: CLIRunner.makeConnector(),
            workingDirectory: CLIRunner.currentDirectory,
            version: LaunchdotCommand.versionString
        )
        while let line = readLine(strippingNewline: true) {
            guard !line.isEmpty, let reply = await server.handle(line: line) else { continue }
            StandardStream.output.write(reply)
        }
    }
}
```

- [ ] **Step 3: Register the subcommands**

In `Sources/launchdot-cli/LaunchdotCommand.swift` replace `subcommands: []` with:

```swift
        subcommands: [
            Projects.self, Devices.self, Sessions.self, Run.self,
            Reload.self, Restart.self, Stop.self, Log.self,
            Screenshot.self, Link.self, Boot.self, Mcp.self
        ]
```

- [ ] **Step 4: Build and check the help**

Run: `swift build --product launchdot && .build/debug/launchdot --help`
Expected: `Build complete!` and a SUBCOMMANDS list containing `projects`, `devices`, `sessions`, `run`, `reload`, `restart`, `stop`, `log`, `screenshot`, `link`, `boot`, `mcp`.

Run: `.build/debug/launchdot run --help`
Expected: usage `launchdot run [<project>] [--target <target>] [--device <device>] [--json]`.

- [ ] **Step 5: Smoke-test the MCP loop without the app**

Run:

```bash
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"smoke","version":"0"}}}' '{"jsonrpc":"2.0","method":"notifications/initialized"}' '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' | .build/debug/launchdot mcp | cut -c1-120
```

Expected: exactly two lines; the first starts with `{"id":1,"jsonrpc":"2.0","result":{"capabilities":{"tools":{"listChanged":false}},"protocolVersion":"2025-06-18"`, the second starts with `{"id":2,"jsonrpc":"2.0","result":{"tools":[`. The process exits on its own at end of input.

- [ ] **Step 6: Commit**

```bash
git add Sources/launchdot-cli
git commit -m "feat(cli): add launchdot subcommands and the stdio MCP server"
```

---

### Task 14: Settings section to install the CLI

> **Already landed by Plan 10.** `Sources/LaunchdotUI/Settings/CLIInstallSection.swift` exists with exactly the code below, and Plan 10's General tab already mounts it as `CLIInstallSection(installer: .standard(), searchPath:)`. Do not re-create it: confirm the file matches and skip the commit step.

Needs Plan 04's `LaunchdotUI` target. This task only creates the view; it edits no file of another plan. The Settings window does not exist yet (Plan 10 runs after this plan), so nothing mounts the view here: Plan 10 places it in its General tab as `CLIInstallSection(installer: .standard(), searchPath:)`, passing the `PATH` value of Plan 02's `EnvironmentStore.current()`. The logic it calls is the tested `CLIInstaller` (Task 9).

**Files:**
- Create: `Sources/LaunchdotUI/Settings/CLIInstallSection.swift`

- [ ] **Step 1: Write the view**

```swift
import LaunchdotCore
import SwiftUI

public struct CLIInstallSection: View {
    private let installer: CLIInstaller
    private let searchPath: String
    @State private var status: CLIInstallStatus
    @State private var failureMessage: String?

    public init(installer: CLIInstaller, searchPath: String) {
        self.installer = installer
        self.searchPath = searchPath
        _status = State(initialValue: installer.status())
    }

    public var body: some View {
        Section("Command line") {
            LabeledContent("launchdot") {
                Text(statusText)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button(status == .installed ? "Reinstall" : "Install in ~/.local/bin") {
                    perform { _ = try installer.install() }
                }
                .disabled(!installer.isHelperAvailable)
                if status == .installed {
                    Button("Remove") {
                        perform { try installer.uninstall() }
                    }
                }
            }
            if status == .installed && !installer.isInstallDirectoryOnPath(searchPath) {
                Text("~/.local/bin is not on your PATH. Add it to your shell profile:\nexport PATH=\"$HOME/.local/bin:$PATH\"")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if let failureMessage {
                Text(failureMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var statusText: String {
        switch status {
        case .notInstalled: return installer.isHelperAvailable ? "Not installed" : "Not bundled with this build"
        case .installed: return "Installed"
        case .pointsElsewhere(let url): return "Linked to \(url.path)"
        case .blockedByFile: return "A file named launchdot already exists"
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            failureMessage = nil
        } catch {
            failureMessage = error.localizedDescription
        }
        status = installer.status()
    }
}
```

- [ ] **Step 2: Build**

Run: `swift build --target LaunchdotUI`
Expected: `Build complete!`.

- [ ] **Step 3: Commit**

```bash
git add Sources/LaunchdotUI/Settings/CLIInstallSection.swift
git commit -m "feat(ui): add settings section to install the command line tool"
```

---

### Task 15: Start the server in the app and embed the CLI

Needs Plan 04 (`AppDelegate` composition root, `AppModel`, `project.yml`), Plan 06 (its final wiring task adds `deviceCatalog` to the delegate, `devicePanel` to `AppModel`, and makes `DevicesPanelModel.toolbox` a `public private(set) var` replaced through `replaceToolbox(_:)` once the login-shell environment is captured) and Plan 09 (`CommandProvider`). `ControlBootstrap` is the only place that knows how the app's objects map to `ControlSources`. It reads the device action runner from `model.devicePanel` at request time, so a toolbox replaced after launch is picked up, and it reads projects through a closure over the delegate's current `catalog`, so Plan 10's `rebuildCatalog()` is followed without re-creating the server. Device discovery for `list_devices`/`boot_device` follows spec §11.6: the daemon interest is raised only for the duration of the request (`DiscoveryInterest.controlRequest`) and dropped afterwards. The 1.5 s settle delay is the single timer in the control path and runs only inside a device request.

**Files:**
- Create: `Sources/App/ControlBootstrap.swift`
- Modify: `Sources/App/AppDelegate.swift` (Plan 04 Task 16, as changed by Plans 05, 07 and 06)
- Modify: `project.yml` (Plan 04 Task 16)

- [ ] **Step 1: Write the bootstrap**

`Sources/App/ControlBootstrap.swift`:

```swift
import Foundation
import LaunchdotCore
import LaunchdotUI
import OSLog

@MainActor
final class ControlBootstrap {
    private static let deviceSettleDelay: Duration = .milliseconds(1_500)
    private static let logger = Logger(subsystem: ControlPaths.appBundleIdentifier, category: "control")

    private let model: AppModel
    private let projects: @MainActor @Sendable () async -> [DetectedProject]
    private let deviceCatalog: DeviceCatalog
    private let environmentStore: EnvironmentStore
    private var server: ControlServer?

    init(
        model: AppModel,
        projects: @escaping @MainActor @Sendable () async -> [DetectedProject],
        deviceCatalog: DeviceCatalog,
        environmentStore: EnvironmentStore
    ) {
        self.model = model
        self.projects = projects
        self.deviceCatalog = deviceCatalog
        self.environmentStore = environmentStore
    }

    func start() {
        let handler = LiveControlHandler(sessions: model.sessions, sources: makeSources())
        let server = ControlServer(socketURL: ControlPaths.socketURL(), handler: handler)
        self.server = server
        Task {
            do {
                try await server.start()
            } catch {
                Self.logger.error("Control server failed to start: \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        guard let server else { return }
        self.server = nil
        Task { await server.stop() }
    }

    private func makeSources() -> ControlSources {
        let preferences = model.preferences
        let projects = projects
        let environmentStore = environmentStore
        return ControlSources(
            projects: { await projects() },
            devices: { [weak self] in await self?.availableDevices() ?? [] },
            provider: { project in await Self.provider(for: project, environmentStore: environmentStore) },
            lastSelection: { project in preferences.value(for: CorePreferences.lastSelection)[project.id] },
            rememberSelection: { project, target, device in
                var selections = preferences.value(for: CorePreferences.lastSelection)
                selections[project.id] = LastSelection(targetName: target.name, deviceId: device.id)
                preferences.set(selections, for: CorePreferences.lastSelection)
            },
            activeSessionID: { [weak model] in model?.activeSessionID },
            supports: { [weak self] action, device in
                MainActor.assumeIsolated { self?.actionRunner().supports(action, on: device) ?? false }
            },
            perform: { [weak self] action, device in
                guard let runner = await self?.actionRunner() else { throw CancellationError() }
                return try await runner.perform(action, on: device)
            }
        )
    }

    private func actionRunner() -> DeviceActionRunner {
        model.devicePanel.toolbox.actionRunner(outputDirectory: model.devicePanel.outputDirectory)
    }

    private nonisolated static func provider(for project: Project, environmentStore: EnvironmentStore) async -> (any Provider)? {
        let environment = await environmentStore.current()
        switch project.provider {
        case .flutter:
            return FlutterProvider(environment: environment)
        case .command:
            let config = try? ConfigLoader.load(at: project.root)
            let blocks = config?.blocks ?? []
            let block = blocks.first { $0.name == project.name } ?? blocks.first
            return CommandProvider.provider(forRoot: project.root, block: block, environment: environment)
        }
    }

    private func availableDevices() async -> [Device] {
        let entries = await projects()
        guard let anchor = model.sessions.sessions.first?.project ?? entries.first?.project else {
            return mergedDevices()
        }
        let sdk = FlutterSDK(project: anchor, home: FileManager.default.homeDirectoryForCurrentUser)
        deviceCatalog.setInterest(.controlRequest, active: true, sdk: sdk)
        await deviceCatalog.refreshEmulators(sdk: sdk)
        try? await Task.sleep(for: Self.deviceSettleDelay)
        let devices = mergedDevices()
        deviceCatalog.setInterest(.controlRequest, active: false, sdk: sdk)
        return devices
    }

    private func mergedDevices() -> [Device] {
        let running = deviceCatalog.devices
        let bootable = deviceCatalog.emulators
            .filter { emulator in !running.contains { $0.id == emulator.id || $0.name == emulator.name } }
            .map {
                Device(
                    id: $0.id,
                    name: $0.name,
                    platform: $0.platform,
                    kind: $0.platform == .ios ? .simulator : .emulator,
                    state: .available
                )
            }
        return running + bootable
    }
}
```

`supports` is a synchronous `@Sendable` closure that `LiveControlHandler` calls on the main actor (it is `@MainActor`), so `MainActor.assumeIsolated` reads the current toolbox without a hop. `FlutterSDK(project:home:)` is Plan 03's resolver, the same one the delegate's discovery interest uses, so a control request and an open panel share one daemon per SDK (fvm projects included). A `.command` project gets Plan 09's `CommandProvider` from its `.launchdot.yml` block (matched by name, else the first block) or from preset detection.

- [ ] **Step 2: Start and stop it from the app delegate**

In `Sources/App/AppDelegate.swift`, the state after Plans 04, 05, 07, 06 and 10. Plan 10 replaced Plan 04's `dotPanel.show()` with the `chrome = ChromeAssembly(...)` call (the assembly shows the dot itself) and added the `chrome` property. Add the stored property. Before:

```swift
    private var discoverySDK: FlutterSDK?
    private var chrome: ChromeAssembly?
```

After:

```swift
    private var discoverySDK: FlutterSDK?
    private var chrome: ChromeAssembly?
    private var control: ControlBootstrap?
```

Start the server as the last statement of `applicationDidFinishLaunching`, right after Plan 10's `ChromeAssembly`. Before:

```swift
            runLast: { [weak self] in await self?.runLastSelection() },
            scanConfigurationChanged: { [weak self] in self?.rebuildCatalog() }
        )
    }
```

After:

```swift
            runLast: { [weak self] in await self?.runLastSelection() },
            scanConfigurationChanged: { [weak self] in self?.rebuildCatalog() }
        )
        startControlSurface()
    }
```

Stop it on quit. Before:

```swift
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        quitCoordinator?.reply(for: sender) ?? .terminateNow
    }
```

After:

```swift
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        quitCoordinator?.reply(for: sender) ?? .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        control?.stop()
    }
```

Add the factory method. Before:

```swift
    func runLastSelection() async {
        await model.runLast()
    }
```

After:

```swift
    func runLastSelection() async {
        await model.runLast()
    }

    private func startControlSurface() {
        let control = ControlBootstrap(
            model: model,
            projects: { [unowned self] in await self.catalog.entries },
            deviceCatalog: deviceCatalog,
            environmentStore: environmentStore
        )
        control.start()
        self.control = control
    }
```

The `projects` closure reads `self.catalog` on every request, so it always queries the catalog the delegate currently holds. A socket left behind by a hard kill is removed by the stale-socket cleanup on the next start.

- [ ] **Step 3: Embed the CLI at `Contents/Helpers/launchdot`**

In `project.yml` (Plan 04 Task 16 Step 2), add a post-build script to the `Launchdot` target and disable user-script sandboxing so SwiftPM can resolve packages. The helper is built universal (`--arch arm64 --arch x86_64`, products under `apple/Products/Release`), so the app and the CLI match on both architectures; Developer ID re-signing and notarization are Plan 12. Before:

```yaml
    settings:
      base:
        PRODUCT_NAME: Launchdot
        PRODUCT_BUNDLE_IDENTIFIER: com.samuelbrandani.launchdot
        ENABLE_HARDENED_RUNTIME: YES
        ENABLE_APP_SANDBOX: NO
        CODE_SIGN_STYLE: Manual
        CODE_SIGN_IDENTITY: "-"
schemes:
```

After:

```yaml
    settings:
      base:
        PRODUCT_NAME: Launchdot
        PRODUCT_BUNDLE_IDENTIFIER: com.samuelbrandani.launchdot
        ENABLE_HARDENED_RUNTIME: YES
        ENABLE_APP_SANDBOX: NO
        CODE_SIGN_STYLE: Manual
        CODE_SIGN_IDENTITY: "-"
        ENABLE_USER_SCRIPT_SANDBOXING: NO
    postBuildScripts:
      - name: Embed launchdot CLI
        basedOnDependencyAnalysis: false
        script: |
          set -euo pipefail
          xcrun swift build -c release --arch arm64 --arch x86_64 --product launchdot --package-path "$SRCROOT" --scratch-path "$DERIVED_FILE_DIR/cli-build"
          mkdir -p "$CODESIGNING_FOLDER_PATH/Contents/Helpers"
          cp "$DERIVED_FILE_DIR/cli-build/apple/Products/Release/launchdot" "$CODESIGNING_FOLDER_PATH/Contents/Helpers/launchdot"
          if [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
            codesign --force --options runtime --sign "$EXPANDED_CODE_SIGN_IDENTITY" "$CODESIGNING_FOLDER_PATH/Contents/Helpers/launchdot"
          fi
schemes:
```

`PRODUCT_BUNDLE_IDENTIFIER` stays `com.samuelbrandani.launchdot`, the value of `ControlPaths.appBundleIdentifier` (Task 1) that `AppConnector` launches with `open -g -b`.

- [ ] **Step 4: Build and smoke-test against the real app**

Run: `xcodegen generate && xcodebuild -scheme Launchdot -destination 'platform=macOS' -derivedDataPath build/xcode build 2>&1 | tail -3`
Expected: `** BUILD SUCCEEDED **`.

Run: `lipo -archs build/xcode/Build/Products/Debug/Launchdot.app/Contents/Helpers/launchdot`
Expected: `x86_64 arm64`.

Run: `open build/xcode/Build/Products/Debug/Launchdot.app`, then `printf '%s\n' '{"command":"list_sessions"}' | nc -U ~/Library/Application\ Support/Launchdot/launchdot.sock`
Expected: `{"data":[],"kind":"sessions"}`

Run: `stat -f '%Sp' ~/Library/Application\ Support/Launchdot/launchdot.sock`
Expected: `srw-------`

Run: `build/xcode/Build/Products/Debug/Launchdot.app/Contents/Helpers/launchdot projects`
Expected: a table with `NAME  PROVIDER  TARGETS  ROOT` (or `No projects.` before the first scan finishes).

Quit the app (choose "Keep running" if Plan 05's quit prompt appears) and run the same `launchdot projects` command again.
Expected: the app is started in the background (no focus steal) and the command succeeds after a short wait.

- [ ] **Step 5: Commit**

```bash
git add Sources/App project.yml
git commit -m "feat(app): start the control server and embed the launchdot CLI"
```

---

### Task 16: README and roadmap

**Files:**
- Modify: `README.md`
- Modify: `docs/superpowers/plans/2026-12-01-roadmap.md`

- [ ] **Step 1: Document the command line and MCP setup**

Append to `README.md`:

~~~markdown
## Command line and agents

Install the CLI from Settings › General › Command line (links `~/.local/bin/launchdot`).

```bash
launchdot projects
launchdot devices
launchdot run --target dev --device "iPhone 17"
launchdot reload
launchdot log --lines 100
launchdot screenshot
launchdot link myapp://orders/42
launchdot boot Pixel_8_API_34
```

`session` defaults to the active session, and the project is resolved from the current directory. The app is started in the background when it is not running.

MCP server for coding agents:

```bash
claude mcp add launchdot -- launchdot mcp
```

Tools: `list_projects`, `list_devices`, `list_sessions`, `run`, `hot_reload`, `hot_restart`, `stop`, `read_log`, `screenshot`, `open_deep_link`, `boot_device`.
~~~

- [ ] **Step 2: Mark the plan done**

In `docs/superpowers/plans/2026-12-01-roadmap.md`, change the status of row 08 from `[written](2026-12-01-08-control-surface.md)` to `done`.

- [ ] **Step 3: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 4: Commit**

```bash
git add README.md docs/superpowers/plans/2026-12-01-roadmap.md
git commit -m "docs: document the CLI and MCP server, mark plan 08 as done"
```

---

## Spec coverage

| Spec requirement | Task |
|---|---|
| §8 Unix socket at `~/Library/Application Support/Launchdot/launchdot.sock` | 1, 3, 4 |
| §8 CLI installed to `~/.local/bin` from Settings | 9, 14, 15 |
| §8 app started when not running | 5, 13 |
| §8 command table (11 commands/tools) | 2, 8, 11, 13 |
| §8 `session` defaults to active session | 6, 8 |
| §8 project resolved from cwd | 6, 8, 13 |
| §8 `hot_reload` returns duration or compile errors | 7, 8 |
| §8 `screenshot` path, MCP also returns the image | 8, 12 |
| §8 MCP over stdio (`initialize`, `tools/list`, `tools/call`) | 11, 12, 13 |
| §11.9 idle-free socket, background handling | 4 (DispatchSource accept, per-connection tasks) |
| §11.9 `read_log` ≤ 2,000 lines from the same ring buffer | 2, 7, 8, 11 |
| §11.9 no image data held by the app | 12 (file read in the MCP process) |
| §11.6 discovery only while a control request needs devices | 15 |
| §12 CLI/MCP tested against fake providers | 8 (end-to-end over the socket) |
