# Plan 01 — Core Run Engine Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A tested Swift package (`LaunchdotCore`) that runs a Flutter app through `flutter run --machine`, streams its events, performs hot reload / hot restart / stop, and tracks concurrent sessions.

**Architecture:** A SwiftPM package at the repository root. `ChildProcess` owns one OS process and always drains its output. `FlutterRunHandle` (an actor) splits output into lines, decodes the `--machine` JSON protocol into typed messages, sends typed requests on stdin and publishes `RunEvent`s. `FlutterProvider` builds the command and creates handles. `SessionStore` (main actor, Observation) turns events into session state. No UI in this plan; the app target comes in Plan 04.

**Tech Stack:** Swift 5.10 tools, macOS 14+, Foundation (`Process`, `Pipe`, `JSONDecoder`), Observation, XCTest. No third-party dependencies.

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §4.1, §4.2, §4.3 (run part), §5 (in-memory part), §11.4, §11.5.

**Conventions for every task:**
- No comments in code. Names carry the meaning.
- Protocol strings live in typed enums (`MachineEvent`, `MachineMethod`), never as bare literals in `switch`.
- JSON is decoded into typed `Decodable` structs, never `[String: Any]`.
- Commit messages: Conventional Commits, English, no co-author lines.

---

## File structure

```
Package.swift
Sources/LaunchdotCore/
  Model/ProviderKind.swift          provider identifiers
  Model/Device.swift                Device, DevicePlatform, DeviceKind
  Model/Project.swift               Project and its run directory
  Model/Target.swift                run configuration (flavor, entry, defines…)
  Model/RunEvent.swift              RunEvent, RunStatus
  Providers/Provider.swift          Provider and RunHandle protocols
  IO/LineSplitter.swift             bytes → lines, partial-line safe
  IO/RingBuffer.swift               bounded in-memory history
  Process/ChildProcess.swift        spawn, drain, write, terminate
  Flutter/MachineMessage.swift      typed incoming protocol messages + parser
  Flutter/MachineRequest.swift      typed outgoing requests
  Flutter/FlutterCommandBuilder.swift  `flutter run --machine` arguments
  Flutter/FlutterRunHandle.swift    the actor driving one `flutter run`
  Flutter/FlutterProvider.swift     Provider implementation
  Sessions/RunSession.swift         per-session observable state
  Sessions/SessionLog.swift         per-session observable log
  Sessions/SessionStore.swift       all sessions, start/reload/stop
Tests/LaunchdotCoreTests/
  ModelTests.swift
  LineSplitterTests.swift
  RingBufferTests.swift
  MachineMessageTests.swift
  MachineRequestTests.swift
  FlutterCommandBuilderTests.swift
  ChildProcessTests.swift
  FlutterRunHandleTests.swift
  SessionStoreTests.swift
  Support/Eventually.swift
  Support/Fakes.swift
  Fixtures/fake-flutter.sh
.github/workflows/ci.yml
```

---

### Task 1: Package scaffold and domain model

**Files:**
- Create: `Package.swift`
- Create: `Sources/LaunchdotCore/Model/ProviderKind.swift`
- Create: `Sources/LaunchdotCore/Model/Device.swift`
- Create: `Sources/LaunchdotCore/Model/Project.swift`
- Create: `Sources/LaunchdotCore/Model/Target.swift`
- Create: `Sources/LaunchdotCore/Model/RunEvent.swift`
- Create: `Tests/LaunchdotCoreTests/ModelTests.swift`
- Create: `Tests/LaunchdotCoreTests/Fixtures/.gitkeep`
- Modify: `.gitignore`

- [ ] **Step 1: Create the package manifest**

`Package.swift`:

```swift
// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Launchdot",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LaunchdotCore", targets: ["LaunchdotCore"])
    ],
    targets: [
        .target(name: "LaunchdotCore"),
        .testTarget(
            name: "LaunchdotCoreTests",
            dependencies: ["LaunchdotCore"],
            resources: [.copy("Fixtures")]
        )
    ]
)
```

Create the empty file `Tests/LaunchdotCoreTests/Fixtures/.gitkeep` so the resource folder exists.

Append to `.gitignore`:

```
.build/
Package.resolved
```

- [ ] **Step 2: Write the failing model test**

`Tests/LaunchdotCoreTests/ModelTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ModelTests: XCTestCase {
    func testRunDirectoryIsRootWhenNoWorkingDirectory() {
        let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
        XCTAssertEqual(project.runDirectory.path, "/tmp/demo")
    }

    func testRunDirectoryAppendsWorkingDirectory() {
        let project = Project(name: "isa-atende", root: URL(fileURLWithPath: "/tmp/isa"), workingDirectory: "packages/app")
        XCTAssertEqual(project.runDirectory.path, "/tmp/isa/packages/app")
    }

    func testProjectIdentityIsRootPath() {
        let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
        XCTAssertEqual(project.id, "/tmp/demo")
    }

    func testTargetDefaults() {
        let target = Target(name: "default")
        XCTAssertNil(target.flavor)
        XCTAssertNil(target.entry)
        XCTAssertTrue(target.defines.isEmpty)
        XCTAssertTrue(target.extraArguments.isEmpty)
        XCTAssertNil(target.webPort)
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter ModelTests`
Expected: build failure, `cannot find 'Project' in scope`.

- [ ] **Step 4: Write the model**

`Sources/LaunchdotCore/Model/ProviderKind.swift`:

```swift
public enum ProviderKind: String, Codable, Sendable {
    case flutter
    case command
}
```

`Sources/LaunchdotCore/Model/Device.swift`:

```swift
public enum DevicePlatform: String, Codable, Sendable {
    case ios
    case android
    case web
    case macos
    case linux
    case windows
    case unknown
}

public enum DeviceKind: String, Codable, Sendable {
    case physical
    case emulator
    case simulator
    case browser
}

public struct Device: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let platform: DevicePlatform
    public let kind: DeviceKind

    public init(id: String, name: String, platform: DevicePlatform, kind: DeviceKind) {
        self.id = id
        self.name = name
        self.platform = platform
        self.kind = kind
    }
}
```

`Sources/LaunchdotCore/Model/Project.swift`:

```swift
import Foundation

public struct Project: Identifiable, Hashable, Codable, Sendable {
    public let name: String
    public let root: URL
    public let workingDirectory: String?
    public let provider: ProviderKind
    public let usesFVM: Bool

    public init(
        name: String,
        root: URL,
        workingDirectory: String? = nil,
        provider: ProviderKind = .flutter,
        usesFVM: Bool = false
    ) {
        self.name = name
        self.root = root
        self.workingDirectory = workingDirectory
        self.provider = provider
        self.usesFVM = usesFVM
    }

    public var id: String { root.path }

    public var runDirectory: URL {
        guard let workingDirectory else { return root }
        return root.appendingPathComponent(workingDirectory, isDirectory: true)
    }
}
```

`Sources/LaunchdotCore/Model/Target.swift`:

```swift
public struct Target: Hashable, Codable, Sendable {
    public let name: String
    public let flavor: String?
    public let entry: String?
    public let defines: [String: String]
    public let extraArguments: [String]
    public let webPort: Int?

    public init(
        name: String,
        flavor: String? = nil,
        entry: String? = nil,
        defines: [String: String] = [:],
        extraArguments: [String] = [],
        webPort: Int? = nil
    ) {
        self.name = name
        self.flavor = flavor
        self.entry = entry
        self.defines = defines
        self.extraArguments = extraArguments
        self.webPort = webPort
    }
}
```

`Sources/LaunchdotCore/Model/RunEvent.swift`:

```swift
import Foundation

public enum RunEvent: Equatable, Sendable {
    case log(String)
    case progress(String)
    case started(url: URL?)
    case reloaded(Duration)
    case failed(String)
    case exited(Int32)
}

public enum RunStatus: String, Sendable {
    case starting
    case building
    case running
    case reloading
    case stopped
    case failed
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter ModelTests`
Expected: `Executed 4 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Package.swift .gitignore Sources Tests
git commit -m "feat(core): add package scaffold and domain model"
```

---

### Task 2: LineSplitter

**Files:**
- Create: `Sources/LaunchdotCore/IO/LineSplitter.swift`
- Test: `Tests/LaunchdotCoreTests/LineSplitterTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class LineSplitterTests: XCTestCase {
    func testSplitsCompleteLines() {
        var splitter = LineSplitter()
        XCTAssertEqual(splitter.append(Data("one\ntwo\n".utf8)), ["one", "two"])
    }

    func testKeepsPartialLineUntilNewlineArrives() {
        var splitter = LineSplitter()
        XCTAssertEqual(splitter.append(Data("hel".utf8)), [])
        XCTAssertEqual(splitter.append(Data("lo\nwor".utf8)), ["hello"])
        XCTAssertEqual(splitter.append(Data("ld\n".utf8)), ["world"])
    }

    func testStripsCarriageReturn() {
        var splitter = LineSplitter()
        XCTAssertEqual(splitter.append(Data("a\r\nb\r\n".utf8)), ["a", "b"])
    }

    func testKeepsEmptyLines() {
        var splitter = LineSplitter()
        XCTAssertEqual(splitter.append(Data("a\n\nb\n".utf8)), ["a", "", "b"])
    }

    func testFlushReturnsRemainderOnce() {
        var splitter = LineSplitter()
        _ = splitter.append(Data("tail".utf8))
        XCTAssertEqual(splitter.flush(), ["tail"])
        XCTAssertEqual(splitter.flush(), [])
    }

    func testMultibyteCharacterSplitAcrossChunks() {
        var splitter = LineSplitter()
        let bytes = Array("ação\n".utf8)
        XCTAssertEqual(splitter.append(Data(bytes[0..<2])), [])
        XCTAssertEqual(splitter.append(Data(bytes[2...])), ["ação"])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter LineSplitterTests`
Expected: build failure, `cannot find 'LineSplitter' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/IO/LineSplitter.swift`:

```swift
import Foundation

public struct LineSplitter: Sendable {
    private static let newline: UInt8 = 0x0A
    private static let carriageReturn: UInt8 = 0x0D

    private var buffer = Data()

    public init() {}

    public mutating func append(_ data: Data) -> [String] {
        buffer.append(data)
        var lines: [String] = []
        var lineStart = buffer.startIndex
        while let newlineIndex = buffer[lineStart...].firstIndex(of: Self.newline) {
            lines.append(Self.decode(buffer[lineStart..<newlineIndex]))
            lineStart = buffer.index(after: newlineIndex)
        }
        buffer.removeSubrange(buffer.startIndex..<lineStart)
        return lines
    }

    public mutating func flush() -> [String] {
        guard !buffer.isEmpty else { return [] }
        let remainder = Self.decode(buffer[...])
        buffer.removeAll()
        return [remainder]
    }

    private static func decode(_ bytes: Data.SubSequence) -> String {
        var line = bytes
        if line.last == carriageReturn {
            line = line.dropLast()
        }
        return String(decoding: line, as: UTF8.self)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter LineSplitterTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/IO/LineSplitter.swift Tests/LaunchdotCoreTests/LineSplitterTests.swift
git commit -m "feat(core): add line splitter for process output"
```

---

### Task 3: RingBuffer

**Files:**
- Create: `Sources/LaunchdotCore/IO/RingBuffer.swift`
- Test: `Tests/LaunchdotCoreTests/RingBufferTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class RingBufferTests: XCTestCase {
    func testKeepsInsertionOrderBelowCapacity() {
        var buffer = RingBuffer<Int>(capacity: 3)
        buffer.append(1)
        buffer.append(2)
        XCTAssertEqual(buffer.elements, [1, 2])
        XCTAssertEqual(buffer.count, 2)
    }

    func testDropsOldestWhenFull() {
        var buffer = RingBuffer<Int>(capacity: 3)
        buffer.append(contentsOf: [1, 2, 3, 4, 5])
        XCTAssertEqual(buffer.elements, [3, 4, 5])
        XCTAssertEqual(buffer.count, 3)
    }

    func testSuffixReturnsNewest() {
        var buffer = RingBuffer<Int>(capacity: 4)
        buffer.append(contentsOf: [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(buffer.suffix(2), [5, 6])
    }

    func testEmptyBuffer() {
        let buffer = RingBuffer<String>(capacity: 2)
        XCTAssertEqual(buffer.elements, [])
        XCTAssertEqual(buffer.suffix(5), [])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter RingBufferTests`
Expected: build failure, `cannot find 'RingBuffer' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/IO/RingBuffer.swift`:

```swift
public struct RingBuffer<Element> {
    public let capacity: Int
    private var storage: [Element] = []
    private var head = 0

    public init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
        storage.reserveCapacity(capacity)
    }

    public var count: Int { storage.count }

    public var elements: [Element] {
        Array(storage[head...] + storage[..<head])
    }

    public mutating func append(_ element: Element) {
        if storage.count < capacity {
            storage.append(element)
        } else {
            storage[head] = element
            head = (head + 1) % capacity
        }
    }

    public mutating func append(contentsOf newElements: some Sequence<Element>) {
        for element in newElements {
            append(element)
        }
    }

    public func suffix(_ maxLength: Int) -> [Element] {
        Array(elements.suffix(maxLength))
    }
}

extension RingBuffer: Sendable where Element: Sendable {}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter RingBufferTests`
Expected: `Executed 4 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/IO/RingBuffer.swift Tests/LaunchdotCoreTests/RingBufferTests.swift
git commit -m "feat(core): add bounded ring buffer for session history"
```

---

### Task 4: Machine protocol messages (incoming)

`flutter run --machine` prints protocol lines as a one-element JSON array (`[{"event":"app.start","params":{…}}]`) mixed with plain text. Responses to our requests look like `[{"id":1,"result":…}]` or `[{"id":1,"error":"…"}]`. Field types vary between events (`app.log` has `"error": true`, `app.stop` has `"error": "<message>"`), so every field decodes tolerantly.

**Files:**
- Create: `Sources/LaunchdotCore/Flutter/MachineMessage.swift`
- Test: `Tests/LaunchdotCoreTests/MachineMessageTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class MachineMessageTests: XCTestCase {
    func testPlainTextIsNotProtocol() {
        XCTAssertNil(MachineParser.parse("Launching lib/main.dart on iPhone in debug mode..."))
    }

    func testMalformedJsonIsNotProtocol() {
        XCTAssertNil(MachineParser.parse("[{oops"))
    }

    func testAppStart() {
        let line = #"[{"event":"app.start","params":{"appId":"a1","deviceId":"d","directory":"/x","supportsRestart":true}}]"#
        XCTAssertEqual(MachineParser.parse(line), .appStart(appId: "a1"))
    }

    func testAppStarted() {
        XCTAssertEqual(MachineParser.parse(#"[{"event":"app.started","params":{"appId":"a1"}}]"#), .appStarted(appId: "a1"))
    }

    func testAppProgress() {
        let line = #"[{"event":"app.progress","params":{"appId":"a1","id":"1","progressId":null,"message":"Running Gradle task 'assembleDevDebug'...","finished":false}}]"#
        XCTAssertEqual(MachineParser.parse(line), .appProgress(message: "Running Gradle task 'assembleDevDebug'...", finished: false))
    }

    func testAppProgressWithoutFinishedDefaultsToFalse() {
        let line = #"[{"event":"app.progress","params":{"appId":"a1","message":"Syncing files..."}}]"#
        XCTAssertEqual(MachineParser.parse(line), .appProgress(message: "Syncing files...", finished: false))
    }

    func testWebLaunchUrl() {
        let line = #"[{"event":"app.webLaunchUrl","params":{"url":"http://localhost:8080","launched":false}}]"#
        XCTAssertEqual(MachineParser.parse(line), .webLaunchURL(URL(string: "http://localhost:8080")!))
    }

    func testAppLogWithBooleanError() {
        let line = #"[{"event":"app.log","params":{"appId":"a1","log":"flutter: hello","error":true}}]"#
        XCTAssertEqual(MachineParser.parse(line), .appLog("flutter: hello"))
    }

    func testDaemonLogMessage() {
        let line = #"[{"event":"daemon.logMessage","params":{"level":"error","message":"Gradle build failed"}}]"#
        XCTAssertEqual(MachineParser.parse(line), .daemonLog("Gradle build failed"))
    }

    func testAppStopWithError() {
        let line = #"[{"event":"app.stop","params":{"appId":"a1","error":"Device disconnected"}}]"#
        XCTAssertEqual(MachineParser.parse(line), .appStop(appId: "a1", error: "Device disconnected"))
    }

    func testAppStopWithoutError() {
        XCTAssertEqual(MachineParser.parse(#"[{"event":"app.stop","params":{"appId":"a1"}}]"#), .appStop(appId: "a1", error: nil))
    }

    func testSuccessfulResponse() {
        XCTAssertEqual(MachineParser.parse(#"[{"id":3,"result":{"code":0,"message":""}}]"#), .response(id: 3, error: nil))
    }

    func testFailedResponse() {
        XCTAssertEqual(MachineParser.parse(#"[{"id":4,"error":"Hot reload rejected","trace":"..."}]"#), .response(id: 4, error: "Hot reload rejected"))
    }

    func testUnknownEvent() {
        XCTAssertEqual(MachineParser.parse(#"[{"event":"daemon.connected","params":{"version":"0.6.1","pid":1}}]"#), .other(event: "daemon.connected"))
    }

    func testIncomingRequestFromToolIsIgnoredAsOther() {
        XCTAssertEqual(MachineParser.parse(#"[{"id":9,"method":"app.exposeUrl","params":{"url":"x"}}]"#), .other(event: "app.exposeUrl"))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter MachineMessageTests`
Expected: build failure, `cannot find 'MachineParser' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Flutter/MachineMessage.swift`:

```swift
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
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter MachineMessageTests`
Expected: `Executed 15 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/MachineMessage.swift Tests/LaunchdotCoreTests/MachineMessageTests.swift
git commit -m "feat(flutter): parse flutter run --machine protocol messages"
```

---

### Task 5: Machine protocol requests (outgoing)

**Files:**
- Create: `Sources/LaunchdotCore/Flutter/MachineRequest.swift`
- Test: `Tests/LaunchdotCoreTests/MachineRequestTests.swift`

- [ ] **Step 1: Write the failing test**

The test decodes what was encoded, so it does not depend on JSON key order.

```swift
import XCTest
@testable import LaunchdotCore

final class MachineRequestTests: XCTestCase {
    private struct DecodedRequest: Decodable, Equatable {
        let method: String
        let id: Int
        let params: DecodedParams
    }

    private struct DecodedParams: Decodable, Equatable {
        let appId: String
        let fullRestart: Bool?
        let pause: Bool?
    }

    private func decode(_ line: String) throws -> DecodedRequest {
        XCTAssertTrue(line.hasSuffix("\n"))
        XCTAssertFalse(line.dropLast().contains("\n"))
        return try XCTUnwrap(JSONDecoder().decode([DecodedRequest].self, from: Data(line.utf8)).first)
    }

    func testHotReloadRequest() throws {
        let line = try MachineRequest.restart(appId: "a1", fullRestart: false, id: 7).encodedLine()
        XCTAssertEqual(try decode(line), DecodedRequest(method: "app.restart", id: 7, params: DecodedParams(appId: "a1", fullRestart: false, pause: false)))
    }

    func testHotRestartRequest() throws {
        let line = try MachineRequest.restart(appId: "a1", fullRestart: true, id: 8).encodedLine()
        XCTAssertEqual(try decode(line).params.fullRestart, true)
    }

    func testStopRequestOmitsRestartFields() throws {
        let line = try MachineRequest.stop(appId: "a1", id: 9).encodedLine()
        XCTAssertEqual(try decode(line), DecodedRequest(method: "app.stop", id: 9, params: DecodedParams(appId: "a1", fullRestart: nil, pause: nil)))
        XCTAssertFalse(line.contains("fullRestart"))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter MachineRequestTests`
Expected: build failure, `cannot find 'MachineRequest' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Flutter/MachineRequest.swift`:

```swift
import Foundation

enum MachineMethod: String, Encodable {
    case appRestart = "app.restart"
    case appStop = "app.stop"
}

struct MachineRequest: Encodable {
    let method: MachineMethod
    let params: MachineRequestParams
    let id: Int

    static func restart(appId: String, fullRestart: Bool, id: Int) -> MachineRequest {
        MachineRequest(
            method: .appRestart,
            params: MachineRequestParams(appId: appId, fullRestart: fullRestart, pause: false),
            id: id
        )
    }

    static func stop(appId: String, id: Int) -> MachineRequest {
        MachineRequest(
            method: .appStop,
            params: MachineRequestParams(appId: appId, fullRestart: nil, pause: nil),
            id: id
        )
    }

    func encodedLine() throws -> String {
        let data = try JSONEncoder().encode([self])
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}

struct MachineRequestParams: Encodable {
    let appId: String
    let fullRestart: Bool?
    let pause: Bool?
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter MachineRequestTests`
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/MachineRequest.swift Tests/LaunchdotCoreTests/MachineRequestTests.swift
git commit -m "feat(flutter): encode restart and stop requests"
```

---

### Task 6: FlutterCommandBuilder

**Files:**
- Create: `Sources/LaunchdotCore/Flutter/FlutterCommandBuilder.swift`
- Test: `Tests/LaunchdotCoreTests/FlutterCommandBuilderTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class FlutterCommandBuilderTests: XCTestCase {
    private let iPhone = Device(id: "ABC-123", name: "iPhone 17", platform: .ios, kind: .simulator)

    func testMinimalCommand() {
        let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
        let command = FlutterCommandBuilder.run(project: project, target: Target(name: "default"), device: iPhone)
        XCTAssertEqual(command.arguments, ["flutter", "run", "--machine", "-d", "ABC-123"])
        XCTAssertEqual(command.workingDirectory.path, "/tmp/demo")
    }

    func testFullTargetWithFVMAndWorkingDirectory() {
        let project = Project(name: "isa-atende", root: URL(fileURLWithPath: "/tmp/isa"), workingDirectory: "packages/app", usesFVM: true)
        let target = Target(
            name: "field",
            flavor: "dev",
            entry: "lib/main_dev.dart",
            defines: ["ISA_FIELD_LOG": "true", "API_HOST": "api-dev"],
            extraArguments: ["--no-pub"],
            webPort: 8080
        )
        let command = FlutterCommandBuilder.run(project: project, target: target, device: iPhone)
        XCTAssertEqual(command.arguments, [
            "fvm", "flutter", "run", "--machine", "-d", "ABC-123",
            "--flavor", "dev",
            "-t", "lib/main_dev.dart",
            "--dart-define=API_HOST=api-dev",
            "--dart-define=ISA_FIELD_LOG=true",
            "--web-port", "8080",
            "--no-pub"
        ])
        XCTAssertEqual(command.workingDirectory.path, "/tmp/isa/packages/app")
    }

    func testInvocationOverrideReplacesFlutterExecutable() {
        let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"), usesFVM: true)
        let command = FlutterCommandBuilder.run(project: project, target: Target(name: "default"), device: iPhone, invocation: ["/bin/bash", "/tmp/fake.sh"])
        XCTAssertEqual(command.arguments, ["/bin/bash", "/tmp/fake.sh", "run", "--machine", "-d", "ABC-123"])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter FlutterCommandBuilderTests`
Expected: build failure, `cannot find 'FlutterCommandBuilder' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Flutter/FlutterCommandBuilder.swift`:

```swift
import Foundation

public struct FlutterCommand: Equatable, Sendable {
    public let arguments: [String]
    public let workingDirectory: URL
}

public enum FlutterCommandBuilder {
    private static let flutterInvocation = ["flutter"]
    private static let fvmInvocation = ["fvm", "flutter"]

    public static func run(project: Project, target: Target, device: Device, invocation: [String]? = nil) -> FlutterCommand {
        var arguments = invocation ?? (project.usesFVM ? fvmInvocation : flutterInvocation)
        arguments += ["run", "--machine", "-d", device.id]
        if let flavor = target.flavor {
            arguments += ["--flavor", flavor]
        }
        if let entry = target.entry {
            arguments += ["-t", entry]
        }
        for (key, value) in target.defines.sorted(by: { $0.key < $1.key }) {
            arguments.append("--dart-define=\(key)=\(value)")
        }
        if let webPort = target.webPort {
            arguments += ["--web-port", String(webPort)]
        }
        arguments += target.extraArguments
        return FlutterCommand(arguments: arguments, workingDirectory: project.runDirectory)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter FlutterCommandBuilderTests`
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/FlutterCommandBuilder.swift Tests/LaunchdotCoreTests/FlutterCommandBuilderTests.swift
git commit -m "feat(flutter): build flutter run --machine command lines"
```

---

### Task 7: ChildProcess

Spec §11.5: the child's output must always be drained, and exit is reported only after the output reached EOF (with a 1 s cap, since tools like Gradle can keep the pipe open in a grandchild). Spec §9: stop escalates SIGTERM → SIGKILL. `SIGPIPE` is ignored so writing to a dead child throws instead of killing Launchdot.

**Files:**
- Create: `Sources/LaunchdotCore/Process/ChildProcess.swift`
- Create: `Tests/LaunchdotCoreTests/Support/Eventually.swift`
- Test: `Tests/LaunchdotCoreTests/ChildProcessTests.swift`

- [ ] **Step 1: Write the test support helper**

`Tests/LaunchdotCoreTests/Support/Eventually.swift`:

```swift
import XCTest

final class LockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) {
        stored = value
    }

    var value: Value {
        lock.withLock { stored }
    }

    func mutate(_ change: (inout Value) -> Void) {
        lock.withLock { change(&stored) }
    }
}

func eventually(
    timeout: Duration = .seconds(5),
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () async -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while await !condition() {
        if ContinuousClock.now >= deadline {
            XCTFail("Condition not met within \(timeout)", file: file, line: line)
            return
        }
        try await Task.sleep(for: .milliseconds(10))
    }
}
```

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/ChildProcessTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ChildProcessTests: XCTestCase {
    private func shell(_ script: String) -> ChildProcess {
        ChildProcess(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", script],
            workingDirectory: FileManager.default.temporaryDirectory,
            environment: ProcessInfo.processInfo.environment
        )
    }

    func testCapturesStdoutAndStderrThenExitStatus() async throws {
        let output = LockedValue(Data())
        let exitStatus = LockedValue<Int32?>(nil)
        let child = shell("echo one; echo two 1>&2; exit 3")
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { status in exitStatus.mutate { $0 = status } }
        )
        try await eventually { exitStatus.value != nil }
        XCTAssertEqual(exitStatus.value, 3)
        let text = String(decoding: output.value, as: UTF8.self)
        XCTAssertTrue(text.contains("one\n"))
        XCTAssertTrue(text.contains("two\n"))
    }

    func testOutputArrivesBeforeExit() async throws {
        let events = LockedValue<[String]>([])
        let child = shell("printf 'last line'")
        try child.start(
            onOutput: { _ in events.mutate { $0.append("output") } },
            onExit: { _ in events.mutate { $0.append("exit") } }
        )
        try await eventually { events.value.contains("exit") }
        XCTAssertEqual(events.value.last, "exit")
        XCTAssertEqual(events.value.first, "output")
    }

    func testWritesToStdin() async throws {
        let output = LockedValue(Data())
        let exitStatus = LockedValue<Int32?>(nil)
        let child = shell("read line; echo \"got $line\"")
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { status in exitStatus.mutate { $0 = status } }
        )
        try child.write("hello\n")
        try await eventually { exitStatus.value != nil }
        XCTAssertEqual(String(decoding: output.value, as: UTF8.self), "got hello\n")
    }

    func testTerminateWaitsForVoluntaryExitWithinGrace() async throws {
        let exitStatus = LockedValue<Int32?>(nil)
        let child = shell("sleep 0.2; exit 0")
        try child.start(onOutput: { _ in }, onExit: { status in exitStatus.mutate { $0 = status } })
        await child.terminate(grace: .seconds(2))
        try await eventually { exitStatus.value != nil }
        XCTAssertEqual(exitStatus.value, 0)
    }

    func testTerminateEscalatesToKillWhenTermIsIgnored() async throws {
        let exited = LockedValue(false)
        let child = shell("trap '' TERM; sleep 30")
        try child.start(onOutput: { _ in }, onExit: { _ in exited.mutate { $0 = true } })
        try await Task.sleep(for: .milliseconds(200))
        let start = ContinuousClock.now
        await child.terminate(grace: .zero)
        try await eventually { exited.value }
        XCTAssertLessThan(start.duration(to: .now), .seconds(5))
        XCTAssertFalse(child.isRunning)
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter ChildProcessTests`
Expected: build failure, `cannot find 'ChildProcess' in scope`.

- [ ] **Step 4: Implement**

`Sources/LaunchdotCore/Process/ChildProcess.swift`:

```swift
import Foundation

public final class ChildProcess: @unchecked Sendable {
    private static let ignoreBrokenPipe: Void = {
        _ = signal(SIGPIPE, SIG_IGN)
    }()

    private static let eofWaitAfterExit: DispatchTimeInterval = .seconds(1)
    private static let termToKillDelay: Duration = .seconds(2)
    private static let exitPollInterval: Duration = .milliseconds(25)

    private let process = Process()
    private let inputPipe = Pipe()
    private let outputPipe = Pipe()
    private let writeLock = NSLock()

    public init(executable: URL, arguments: [String], workingDirectory: URL, environment: [String: String]) {
        _ = Self.ignoreBrokenPipe
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        process.environment = environment
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = outputPipe
    }

    public var processIdentifier: Int32 { process.processIdentifier }

    public var isRunning: Bool { process.isRunning }

    public func start(
        onOutput: @escaping @Sendable (Data) -> Void,
        onExit: @escaping @Sendable (Int32) -> Void
    ) throws {
        let reachedEndOfOutput = DispatchSemaphore(value: 0)
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                reachedEndOfOutput.signal()
            } else {
                onOutput(data)
            }
        }
        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            DispatchQueue.global(qos: .utility).async {
                _ = reachedEndOfOutput.wait(timeout: .now() + Self.eofWaitAfterExit)
                onExit(status)
            }
        }
        try process.run()
    }

    public func write(_ text: String) throws {
        try writeLock.withLock {
            try inputPipe.fileHandleForWriting.write(contentsOf: Data(text.utf8))
        }
    }

    public func terminate(grace: Duration) async {
        if await waitForExit(upTo: grace) { return }
        process.terminate()
        if await waitForExit(upTo: Self.termToKillDelay) { return }
        kill(process.processIdentifier, SIGKILL)
        _ = await waitForExit(upTo: .seconds(1))
    }

    private func waitForExit(upTo timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while process.isRunning {
            if ContinuousClock.now >= deadline { return false }
            try? await Task.sleep(for: Self.exitPollInterval)
        }
        return true
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter ChildProcessTests`
Expected: `Executed 5 tests, with 0 failures` (the escalation test takes about 2 s).

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Process/ChildProcess.swift Tests/LaunchdotCoreTests/Support/Eventually.swift Tests/LaunchdotCoreTests/ChildProcessTests.swift
git commit -m "feat(core): add child process with output draining and stop escalation"
```

---

### Task 8: Provider protocols, FlutterRunHandle and FlutterProvider

`FlutterRunHandle` is tested end to end against a fake `flutter` script that speaks the real protocol, so the parser, request encoding, process I/O and actor logic are exercised together. `AsyncStream` supports a single iterator, so each test keeps one iterator for the whole run.

**Files:**
- Create: `Sources/LaunchdotCore/Providers/Provider.swift`
- Create: `Sources/LaunchdotCore/Flutter/FlutterRunHandle.swift`
- Create: `Sources/LaunchdotCore/Flutter/FlutterProvider.swift`
- Create: `Tests/LaunchdotCoreTests/Fixtures/fake-flutter.sh`
- Delete: `Tests/LaunchdotCoreTests/Fixtures/.gitkeep`
- Test: `Tests/LaunchdotCoreTests/FlutterRunHandleTests.swift`

- [ ] **Step 1: Write the fake flutter fixture**

`Tests/LaunchdotCoreTests/Fixtures/fake-flutter.sh` (invoked as `/bin/bash fake-flutter.sh run --machine -d <device>`; `FAKE_FLUTTER_FAIL=1` simulates a build failure):

```bash
#!/bin/bash
device="$4"
echo "Launching lib/main.dart on ${device} in debug mode..."
echo '[{"event":"daemon.connected","params":{"version":"0.6.1","pid":1}}]'
echo '[{"event":"app.start","params":{"appId":"app-1","deviceId":"'"${device}"'","directory":"/tmp/demo","supportsRestart":true,"launchMode":"run","mode":"debug"}}]'
echo '[{"event":"app.progress","params":{"appId":"app-1","id":"1","progressId":null,"message":"Running Xcode build...","finished":false}}]'
if [ "${FAKE_FLUTTER_FAIL}" = "1" ]; then
  echo '[{"event":"daemon.logMessage","params":{"level":"error","message":"Error (Xcode): Build failed"}}]'
  exit 1
fi
echo '[{"event":"app.progress","params":{"appId":"app-1","id":"1","progressId":null,"message":"Xcode build done.","finished":true}}]'
echo '[{"event":"app.started","params":{"appId":"app-1"}}]'
while IFS= read -r line; do
  request_id=$(printf '%s' "$line" | sed -E 's/.*"id":([0-9]+).*/\1/')
  case "$line" in
    *'"app.restart"'*)
      echo '[{"event":"app.progress","params":{"appId":"app-1","id":"2","progressId":"hot.reload","message":"Performing hot reload...","finished":false}}]'
      echo 'Reloaded 1 of 812 libraries in 312ms.'
      echo '[{"id":'"${request_id}"',"result":{"code":0,"message":""}}]'
      ;;
    *'"app.stop"'*)
      echo '[{"id":'"${request_id}"',"result":true}]'
      echo '[{"event":"app.stop","params":{"appId":"app-1"}}]'
      exit 0
      ;;
  esac
done
```

Remove the placeholder: `git rm Tests/LaunchdotCoreTests/Fixtures/.gitkeep`.

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/FlutterRunHandleTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class FlutterRunHandleTests: XCTestCase {
    private let device = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let project = Project(name: "demo", root: FileManager.default.temporaryDirectory)

    private func provider(extraEnvironment: [String: String] = [:]) throws -> FlutterProvider {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter", withExtension: "sh", subdirectory: "Fixtures"))
        let environment = ProcessInfo.processInfo.environment.merging(extraEnvironment) { _, new in new }
        return FlutterProvider(environment: environment, invocation: ["/bin/bash", script.path])
    }

    private func collect(_ iterator: inout AsyncStream<RunEvent>.Iterator, until stop: (RunEvent) -> Bool) async -> [RunEvent] {
        var collected: [RunEvent] = []
        while let event = await iterator.next() {
            collected.append(event)
            if stop(event) { break }
        }
        return collected
    }

    func testRunReloadAndStop() async throws {
        let handle = try await provider().run(project: project, target: Target(name: "default"), device: device)
        var events = handle.events.makeAsyncIterator()

        let startup = await collect(&events) { if case .started = $0 { return true } else { return false } }
        XCTAssertTrue(startup.contains(.log("Launching lib/main.dart on sim-1 in debug mode...")))
        XCTAssertTrue(startup.contains(.progress("Running Xcode build...")))
        XCTAssertFalse(startup.contains(.progress("Xcode build done.")))
        XCTAssertEqual(startup.last, .started(url: nil))

        let duration = try await handle.hotReload()
        XCTAssertGreaterThan(duration, .zero)

        let restart = try await handle.hotRestart()
        XCTAssertGreaterThan(restart, .zero)

        await handle.stop()
        let shutdown = await collect(&events) { _ in false }
        XCTAssertTrue(shutdown.contains(.log("Reloaded 1 of 812 libraries in 312ms.")))
        XCTAssertTrue(shutdown.contains { if case .reloaded = $0 { return true } else { return false } })
        XCTAssertFalse(shutdown.contains { if case .failed = $0 { return true } else { return false } })
        XCTAssertEqual(shutdown.last, .exited(0))
    }

    func testBuildFailureReportsFailedThenExited() async throws {
        let handle = try await provider(extraEnvironment: ["FAKE_FLUTTER_FAIL": "1"]).run(project: project, target: Target(name: "default"), device: device)
        var iterator = handle.events.makeAsyncIterator()
        let events = await collect(&iterator) { _ in false }
        XCTAssertTrue(events.contains(.log("Error (Xcode): Build failed")))
        XCTAssertTrue(events.contains(.failed("flutter run exited with code 1")))
        XCTAssertEqual(events.last, .exited(1))
    }

    func testReloadBeforeStartThrows() async throws {
        let handle = try await provider(extraEnvironment: ["FAKE_FLUTTER_FAIL": "1"]).run(project: project, target: Target(name: "default"), device: device)
        var iterator = handle.events.makeAsyncIterator()
        _ = await collect(&iterator) { _ in false }
        do {
            _ = try await handle.hotReload()
            XCTFail("Expected hotReload to throw")
        } catch let error as FlutterRunError {
            XCTAssertEqual(error, .notRunning)
        }
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter FlutterRunHandleTests`
Expected: build failure, `cannot find 'FlutterProvider' in scope`.

- [ ] **Step 4: Write the provider protocols**

`Sources/LaunchdotCore/Providers/Provider.swift`:

```swift
public protocol RunHandle: AnyObject, Sendable {
    var events: AsyncStream<RunEvent> { get }
    func hotReload() async throws -> Duration
    func hotRestart() async throws -> Duration
    func stop() async
}

public protocol Provider: Sendable {
    var kind: ProviderKind { get }
    func run(project: Project, target: Target, device: Device) async throws -> any RunHandle
}
```

`Provider` stays exactly this shape in every later plan. Project detection is a separate protocol, `ProjectDetector` (Plan 02), which `FlutterProvider` and `CommandProvider` also adopt; device lists come from `DeviceCatalog` (Plan 03), and `CommandProvider` exposes `devices()` / `listDevices(in:)` as plain methods (Plan 09).

- [ ] **Step 5: Write FlutterRunHandle**

`Sources/LaunchdotCore/Flutter/FlutterRunHandle.swift`:

```swift
import Foundation

public enum FlutterRunError: Error, Equatable {
    case notRunning
    case requestFailed(String)
    case processExited
}

public actor FlutterRunHandle: RunHandle {
    private enum ProcessOutput: Sendable {
        case data(Data)
        case exit(Int32)
    }

    private static let gracefulStopTimeout: Duration = .seconds(5)

    public nonisolated let events: AsyncStream<RunEvent>
    private let eventContinuation: AsyncStream<RunEvent>.Continuation
    private let process: ChildProcess
    private var splitter = LineSplitter()
    private var appId: String?
    private var webURL: URL?
    private var nextRequestId = 1
    private var pendingRequests: [Int: CheckedContinuation<Void, Error>] = [:]
    private var hasExited = false
    private var stopRequested = false
    private var failureReported = false

    public init(process: ChildProcess) {
        self.process = process
        let (stream, continuation) = AsyncStream.makeStream(of: RunEvent.self, bufferingPolicy: .unbounded)
        events = stream
        eventContinuation = continuation
    }

    public func start() throws {
        let (output, outputContinuation) = AsyncStream.makeStream(of: ProcessOutput.self, bufferingPolicy: .unbounded)
        try process.start(
            onOutput: { data in outputContinuation.yield(.data(data)) },
            onExit: { status in
                outputContinuation.yield(.exit(status))
                outputContinuation.finish()
            }
        )
        Task {
            for await chunk in output {
                self.consume(chunk)
            }
        }
    }

    public func hotReload() async throws -> Duration {
        try await restart(fullRestart: false)
    }

    public func hotRestart() async throws -> Duration {
        try await restart(fullRestart: true)
    }

    public func stop() async {
        stopRequested = true
        guard !hasExited else { return }
        if let appId {
            let request = MachineRequest.stop(appId: appId, id: takeRequestId())
            try? process.write(try request.encodedLine())
            await process.terminate(grace: Self.gracefulStopTimeout)
        } else {
            await process.terminate(grace: .zero)
        }
    }

    private func restart(fullRestart: Bool) async throws -> Duration {
        guard let appId, !hasExited else { throw FlutterRunError.notRunning }
        let startedAt = ContinuousClock.now
        try await send(.restart(appId: appId, fullRestart: fullRestart, id: takeRequestId()))
        let duration = startedAt.duration(to: .now)
        eventContinuation.yield(.reloaded(duration))
        return duration
    }

    private func send(_ request: MachineRequest) async throws {
        let line = try request.encodedLine()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pendingRequests[request.id] = continuation
            do {
                try process.write(line)
            } catch {
                pendingRequests.removeValue(forKey: request.id)
                continuation.resume(throwing: error)
            }
        }
    }

    private func takeRequestId() -> Int {
        defer { nextRequestId += 1 }
        return nextRequestId
    }

    private func consume(_ output: ProcessOutput) {
        switch output {
        case .data(let data):
            splitter.append(data).forEach(handle(line:))
        case .exit(let status):
            splitter.flush().forEach(handle(line:))
            finish(status: status)
        }
    }

    private func handle(line: String) {
        guard let message = MachineParser.parse(line) else {
            eventContinuation.yield(.log(line))
            return
        }
        switch message {
        case .appStart(let id):
            appId = id
        case .appStarted:
            eventContinuation.yield(.started(url: webURL))
        case .appProgress(let text, let finished):
            if !finished {
                eventContinuation.yield(.progress(text))
            }
        case .webLaunchURL(let url):
            webURL = url
        case .appLog(let text), .daemonLog(let text):
            eventContinuation.yield(.log(text))
        case .appStop(_, let error):
            if let error {
                reportFailure(error)
            }
        case .response(let id, let error):
            resolveRequest(id: id, error: error)
        case .other:
            break
        }
    }

    private func resolveRequest(id: Int, error: String?) {
        guard let continuation = pendingRequests.removeValue(forKey: id) else { return }
        if let error {
            continuation.resume(throwing: FlutterRunError.requestFailed(error))
        } else {
            continuation.resume()
        }
    }

    private func reportFailure(_ summary: String) {
        failureReported = true
        eventContinuation.yield(.failed(summary))
    }

    private func finish(status: Int32) {
        hasExited = true
        for continuation in pendingRequests.values {
            continuation.resume(throwing: FlutterRunError.processExited)
        }
        pendingRequests.removeAll()
        if status != 0 && !stopRequested && !failureReported {
            reportFailure("flutter run exited with code \(status)")
        }
        eventContinuation.yield(.exited(status))
        eventContinuation.finish()
    }
}
```

- [ ] **Step 6: Write FlutterProvider**

`Sources/LaunchdotCore/Flutter/FlutterProvider.swift`:

```swift
import Foundation

public struct FlutterProvider: Provider {
    private static let launcher = URL(fileURLWithPath: "/usr/bin/env")

    public let kind: ProviderKind = .flutter
    private let environment: [String: String]
    private let invocation: [String]?

    public init(environment: [String: String], invocation: [String]? = nil) {
        self.environment = environment
        self.invocation = invocation
    }

    public func run(project: Project, target: Target, device: Device) async throws -> any RunHandle {
        let command = FlutterCommandBuilder.run(project: project, target: target, device: device, invocation: invocation)
        let process = ChildProcess(
            executable: Self.launcher,
            arguments: command.arguments,
            workingDirectory: command.workingDirectory,
            environment: environment
        )
        let handle = FlutterRunHandle(process: process)
        try await handle.start()
        return handle
    }
}
```

- [ ] **Step 7: Run the test to verify it passes**

Run: `swift test --filter FlutterRunHandleTests`
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 8: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 9: Commit**

```bash
git add Sources/LaunchdotCore/Providers Sources/LaunchdotCore/Flutter/FlutterRunHandle.swift Sources/LaunchdotCore/Flutter/FlutterProvider.swift Tests/LaunchdotCoreTests/Fixtures Tests/LaunchdotCoreTests/FlutterRunHandleTests.swift
git commit -m "feat(flutter): run, reload, restart and stop through flutter run --machine"
```

---

### Task 9: Sessions — RunSession, SessionLog, SessionStore

Spec §4.1 status machine (`starting → building → running ⇄ reloading → stopped | failed`), §5 (one session per project/target/device tuple; rerunning the tuple replaces it), §11.4 (log observed separately from status), §11.5 (bounded in-memory log of 5,000 lines).

**Files:**
- Create: `Sources/LaunchdotCore/Sessions/SessionLog.swift`
- Create: `Sources/LaunchdotCore/Sessions/RunSession.swift`
- Create: `Sources/LaunchdotCore/Sessions/SessionStore.swift`
- Create: `Tests/LaunchdotCoreTests/Support/Fakes.swift`
- Test: `Tests/LaunchdotCoreTests/SessionStoreTests.swift`

- [ ] **Step 1: Write the fakes**

`Tests/LaunchdotCoreTests/Support/Fakes.swift`:

```swift
import Foundation
@testable import LaunchdotCore

final class FakeRunHandle: RunHandle, @unchecked Sendable {
    let events: AsyncStream<RunEvent>
    private let continuation: AsyncStream<RunEvent>.Continuation
    let reloadDuration: Duration
    let stopCount = LockedValue(0)
    let reloadCount = LockedValue(0)

    init(reloadDuration: Duration = .milliseconds(120)) {
        let (stream, continuation) = AsyncStream.makeStream(of: RunEvent.self, bufferingPolicy: .unbounded)
        events = stream
        self.continuation = continuation
        self.reloadDuration = reloadDuration
    }

    func emit(_ event: RunEvent) {
        continuation.yield(event)
    }

    func hotReload() async throws -> Duration {
        reloadCount.mutate { $0 += 1 }
        continuation.yield(.reloaded(reloadDuration))
        return reloadDuration
    }

    func hotRestart() async throws -> Duration {
        continuation.yield(.reloaded(reloadDuration))
        return reloadDuration
    }

    func stop() async {
        stopCount.mutate { $0 += 1 }
        continuation.yield(.exited(0))
        continuation.finish()
    }
}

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

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/SessionStoreTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
final class SessionStoreTests: XCTestCase {
    private let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
    private let dev = Target(name: "dev", flavor: "dev")
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let chrome = Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser)

    func testStatusFollowsRunEvents() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        XCTAssertEqual(session.status, .starting)

        handle.emit(.progress("Running Xcode build..."))
        try await eventually { await MainActor.run { session.status == .building } }

        handle.emit(.log("flutter: hello"))
        try await eventually { await MainActor.run { session.log.lines.elements.contains("flutter: hello") } }

        let url = URL(string: "http://localhost:8080")!
        handle.emit(.started(url: url))
        try await eventually { await MainActor.run { session.status == .running } }
        XCTAssertEqual(session.webURL, url)

        try await store.reload(session)
        try await eventually { await MainActor.run { session.lastReload == .milliseconds(120) } }
        XCTAssertEqual(session.status, .running)

        handle.emit(.failed("Device disconnected"))
        handle.emit(.exited(1))
        try await eventually { await MainActor.run { session.status == .failed } }
        XCTAssertEqual(session.failureSummary, "Device disconnected")
    }

    func testProgressDuringReloadKeepsReloadingStatus() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { session.status == .running } }
        session.apply(.progress("Performing hot reload..."))
        XCTAssertEqual(session.status, .running)
    }

    func testStopMarksSessionStoppedAndKeepsIt() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        await store.stop(session)
        try await eventually { await MainActor.run { session.status == .stopped } }
        XCTAssertEqual(store.sessions.count, 1)
        store.dismiss(session)
        XCTAssertTrue(store.sessions.isEmpty)
    }

    func testRunningSameTupleReplacesSession() async throws {
        let first = FakeRunHandle()
        let second = FakeRunHandle()
        let provider = FakeProvider(handles: [first, second])
        let store = SessionStore()
        let original = try await store.start(project: project, target: dev, device: iPhone, provider: provider)
        let replacement = try await store.start(project: project, target: dev, device: iPhone, provider: provider)
        XCTAssertEqual(first.stopCount.value, 1)
        XCTAssertEqual(store.sessions.count, 1)
        XCTAssertTrue(store.sessions.first === replacement)
        XCTAssertFalse(store.sessions.contains { $0 === original })
    }

    func testDifferentDevicesRunInParallel() async throws {
        let provider = FakeProvider(handles: [FakeRunHandle(), FakeRunHandle()])
        let store = SessionStore()
        _ = try await store.start(project: project, target: dev, device: iPhone, provider: provider)
        _ = try await store.start(project: project, target: dev, device: chrome, provider: provider)
        XCTAssertEqual(store.sessions.count, 2)
    }

    func testLogIsBounded() async throws {
        let handle = FakeRunHandle()
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        for index in 0..<(SessionLog.capacity + 10) {
            session.apply(.log("line \(index)"))
        }
        XCTAssertEqual(session.log.lines.count, SessionLog.capacity)
        XCTAssertEqual(session.log.lines.elements.first, "line 10")
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter SessionStoreTests`
Expected: build failure, `cannot find 'SessionStore' in scope`.

- [ ] **Step 4: Implement SessionLog**

`Sources/LaunchdotCore/Sessions/SessionLog.swift`:

```swift
import Observation

@MainActor
@Observable
public final class SessionLog {
    public static let capacity = 5_000

    public private(set) var lines = RingBuffer<String>(capacity: SessionLog.capacity)

    public init() {}

    func append(_ line: String) {
        lines.append(line)
    }
}
```

- [ ] **Step 5: Implement RunSession**

`Sources/LaunchdotCore/Sessions/RunSession.swift`:

```swift
import Foundation
import Observation

@MainActor
@Observable
public final class RunSession: Identifiable {
    public let id = UUID()
    public let project: Project
    public let target: Target
    public let device: Device
    public let startedAt = Date()
    public private(set) var status: RunStatus = .starting
    public private(set) var webURL: URL?
    public private(set) var lastReload: Duration?
    public private(set) var failureSummary: String?
    @ObservationIgnored public let log = SessionLog()
    @ObservationIgnored let handle: any RunHandle

    init(project: Project, target: Target, device: Device, handle: any RunHandle) {
        self.project = project
        self.target = target
        self.device = device
        self.handle = handle
    }

    func matches(project: Project, target: Target, device: Device) -> Bool {
        self.project == project && self.target == target && self.device == device
    }

    func markReloading() {
        if status == .running {
            status = .reloading
        }
    }

    func markReloadFailed() {
        if status == .reloading {
            status = .running
        }
    }

    func apply(_ event: RunEvent) {
        switch event {
        case .log(let line):
            log.append(line)
        case .progress(let message):
            log.append(message)
            if status == .starting {
                status = .building
            }
        case .started(let url):
            webURL = url
            status = .running
        case .reloaded(let duration):
            lastReload = duration
            status = .running
        case .failed(let summary):
            failureSummary = summary
            status = .failed
        case .exited:
            if status != .failed {
                status = .stopped
            }
        }
    }
}
```

- [ ] **Step 6: Implement SessionStore**

`Sources/LaunchdotCore/Sessions/SessionStore.swift`:

```swift
import Observation

@MainActor
@Observable
public final class SessionStore {
    public private(set) var sessions: [RunSession] = []

    public init() {}

    @discardableResult
    public func start(project: Project, target: Target, device: Device, provider: any Provider) async throws -> RunSession {
        if let existing = sessions.first(where: { $0.matches(project: project, target: target, device: device) }) {
            await existing.handle.stop()
            sessions.removeAll { $0 === existing }
        }
        let handle = try await provider.run(project: project, target: target, device: device)
        let session = RunSession(project: project, target: target, device: device, handle: handle)
        sessions.append(session)
        Task { [weak session] in
            for await event in handle.events {
                session?.apply(event)
            }
        }
        return session
    }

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

    public func stop(_ session: RunSession) async {
        await session.handle.stop()
    }

    public func dismiss(_ session: RunSession) {
        sessions.removeAll { $0 === session }
    }
}
```

- [ ] **Step 7: Run the test to verify it passes**

Run: `swift test --filter SessionStoreTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 8: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 9: Commit**

```bash
git add Sources/LaunchdotCore/Sessions Tests/LaunchdotCoreTests/Support/Fakes.swift Tests/LaunchdotCoreTests/SessionStoreTests.swift
git commit -m "feat(core): track concurrent run sessions and their status"
```

---

### Task 10: Continuous integration and README

**Files:**
- Create: `.github/workflows/ci.yml`
- Modify: `README.md`

- [ ] **Step 1: Add the CI workflow**

`.github/workflows/ci.yml`:

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:

jobs:
  test:
    runs-on: macos-15
    steps:
      - uses: actions/checkout@v4
      - name: Show toolchain
        run: swift --version
      - name: Test
        run: swift test
```

- [ ] **Step 2: Add a development section to the README**

Replace the line `Status: design phase. See [the design spec](docs/specs/2026-12-01-launchdot-design.md).` in `README.md` with:

~~~markdown
Status: in development. See [the design spec](docs/specs/2026-12-01-launchdot-design.md) and [the roadmap](docs/superpowers/plans/2026-12-01-roadmap.md).

## Development

Requirements: macOS 14+, Xcode 16+ (Swift 5.10+).

```bash
swift build
swift test
```
~~~

- [ ] **Step 3: Verify locally**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 4: Commit**

```bash
git add .github/workflows/ci.yml README.md
git commit -m "ci: run swift test on macOS"
```

- [ ] **Step 5: Mark the plan done in the roadmap**

In `docs/superpowers/plans/2026-12-01-roadmap.md`, change the status of row 01 from `[written](2026-12-01-01-core-run-engine.md)` to `done`, then:

```bash
git add docs/superpowers/plans/2026-12-01-roadmap.md
git commit -m "docs: mark plan 01 as done"
```
