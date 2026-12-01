# Plan 03 — Flutter Daemon and Devices Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A `flutter daemon` JSON-RPC client, a pool that keeps one lazily started daemon per Flutter SDK and stops it after 5 idle minutes, and a main-actor `DeviceCatalog` that lists devices and emulators, enables discovery only while someone is looking, and shows a disk-cached list immediately.

**Architecture:** `FlutterDaemon` (actor) owns one `flutter daemon` child process (Plan 01's `ChildProcess` + `LineSplitter`), writes typed `[{...}]` requests on stdin, decodes typed messages from stdout and publishes `[Device]` snapshots on an `AsyncStream`. `DaemonPool` (actor) hands out started daemons by `FlutterSDK`, counts interest and schedules idle shutdown. `DeviceCatalog` (main actor, Observation) turns `DiscoveryInterest` toggles into `device.enable` / `device.disable`, merges the lists, persists them to a JSON cache and exposes a warm-up entry point for the Run button hover.

**Tech Stack:** Swift 5.10 tools, macOS 14+, Foundation, Observation, XCTest. No third-party dependencies. Builds on Plan 01 (`ChildProcess`, `LineSplitter`, `Device`, `Project`) and its test helpers (`LockedValue`, `eventually`). Uses nothing from Plan 02 except through its declared contract (not needed here: callers inject the environment closure).

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §4.3 (device discovery, emulator listing), §6 (boot via daemon emulators, cold boot), §11.6 (lazy start, discovery only when someone is looking, one daemon per SDK, idle shutdown, warm path), §9 (daemon crash restarted with backoff).

**Conventions for every task:**
- No comments in code. Names carry the meaning.
- Protocol strings live in typed enums (`DaemonMethod`, `DaemonEvent`, `FlutterPlatformType`, `FlutterDeviceCategory`), never as bare literals in a `switch`.
- JSON is decoded into typed `Decodable` structs, never `[String: Any]`. Fields that vary between Flutter versions decode tolerantly (`try?`), like Plan 01's `MachineEnvelope`.
- Commit messages: Conventional Commits, English, no co-author lines.
- Tests run with `swift test --filter <TestClass>`.

**Protocol facts this plan relies on** (flutter_tools `daemon.dart`, command `flutter daemon`):
- Every line is a one-element JSON array: `[{"event":"daemon.connected","params":{"version":"0.6.1","pid":4242}}]`. Requests are `[{"id":1,"method":"device.enable"}]`. Responses are `[{"id":1,"result":...}]`, or `[{"id":1}]` when the result is null, or `[{"id":1,"error":"...","trace":"..."}]`.
- `device.enable` / `device.disable` start and stop device polling. `device.getDevices` returns the current list. With discovery enabled the daemon emits `device.added` and `device.removed` events whose params are the full device object.
- A device object: `{"id","name","platform","emulator":bool,"category":"mobile|web|desktop","platformType":"android|ios|web|macos|linux|windows|fuchsia|custom","ephemeral","emulatorId"}`.
- `emulator.getEmulators` returns `[{"id","name","category","platformType"}]`. `emulator.launch` takes `{"emulatorId":"...","coldBoot":bool}`. The daemon has no emulator shutdown call; shutdown stays in Plan 06 (`simctl shutdown`, `adb emu kill`).
- `daemon.shutdown` makes the daemon exit.

---

## File structure

```
Sources/LaunchdotCore/
  Model/Device.swift                          MODIFIED: adds `state` (defaulted), tolerant Codable
  Sessions/RunSession.swift                   MODIFIED: tuple match uses device id, not full Device equality
  Devices/DeviceState.swift                   DeviceState, Device.settingState(_:)
  Devices/Emulator.swift                      Emulator
  Devices/DeviceSorting.swift                 deterministic ordering and id de-duplication
  Devices/DeviceCacheStore.swift              on-disk snapshot of devices + emulators
  Devices/DiscoveryInterest.swift             DiscoveryInterest
  Devices/DeviceCatalog.swift                 observable catalog, interest-driven discovery, warm-up
  Flutter/Daemon/FlutterSDK.swift             FlutterSDK, resolution from a Project
  Flutter/Daemon/FVMConfig.swift              `.fvmrc` lookup
  Flutter/Daemon/FlutterPlatformType.swift    platformType / category enums and mapping to Device types
  Flutter/Daemon/DaemonRequest.swift          typed outgoing requests
  Flutter/Daemon/DaemonMessage.swift          typed incoming messages, payloads, parser
  Flutter/Daemon/FlutterDaemon.swift          the actor driving one `flutter daemon`
  Flutter/Daemon/DaemonPool.swift             one daemon per SDK, interest counting, idle shutdown
Tests/LaunchdotCoreTests/
  DeviceModelTests.swift
  SessionStoreTests.swift                     MODIFIED: one new test
  FlutterSDKTests.swift
  DaemonRequestTests.swift
  DaemonMessageTests.swift
  FlutterDaemonTests.swift
  DaemonPoolTests.swift
  DeviceCacheStoreTests.swift
  DeviceCatalogTests.swift
  Support/FakeDaemonFixture.swift
  Fixtures/fake-daemon.sh
```

---

### Task 1: Device state, Emulator and ordering helpers

Plan 01's `Device` has no `state`. Adding `state` with a defaulted initializer parameter keeps every existing `Device(id:name:platform:kind:)` call compiling. The synthesized `Hashable` would now include `state`, which changes one Plan 01 behavior: `RunSession.matches` compared whole `Device` values, so the same simulator seen once as `.offline` (cached) and once as `.booted` would stop matching. That single call site is updated here.

**Files:**
- Modify: `Sources/LaunchdotCore/Model/Device.swift`
- Modify: `Sources/LaunchdotCore/Sessions/RunSession.swift`
- Create: `Sources/LaunchdotCore/Devices/DeviceState.swift`
- Create: `Sources/LaunchdotCore/Devices/Emulator.swift`
- Create: `Sources/LaunchdotCore/Devices/DeviceSorting.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceModelTests.swift`
- Modify (test): `Tests/LaunchdotCoreTests/SessionStoreTests.swift`

Plan 01 call sites of `Device(...)`, all unchanged thanks to the default: `FlutterCommandBuilderTests`, `FlutterRunHandleTests`, `SessionStoreTests`. The only behavioral call site is `RunSession.matches`.

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/DeviceModelTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class DeviceModelTests: XCTestCase {
    func testStateDefaultsToBooted() {
        let device = Device(id: "a", name: "A", platform: .ios, kind: .simulator)
        XCTAssertEqual(device.state, .booted)
    }

    func testDecodingWithoutStateDefaultsToBooted() throws {
        let json = #"{"id":"a","name":"A","platform":"ios","kind":"simulator"}"#
        let device = try JSONDecoder().decode(Device.self, from: Data(json.utf8))
        XCTAssertEqual(device.state, .booted)
    }

    func testRoundTripKeepsState() throws {
        let original = Device(id: "a", name: "A", platform: .android, kind: .emulator, state: .offline)
        let decoded = try JSONDecoder().decode(Device.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.state, .offline)
    }

    func testSettingStateKeepsOtherFields() {
        let device = Device(id: "a", name: "A", platform: .web, kind: .browser)
        let offline = device.settingState(.offline)
        XCTAssertEqual(offline, Device(id: "a", name: "A", platform: .web, kind: .browser, state: .offline))
    }

    func testSortingIsByNameThenId() {
        let devices = [
            Device(id: "z", name: "Pixel", platform: .android, kind: .emulator),
            Device(id: "b", name: "chrome", platform: .web, kind: .browser),
            Device(id: "a", name: "Pixel", platform: .android, kind: .emulator)
        ]
        XCTAssertEqual(DeviceSorting.sorted(devices).map(\.id), ["b", "a", "z"])
    }

    func testMergeDropsDuplicateIds() {
        let first = [Device(id: "x", name: "X", platform: .ios, kind: .simulator)]
        let second = [
            Device(id: "x", name: "X", platform: .ios, kind: .simulator),
            Device(id: "y", name: "Y", platform: .ios, kind: .simulator)
        ]
        XCTAssertEqual(DeviceSorting.merged([first, second]).map(\.id), ["x", "y"])
    }

    func testEmulatorRoundTrip() throws {
        let emulator = Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android)
        let decoded = try JSONDecoder().decode(Emulator.self, from: JSONEncoder().encode(emulator))
        XCTAssertEqual(decoded, emulator)
        XCTAssertEqual(emulator.id, "Pixel_8")
    }
}
```

Append this test inside the `SessionStoreTests` class (before its final `}`), in `Tests/LaunchdotCoreTests/SessionStoreTests.swift`:

```swift
    func testRunningSameDeviceWithDifferentStateReplacesSession() async throws {
        let first = FakeRunHandle()
        let second = FakeRunHandle()
        let provider = FakeProvider(handles: [first, second])
        let store = SessionStore()
        let offline = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator, state: .offline)
        _ = try await store.start(project: project, target: dev, device: offline, provider: provider)
        _ = try await store.start(project: project, target: dev, device: iPhone, provider: provider)
        XCTAssertEqual(first.stopCount.value, 1)
        XCTAssertEqual(store.sessions.count, 1)
    }
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter DeviceModelTests`
Expected: build failure, `extra argument 'state' in call` / `cannot find 'DeviceSorting' in scope`.

- [ ] **Step 3: Write the model changes**

`Sources/LaunchdotCore/Devices/DeviceState.swift`:

```swift
public enum DeviceState: String, Codable, Sendable {
    case booted
    case offline
    case available
}

extension Device {
    func settingState(_ state: DeviceState) -> Device {
        Device(id: id, name: name, platform: platform, kind: kind, state: state)
    }
}
```

`Sources/LaunchdotCore/Model/Device.swift` (replace the whole file):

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
    public let state: DeviceState

    public init(id: String, name: String, platform: DevicePlatform, kind: DeviceKind, state: DeviceState = .booted) {
        self.id = id
        self.name = name
        self.platform = platform
        self.kind = kind
        self.state = state
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, platform, kind, state
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        platform = try container.decode(DevicePlatform.self, forKey: .platform)
        kind = try container.decode(DeviceKind.self, forKey: .kind)
        state = try container.decodeIfPresent(DeviceState.self, forKey: .state) ?? .booted
    }
}
```

`Sources/LaunchdotCore/Devices/Emulator.swift`:

```swift
public struct Emulator: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let platform: DevicePlatform

    public init(id: String, name: String, platform: DevicePlatform) {
        self.id = id
        self.name = name
        self.platform = platform
    }
}
```

`Sources/LaunchdotCore/Devices/DeviceSorting.swift`:

```swift
enum DeviceSorting {
    static func sorted(_ devices: [Device]) -> [Device] {
        devices.sorted { lhs, rhs in
            let left = lhs.name.lowercased()
            let right = rhs.name.lowercased()
            return left == right ? lhs.id < rhs.id : left < right
        }
    }

    static func merged(_ lists: [[Device]]) -> [Device] {
        var seen = Set<String>()
        return sorted(lists.flatMap { $0 }).filter { seen.insert($0.id).inserted }
    }
}
```

In `Sources/LaunchdotCore/Sessions/RunSession.swift`, replace the body of `matches`:

```swift
    func matches(project: Project, target: Target, device: Device) -> Bool {
        self.project == project && self.target == target && self.device.id == device.id
    }
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter DeviceModelTests`
Expected: `Executed 7 tests, with 0 failures`.

Run: `swift test --filter SessionStoreTests`
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Model/Device.swift Sources/LaunchdotCore/Sessions/RunSession.swift Sources/LaunchdotCore/Devices Tests/LaunchdotCoreTests/DeviceModelTests.swift Tests/LaunchdotCoreTests/SessionStoreTests.swift
git commit -m "feat(devices): add device state, emulator model and ordering helpers"
```

---

### Task 2: FlutterSDK and fvm resolution

Spec §11.6: one daemon per Flutter SDK, and with fvm "projects pinned to the same SDK version share one daemon". The pool keys on the whole `FlutterSDK` value, so sharing is achieved by resolving equal values: non-fvm projects all resolve to `flutter` run from the home directory; fvm projects pinned to an installed version resolve to that version's executable, also run from the home directory. An fvm project whose version is not installed falls back to `fvm flutter` in the project directory (fvm resolves the version from the working directory), which is per project.

**Files:**
- Create: `Sources/LaunchdotCore/Flutter/Daemon/FlutterSDK.swift`
- Create: `Sources/LaunchdotCore/Flutter/Daemon/FVMConfig.swift`
- Test: `Tests/LaunchdotCoreTests/FlutterSDKTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/FlutterSDKTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class FlutterSDKTests: XCTestCase {
    private func makeHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-sdk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func installFlutter(version: String, in home: URL) throws -> URL {
        let bin = home.appendingPathComponent("fvm/versions/\(version)/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let executable = bin.appendingPathComponent("flutter")
        FileManager.default.createFile(atPath: executable.path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
        return executable
    }

    private func makeProject(named name: String, in home: URL, fvmrc: String?, workingDirectory: String? = nil) throws -> Project {
        let root = home.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let fvmrc {
            try Data(fvmrc.utf8).write(to: root.appendingPathComponent(".fvmrc"))
        }
        if let workingDirectory {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(workingDirectory), withIntermediateDirectories: true)
        }
        return Project(name: name, root: root, workingDirectory: workingDirectory, usesFVM: fvmrc != nil)
    }

    func testNonFVMProjectsShareOneSDK() throws {
        let home = try makeHome()
        let first = try makeProject(named: "a", in: home, fvmrc: nil)
        let second = try makeProject(named: "b", in: home, fvmrc: nil)
        XCTAssertEqual(FlutterSDK(project: first, home: home), FlutterSDK(project: second, home: home))
        XCTAssertEqual(FlutterSDK(project: first, home: home).invocation, ["flutter"])
        XCTAssertEqual(FlutterSDK(project: first, home: home).workingDirectory, home)
    }

    func testFVMProjectPinnedToInstalledVersionUsesThatExecutable() throws {
        let home = try makeHome()
        let executable = try installFlutter(version: "3.38.7", in: home)
        let project = try makeProject(named: "isa", in: home, fvmrc: #"{"flutter":"3.38.7"}"#)
        let sdk = FlutterSDK(project: project, home: home)
        XCTAssertEqual(sdk.invocation, [executable.path])
        XCTAssertEqual(sdk.workingDirectory, home)
    }

    func testTwoFVMProjectsPinnedToSameVersionShareOneSDK() throws {
        let home = try makeHome()
        _ = try installFlutter(version: "3.38.7", in: home)
        let first = try makeProject(named: "one", in: home, fvmrc: #"{"flutter":"3.38.7"}"#)
        let second = try makeProject(named: "two", in: home, fvmrc: #"{"flutter":"3.38.7"}"#)
        XCTAssertEqual(FlutterSDK(project: first, home: home), FlutterSDK(project: second, home: home))
    }

    func testFVMProjectWithoutInstalledVersionFallsBackToFvmCommand() throws {
        let home = try makeHome()
        let project = try makeProject(named: "isa", in: home, fvmrc: #"{"flutter":"9.9.9"}"#)
        let sdk = FlutterSDK(project: project, home: home)
        XCTAssertEqual(sdk.invocation, ["fvm", "flutter"])
        XCTAssertEqual(sdk.workingDirectory, project.runDirectory)
    }

    func testFvmrcIsFoundAbovePackageDirectory() throws {
        let home = try makeHome()
        let executable = try installFlutter(version: "3.38.7", in: home)
        let project = try makeProject(named: "isa", in: home, fvmrc: #"{"flutter":"3.38.7"}"#, workingDirectory: "packages/app")
        XCTAssertEqual(FlutterSDK(project: project, home: home).invocation, [executable.path])
    }

    func testVersionContainingPathSeparatorIsRejected() throws {
        let home = try makeHome()
        _ = try installFlutter(version: "3.38.7", in: home)
        let project = try makeProject(named: "evil", in: home, fvmrc: #"{"flutter":"../../../bin"}"#)
        XCTAssertEqual(FlutterSDK(project: project, home: home).invocation, ["fvm", "flutter"])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter FlutterSDKTests`
Expected: build failure, `cannot find 'FlutterSDK' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Flutter/Daemon/FVMConfig.swift`:

```swift
import Foundation

enum FVMConfig {
    private static let fileName = ".fvmrc"
    private static let filesystemRoot = "/"

    private struct File: Decodable {
        let flutter: String
    }

    static func pinnedVersion(from directory: URL, upTo root: URL) -> String? {
        var current = directory.standardizedFileURL
        let stop = root.standardizedFileURL
        while true {
            let candidate = current.appendingPathComponent(fileName)
            if let data = try? Data(contentsOf: candidate),
               let file = try? JSONDecoder().decode(File.self, from: data),
               !file.flutter.isEmpty,
               !file.flutter.contains("/") {
                return file.flutter
            }
            if current.path == stop.path || current.path == filesystemRoot {
                return nil
            }
            current = current.deletingLastPathComponent()
        }
    }
}
```

`Sources/LaunchdotCore/Flutter/Daemon/FlutterSDK.swift`:

```swift
import Foundation

public struct FlutterSDK: Hashable, Sendable {
    public let invocation: [String]
    public let workingDirectory: URL

    public init(invocation: [String], workingDirectory: URL) {
        self.invocation = invocation
        self.workingDirectory = workingDirectory
    }
}

extension FlutterSDK {
    private static let flutterInvocation = ["flutter"]
    private static let fvmInvocation = ["fvm", "flutter"]
    private static let fvmDirectoryName = "fvm"
    private static let fvmVersionsDirectoryName = "versions"
    private static let flutterExecutablePath = "bin/flutter"

    public init(project: Project, home: URL, fvmHome: URL? = nil) {
        guard project.usesFVM else {
            self.init(invocation: Self.flutterInvocation, workingDirectory: home)
            return
        }
        let versions = (fvmHome ?? home.appendingPathComponent(Self.fvmDirectoryName, isDirectory: true))
            .appendingPathComponent(Self.fvmVersionsDirectoryName, isDirectory: true)
        if let version = FVMConfig.pinnedVersion(from: project.runDirectory, upTo: project.root) {
            let executable = versions
                .appendingPathComponent(version, isDirectory: true)
                .appendingPathComponent(Self.flutterExecutablePath)
            if FileManager.default.isExecutableFile(atPath: executable.path) {
                self.init(invocation: [executable.path], workingDirectory: home)
                return
            }
        }
        self.init(invocation: Self.fvmInvocation, workingDirectory: project.runDirectory)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter FlutterSDKTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/Daemon/FlutterSDK.swift Sources/LaunchdotCore/Flutter/Daemon/FVMConfig.swift Tests/LaunchdotCoreTests/FlutterSDKTests.swift
git commit -m "feat(flutter): resolve a shareable Flutter SDK from a project and fvm pin"
```

---

### Task 3: Daemon requests (outgoing)

**Files:**
- Create: `Sources/LaunchdotCore/Flutter/Daemon/DaemonRequest.swift`
- Test: `Tests/LaunchdotCoreTests/DaemonRequestTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class DaemonRequestTests: XCTestCase {
    private struct DecodedRequest: Decodable, Equatable {
        let method: String
        let id: Int
        let params: DecodedParams?
    }

    private struct DecodedParams: Decodable, Equatable {
        let emulatorId: String?
        let coldBoot: Bool?
    }

    private func decode(_ line: String) throws -> DecodedRequest {
        XCTAssertTrue(line.hasSuffix("\n"))
        XCTAssertFalse(line.dropLast().contains("\n"))
        return try XCTUnwrap(JSONDecoder().decode([DecodedRequest].self, from: Data(line.utf8)).first)
    }

    func testEnableRequestOmitsParams() throws {
        let line = try DaemonRequest(method: .deviceEnable, params: nil, id: 1).encodedLine()
        XCTAssertEqual(try decode(line), DecodedRequest(method: "device.enable", id: 1, params: nil))
        XCTAssertFalse(line.contains("params"))
    }

    func testLaunchRequestCarriesEmulatorAndColdBoot() throws {
        let params = DaemonRequestParams(emulatorId: "Pixel_8", coldBoot: true)
        let line = try DaemonRequest(method: .emulatorLaunch, params: params, id: 4).encodedLine()
        XCTAssertEqual(
            try decode(line),
            DecodedRequest(method: "emulator.launch", id: 4, params: DecodedParams(emulatorId: "Pixel_8", coldBoot: true))
        )
    }

    func testShutdownRequest() throws {
        let line = try DaemonRequest(method: .daemonShutdown, params: nil, id: 9).encodedLine()
        XCTAssertEqual(try decode(line).method, "daemon.shutdown")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DaemonRequestTests`
Expected: build failure, `cannot find 'DaemonRequest' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Flutter/Daemon/DaemonRequest.swift`:

```swift
import Foundation

enum DaemonMethod: String, Encodable {
    case deviceEnable = "device.enable"
    case deviceDisable = "device.disable"
    case deviceGetDevices = "device.getDevices"
    case emulatorGetEmulators = "emulator.getEmulators"
    case emulatorLaunch = "emulator.launch"
    case daemonShutdown = "daemon.shutdown"
}

struct DaemonRequestParams: Encodable {
    let emulatorId: String?
    let coldBoot: Bool?
}

struct DaemonRequest: Encodable {
    let method: DaemonMethod
    let params: DaemonRequestParams?
    let id: Int

    func encodedLine() throws -> String {
        let data = try JSONEncoder().encode([self])
        return String(decoding: data, as: UTF8.self) + "\n"
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter DaemonRequestTests`
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/Daemon/DaemonRequest.swift Tests/LaunchdotCoreTests/DaemonRequestTests.swift
git commit -m "feat(flutter): encode flutter daemon requests"
```

---

### Task 4: Daemon messages (incoming) and device mapping

Maps the daemon's `platformType` / `emulator` / `category` to `DevicePlatform` / `DeviceKind`:

| `platformType` | `category` | `emulator` | Result |
|---|---|---|---|
| any | `web` (or `platformType` `web`) | any | `.web`, `.browser` |
| `android` | `mobile` | `true` | `.android`, `.emulator` |
| `ios` | `mobile` | `true` | `.ios`, `.simulator` |
| `ios` / `android` | `mobile` | `false` | physical |
| `macos` / `linux` / `windows` | `desktop` | `false` | physical |
| `fuchsia`, `custom`, unknown value | any | any | `.unknown` platform |

Responses to requests are decoded in two steps: `DaemonParser.parse` classifies the line (`.response(id:error:)`), and the caller that knows what it asked decodes the same line with `DaemonParser.decodeResult(_:from:)` into its typed payload. This avoids guessing a result's shape.

**Files:**
- Create: `Sources/LaunchdotCore/Flutter/Daemon/FlutterPlatformType.swift`
- Create: `Sources/LaunchdotCore/Flutter/Daemon/DaemonMessage.swift`
- Test: `Tests/LaunchdotCoreTests/DaemonMessageTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class DaemonMessageTests: XCTestCase {
    private enum TestFailure: Error {
        case unexpectedMessage
    }

    private let androidEmulator = #"{"id":"emulator-5554","name":"sdk gphone64 arm64","platform":"android-arm64","emulator":true,"category":"mobile","platformType":"android","ephemeral":true,"emulatorId":"Pixel_8"}"#
    private let iosSimulator = #"{"id":"sim-1","name":"iPhone 17","platform":"ios","emulator":true,"category":"mobile","platformType":"ios","ephemeral":true,"emulatorId":"apple_ios_simulator"}"#
    private let iosPhysical = #"{"id":"00008110-001","name":"Samuel's iPhone","platform":"ios","emulator":false,"category":"mobile","platformType":"ios","ephemeral":true}"#
    private let chrome = #"{"id":"chrome","name":"Chrome","platform":"web-javascript","emulator":false,"category":"web","platformType":"web","ephemeral":false}"#
    private let webServer = #"{"id":"web-server","name":"Web Server","platform":"web-javascript","emulator":false,"category":"web","platformType":"web","ephemeral":false}"#
    private let macos = #"{"id":"macos","name":"macOS","platform":"darwin","emulator":false,"category":"desktop","platformType":"macos","ephemeral":false}"#

    private func added(_ payload: String) throws -> Device {
        let line = "[{\"event\":\"device.added\",\"params\":\(payload)}]"
        let message = try XCTUnwrap(DaemonParser.parse(line))
        guard case .deviceAdded(let device) = message else { throw TestFailure.unexpectedMessage }
        return device.device
    }

    func testPlainTextIsNotProtocol() {
        XCTAssertNil(DaemonParser.parse("Downloading Material fonts..."))
    }

    func testMalformedJsonIsNotProtocol() {
        XCTAssertNil(DaemonParser.parse("[{oops"))
    }

    func testConnected() {
        let line = #"[{"event":"daemon.connected","params":{"version":"0.6.1","pid":4242}}]"#
        XCTAssertEqual(DaemonParser.parse(line), .connected)
    }

    func testAndroidEmulatorMapsToEmulator() throws {
        XCTAssertEqual(
            try added(androidEmulator),
            Device(id: "emulator-5554", name: "sdk gphone64 arm64", platform: .android, kind: .emulator, state: .booted)
        )
    }

    func testIosSimulatorMapsToSimulator() throws {
        XCTAssertEqual(
            try added(iosSimulator),
            Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator, state: .booted)
        )
    }

    func testIosDeviceMapsToPhysical() throws {
        let device = try added(iosPhysical)
        XCTAssertEqual(device.platform, .ios)
        XCTAssertEqual(device.kind, .physical)
    }

    func testChromeMapsToBrowser() throws {
        let device = try added(chrome)
        XCTAssertEqual(device.platform, .web)
        XCTAssertEqual(device.kind, .browser)
    }

    func testWebServerMapsToBrowser() throws {
        XCTAssertEqual(try added(webServer).kind, .browser)
    }

    func testMacosDesktopMapsToPhysicalMacos() throws {
        let device = try added(macos)
        XCTAssertEqual(device.platform, .macos)
        XCTAssertEqual(device.kind, .physical)
    }

    func testUnknownPlatformTypeMapsToUnknown() throws {
        let payload = #"{"id":"w","name":"Wasm","emulator":false,"category":"mobile","platformType":"wasm"}"#
        XCTAssertEqual(try added(payload).platform, .unknown)
    }

    func testOnlyIdAndNameAreRequired() throws {
        let device = try added(#"{"id":"x","name":"X"}"#)
        XCTAssertEqual(device, Device(id: "x", name: "X", platform: .unknown, kind: .physical, state: .booted))
    }

    func testDeviceRemoved() {
        let line = "[{\"event\":\"device.removed\",\"params\":\(chrome)}]"
        XCTAssertEqual(DaemonParser.parse(line), .deviceRemoved(id: "chrome"))
    }

    func testLogMessage() {
        let line = #"[{"event":"daemon.logMessage","params":{"level":"warning","message":"adb not found"}}]"#
        XCTAssertEqual(DaemonParser.parse(line), .logMessage("adb not found"))
    }

    func testSuccessfulResponseWithoutResult() {
        XCTAssertEqual(DaemonParser.parse(#"[{"id":5}]"#), .response(id: 5, error: nil))
    }

    func testErrorResponse() {
        XCTAssertEqual(
            DaemonParser.parse(#"[{"id":6,"error":"Emulator not found","trace":"#0 main"}]"#),
            .response(id: 6, error: "Emulator not found")
        )
    }

    func testUnknownEventIsOther() {
        XCTAssertEqual(DaemonParser.parse(#"[{"event":"daemon.showMessage","params":{"level":"info"}}]"#), .other(event: "daemon.showMessage"))
    }

    func testDecodeDevicesResult() throws {
        let line = "[{\"id\":2,\"result\":[\(iosSimulator),\(chrome)]}]"
        let payloads = try DaemonParser.decodeResult([DaemonDevicePayload].self, from: line)
        XCTAssertEqual(payloads.map(\.id), ["sim-1", "chrome"])
    }

    func testDecodeEmulatorsResult() throws {
        let line = #"[{"id":3,"result":[{"id":"Pixel_8","name":"Pixel 8","category":"mobile","platformType":"android"},{"id":"apple_ios_simulator","name":"iOS Simulator","category":"mobile","platformType":"ios"}]}]"#
        let emulators = try DaemonParser.decodeResult([DaemonEmulatorPayload].self, from: line).map(\.emulator)
        XCTAssertEqual(emulators, [
            Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android),
            Emulator(id: "apple_ios_simulator", name: "iOS Simulator", platform: .ios)
        ])
    }

    func testMissingResultThrowsMalformedResponse() {
        XCTAssertThrowsError(try DaemonParser.decodeResult([DaemonEmulatorPayload].self, from: #"[{"id":3}]"#)) { error in
            XCTAssertEqual(error as? FlutterDaemonError, .malformedResponse)
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DaemonMessageTests`
Expected: build failure, `cannot find 'DaemonParser' in scope`.

- [ ] **Step 3: Implement the platform enums**

`Sources/LaunchdotCore/Flutter/Daemon/FlutterPlatformType.swift`:

```swift
enum FlutterPlatformType: String, Decodable, Sendable {
    case android
    case ios
    case web
    case macos
    case linux
    case windows
    case fuchsia
    case custom

    var devicePlatform: DevicePlatform {
        switch self {
        case .android: return .android
        case .ios: return .ios
        case .web: return .web
        case .macos: return .macos
        case .linux: return .linux
        case .windows: return .windows
        case .fuchsia, .custom: return .unknown
        }
    }
}

enum FlutterDeviceCategory: String, Decodable, Sendable {
    case web
    case desktop
    case mobile
}
```

- [ ] **Step 4: Implement the messages and parser**

`Sources/LaunchdotCore/Flutter/Daemon/DaemonMessage.swift`:

```swift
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
```

`FlutterDaemonError.malformedResponse` is defined in Task 5. To keep this task compiling on its own, add the error type first: create `Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemonError.swift`:

```swift
public enum FlutterDaemonError: Error, Equatable {
    case notRunning
    case startTimedOut
    case processExited
    case requestFailed(String)
    case malformedResponse
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter DaemonMessageTests`
Expected: `Executed 20 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/Daemon Tests/LaunchdotCoreTests/DaemonMessageTests.swift
git commit -m "feat(flutter): decode flutter daemon messages and map devices"
```

---

### Task 5: Fake daemon fixture and FlutterDaemon lifecycle

`FlutterDaemon` is tested against a fake `flutter` script that speaks the real daemon protocol, like Plan 01's `fake-flutter.sh`. The fixture logs every request it receives to a file (`FAKE_DAEMON_LOG`) so tests can assert what was sent, and has modes for failure cases (`FAKE_DAEMON_MODE`).

Fake behavior on `device.getDevices`: it answers with `[iPhone 17, Chrome]`, then emits `device.added` (Pixel 8) and `device.removed` (Chrome), always in that order, so a test sees three snapshots deterministically.

This task writes the whole actor. The public discovery and emulator entry points (`enableDiscovery`, `disableDiscovery`, `emulators`, `launchEmulator`) arrive in Tasks 6 and 7, each with a failing test first. The device-event plumbing (`knownDevices`, `publishDevices`, seeding on `device.getDevices` responses, `isDiscoveryEnabled`, re-enabling discovery after a restart) is included now because the parser already produces those messages; it is dead code until Task 6 turns it on.

Details that matter:
- `getDevices` responses are applied to `knownDevices` inside response handling, in stream order, not when the caller resumes. Otherwise events that follow the response on stdout would be overwritten by a late-resuming seed.
- `generation` makes late output or exit notifications of a previous process harmless after `stop()` then `start()`.
- `devices` is created once in `init` and is never finished by `stop()`, so a restarted daemon keeps feeding the same stream. `close()` finishes it for good. An `AsyncStream` cannot be re-iterated after its consumer is cancelled, so consumers (the catalog) iterate exactly once per daemon instance.

**Files:**
- Create: `Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift`
- Create: `Tests/LaunchdotCoreTests/Fixtures/fake-daemon.sh`
- Create: `Tests/LaunchdotCoreTests/Support/FakeDaemonFixture.swift`
- Test: `Tests/LaunchdotCoreTests/FlutterDaemonTests.swift`

- [ ] **Step 1: Write the fake daemon fixture**

`Tests/LaunchdotCoreTests/Fixtures/fake-daemon.sh` (invoked as `/bin/bash fake-daemon.sh daemon`):

```bash
#!/bin/bash
log() {
  if [ -n "${FAKE_DAEMON_LOG}" ]; then
    echo "$1" >> "${FAKE_DAEMON_LOG}"
  fi
}

case "${FAKE_DAEMON_MODE}" in
  never-connect)
    log "start $*"
    exec sleep 30
    ;;
  exit-early)
    echo "Error: could not start the daemon"
    exit 3
    ;;
esac

log "start $*"
echo '[{"event":"daemon.connected","params":{"version":"0.6.1","pid":4242}}]'

IPHONE='{"id":"sim-1","name":"iPhone 17","platform":"ios","emulator":true,"category":"mobile","platformType":"ios","ephemeral":true,"emulatorId":"apple_ios_simulator"}'
CHROME='{"id":"chrome","name":"Chrome","platform":"web-javascript","emulator":false,"category":"web","platformType":"web","ephemeral":false}'
PIXEL='{"id":"emulator-5554","name":"Pixel 8","platform":"android-arm64","emulator":true,"category":"mobile","platformType":"android","ephemeral":true,"emulatorId":"Pixel_8"}'

while IFS= read -r line; do
  request_id=$(printf '%s' "$line" | sed -E 's/.*"id":([0-9]+).*/\1/')
  case "$line" in
    *'"daemon.shutdown"'*)
      log "daemon.shutdown"
      echo '[{"id":'"${request_id}"'}]'
      exit 0
      ;;
    *'"device.enable"'*)
      log "device.enable"
      echo '[{"id":'"${request_id}"'}]'
      ;;
    *'"device.disable"'*)
      log "device.disable"
      echo '[{"id":'"${request_id}"'}]'
      ;;
    *'"device.getDevices"'*)
      log "device.getDevices"
      echo '[{"id":'"${request_id}"',"result":['"${IPHONE}"','"${CHROME}"']}]'
      echo '[{"event":"device.added","params":'"${PIXEL}"'}]'
      echo '[{"event":"device.removed","params":'"${CHROME}"'}]'
      ;;
    *'"emulator.getEmulators"'*)
      log "emulator.getEmulators"
      echo '[{"id":'"${request_id}"',"result":[{"id":"Pixel_8","name":"Pixel 8","category":"mobile","platformType":"android"},{"id":"apple_ios_simulator","name":"iOS Simulator","category":"mobile","platformType":"ios"}]}]'
      ;;
    *'"emulator.launch"'*'"Broken"'*)
      log "emulator.launch ${line}"
      echo '[{"id":'"${request_id}"',"error":"Emulator not found","trace":"#0 main"}]'
      ;;
    *'"emulator.launch"'*)
      log "emulator.launch ${line}"
      echo '[{"id":'"${request_id}"'}]'
      ;;
  esac
done
```

- [ ] **Step 2: Write the test support**

`Tests/LaunchdotCoreTests/Support/FakeDaemonFixture.swift`:

```swift
import XCTest
@testable import LaunchdotCore

enum FakeDaemonMode: String {
    case normal
    case neverConnect = "never-connect"
    case exitEarly = "exit-early"
}

struct FakeDaemonFixture {
    let sdk: FlutterSDK
    let alternateSDK: FlutterSDK
    let environment: [String: String]
    let logURL: URL

    init(mode: FakeDaemonMode = .normal) throws {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-daemon", withExtension: "sh", subdirectory: "Fixtures"))
        let invocation = ["/bin/bash", script.path]
        logURL = FileManager.default.temporaryDirectory.appendingPathComponent("fake-daemon-\(UUID().uuidString).log")
        sdk = FlutterSDK(invocation: invocation, workingDirectory: FileManager.default.temporaryDirectory)
        alternateSDK = FlutterSDK(invocation: invocation, workingDirectory: URL(fileURLWithPath: "/tmp"))
        environment = ProcessInfo.processInfo.environment.merging([
            "FAKE_DAEMON_LOG": logURL.path,
            "FAKE_DAEMON_MODE": mode.rawValue
        ]) { _, new in new }
    }

    var logLines: [String] {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init)
    }
}
```

- [ ] **Step 3: Write the failing test**

`Tests/LaunchdotCoreTests/FlutterDaemonTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class FlutterDaemonTests: XCTestCase {
    func testStartWaitsForConnection() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        let running = await daemon.isRunning
        XCTAssertTrue(running)
        XCTAssertEqual(fixture.logLines, ["start daemon"])
        await daemon.stop()
    }

    func testStartIsIdempotentWhileRunning() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        try await daemon.start()
        XCTAssertEqual(fixture.logLines.filter { $0 == "start daemon" }.count, 1)
        await daemon.stop()
    }

    func testStartTimesOutWhenDaemonNeverConnects() async throws {
        let fixture = try FakeDaemonFixture(mode: .neverConnect)
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment, startTimeout: .milliseconds(300))
        do {
            try await daemon.start()
            XCTFail("Expected start to time out")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .startTimedOut)
        }
        let running = await daemon.isRunning
        XCTAssertFalse(running)
    }

    func testStartFailsWhenProcessExitsEarly() async throws {
        let fixture = try FakeDaemonFixture(mode: .exitEarly)
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        do {
            try await daemon.start()
            XCTFail("Expected start to fail")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .processExited)
        }
        let running = await daemon.isRunning
        XCTAssertFalse(running)
    }

    func testStopEndsProcessAndAllowsRestart() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        await daemon.stop()
        let stopped = await daemon.isRunning
        XCTAssertFalse(stopped)
        XCTAssertTrue(fixture.logLines.contains("daemon.shutdown"))

        try await daemon.start()
        let restarted = await daemon.isRunning
        XCTAssertTrue(restarted)
        XCTAssertEqual(fixture.logLines.filter { $0 == "start daemon" }.count, 2)
        await daemon.stop()
    }
}
```

- [ ] **Step 4: Run the test to verify it fails**

Run: `swift test --filter FlutterDaemonTests`
Expected: build failure, `cannot find 'FlutterDaemon' in scope`.

- [ ] **Step 5: Implement FlutterDaemon**

`Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift`:

```swift
import Foundation

public actor FlutterDaemon {
    private enum ProcessOutput: Sendable {
        case data(Data)
        case exit(Int32)
    }

    private struct PendingRequest {
        let method: DaemonMethod
        let continuation: CheckedContinuation<String, Error>
    }

    private static let launcher = URL(fileURLWithPath: "/usr/bin/env")
    private static let daemonArgument = "daemon"
    private static let shutdownGrace: Duration = .seconds(2)

    public nonisolated let id = UUID()
    public nonisolated let devices: AsyncStream<[Device]>
    private let devicesContinuation: AsyncStream<[Device]>.Continuation
    private let sdk: FlutterSDK
    private let environment: [String: String]
    private let startTimeout: Duration
    private var process: ChildProcess?
    private var generation = 0
    private var splitter = LineSplitter()
    private var connected = false
    private var connectWaiters: [CheckedContinuation<Void, Error>] = []
    private var startTimeoutTask: Task<Void, Never>?
    private var pending: [Int: PendingRequest] = [:]
    private var nextRequestId = 1
    private var knownDevices: [String: Device] = [:]
    public private(set) var isRunning = false
    public private(set) var isDiscoveryEnabled = false

    public init(sdk: FlutterSDK, environment: [String: String], startTimeout: Duration = .seconds(60)) {
        self.sdk = sdk
        self.environment = environment
        self.startTimeout = startTimeout
        let (stream, continuation) = AsyncStream.makeStream(of: [Device].self, bufferingPolicy: .unbounded)
        devices = stream
        devicesContinuation = continuation
    }

    public func start() async throws {
        if isRunning {
            try await waitForConnection()
            return
        }
        try spawn()
        try await waitForConnection()
        if isDiscoveryEnabled {
            try await enableAndSeed()
        }
    }

    public func stop() async {
        guard isRunning, let child = process else { return }
        let stoppingGeneration = generation
        if connected, let line = try? DaemonRequest(method: .daemonShutdown, params: nil, id: takeRequestId()).encodedLine() {
            try? child.write(line)
        }
        await child.terminate(grace: Self.shutdownGrace)
        guard generation == stoppingGeneration else { return }
        finishProcess()
    }

    public func close() async {
        await stop()
        devicesContinuation.finish()
    }

    private func spawn() throws {
        generation += 1
        let current = generation
        let child = ChildProcess(
            executable: Self.launcher,
            arguments: sdk.invocation + [Self.daemonArgument],
            workingDirectory: sdk.workingDirectory,
            environment: environment
        )
        let (output, outputContinuation) = AsyncStream.makeStream(of: ProcessOutput.self, bufferingPolicy: .unbounded)
        try child.start(
            onOutput: { data in outputContinuation.yield(.data(data)) },
            onExit: { status in
                outputContinuation.yield(.exit(status))
                outputContinuation.finish()
            }
        )
        process = child
        isRunning = true
        connected = false
        splitter = LineSplitter()
        knownDevices = [:]
        Task {
            for await chunk in output {
                consume(chunk, generation: current)
            }
        }
        startTimeoutTask = Task {
            try? await Task.sleep(for: startTimeout)
            guard !Task.isCancelled else { return }
            await expireStart(generation: current)
        }
    }

    private func consume(_ output: ProcessOutput, generation outputGeneration: Int) {
        guard outputGeneration == generation, isRunning else { return }
        switch output {
        case .data(let data):
            splitter.append(data).forEach(handle(line:))
        case .exit:
            splitter.flush().forEach(handle(line:))
            finishProcess()
        }
    }

    private func handle(line: String) {
        guard let message = DaemonParser.parse(line) else { return }
        switch message {
        case .connected:
            markConnected()
        case .deviceAdded(let payload):
            knownDevices[payload.id] = payload.device
            publishDevices()
        case .deviceRemoved(let id):
            knownDevices.removeValue(forKey: id)
            publishDevices()
        case .response(let id, let error):
            resolve(id: id, error: error, line: line)
        case .logMessage, .other:
            break
        }
    }

    private func resolve(id: Int, error: String?, line: String) {
        guard let request = pending.removeValue(forKey: id) else { return }
        if let error {
            request.continuation.resume(throwing: FlutterDaemonError.requestFailed(error))
            return
        }
        if request.method == .deviceGetDevices,
           let payloads = try? DaemonParser.decodeResult([DaemonDevicePayload].self, from: line) {
            replaceKnownDevices(with: payloads)
        }
        request.continuation.resume(returning: line)
    }

    private func replaceKnownDevices(with payloads: [DaemonDevicePayload]) {
        knownDevices = Dictionary(payloads.map { ($0.id, $0.device) }, uniquingKeysWith: { _, latest in latest })
        publishDevices()
    }

    private func publishDevices() {
        devicesContinuation.yield(DeviceSorting.sorted(Array(knownDevices.values)))
    }

    private func markConnected() {
        connected = true
        startTimeoutTask?.cancel()
        startTimeoutTask = nil
        let waiters = connectWaiters
        connectWaiters = []
        waiters.forEach { $0.resume() }
    }

    private func expireStart(generation expired: Int) async {
        guard expired == generation, isRunning, !connected else { return }
        let child = process
        let waiters = connectWaiters
        connectWaiters = []
        finishProcess()
        waiters.forEach { $0.resume(throwing: FlutterDaemonError.startTimedOut) }
        await child?.terminate(grace: .zero)
    }

    private func finishProcess() {
        guard isRunning else { return }
        isRunning = false
        connected = false
        process = nil
        startTimeoutTask?.cancel()
        startTimeoutTask = nil
        let waiters = connectWaiters
        connectWaiters = []
        waiters.forEach { $0.resume(throwing: FlutterDaemonError.processExited) }
        let requests = Array(pending.values)
        pending.removeAll()
        requests.forEach { $0.continuation.resume(throwing: FlutterDaemonError.processExited) }
    }

    private func waitForConnection() async throws {
        if connected { return }
        guard isRunning else { throw FlutterDaemonError.processExited }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connectWaiters.append(continuation)
        }
    }

    private func enableAndSeed() async throws {
        _ = try await call(.deviceEnable)
        _ = try await call(.deviceGetDevices)
    }

    private func call(_ method: DaemonMethod, params: DaemonRequestParams? = nil) async throws -> String {
        guard isRunning, connected, let child = process else { throw FlutterDaemonError.notRunning }
        let request = DaemonRequest(method: method, params: params, id: takeRequestId())
        let line = try request.encodedLine()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            pending[request.id] = PendingRequest(method: method, continuation: continuation)
            do {
                try child.write(line)
            } catch {
                pending.removeValue(forKey: request.id)
                continuation.resume(throwing: error)
            }
        }
    }

    private func takeRequestId() -> Int {
        defer { nextRequestId += 1 }
        return nextRequestId
    }
}
```

Note: `enableAndSeed()` and `call(_:params:)` are unused by public API until Tasks 6 and 7; private unused methods do not warn.

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter FlutterDaemonTests`
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift Tests/LaunchdotCoreTests/Fixtures/fake-daemon.sh Tests/LaunchdotCoreTests/Support/FakeDaemonFixture.swift Tests/LaunchdotCoreTests/FlutterDaemonTests.swift
git commit -m "feat(flutter): add flutter daemon client with lazy start and clean shutdown"
```

---

### Task 6: Device discovery on the daemon

`enableDiscovery()` sends `device.enable`, then `device.getDevices` to seed the list (the daemon may not replay devices it already knows). The intent persists across restarts: it is cleared only by `disableDiscovery()`, so a daemon restarted by the pool re-enables discovery in `start()` (already written in Task 5).

**Files:**
- Modify: `Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift`
- Test: `Tests/LaunchdotCoreTests/FlutterDaemonTests.swift`

- [ ] **Step 1: Write the failing tests**

Append inside the `FlutterDaemonTests` class (before its final `}`):

```swift
    func testEnableDiscoverySeedsThenFollowsEvents() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        var lists = daemon.devices.makeAsyncIterator()
        try await daemon.start()
        try await daemon.enableDiscovery()

        let seeded = await lists.next()
        let added = await lists.next()
        let removed = await lists.next()
        XCTAssertEqual(seeded?.map(\.id), ["chrome", "sim-1"])
        XCTAssertEqual(added?.map(\.id), ["chrome", "sim-1", "emulator-5554"])
        XCTAssertEqual(removed?.map(\.id), ["sim-1", "emulator-5554"])
        let pixel = try XCTUnwrap(added?.first { $0.id == "emulator-5554" })
        XCTAssertEqual(pixel, Device(id: "emulator-5554", name: "Pixel 8", platform: .android, kind: .emulator, state: .booted))
        let enabled = await daemon.isDiscoveryEnabled
        XCTAssertTrue(enabled)
        await daemon.stop()
    }

    func testDisableDiscoverySendsDisable() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        try await daemon.enableDiscovery()
        try await daemon.disableDiscovery()
        XCTAssertTrue(fixture.logLines.contains("device.disable"))
        let enabled = await daemon.isDiscoveryEnabled
        XCTAssertFalse(enabled)
        await daemon.stop()
    }

    func testDisableDiscoveryWhenNotRunningDoesNothing() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.disableDiscovery()
        XCTAssertEqual(fixture.logLines, [])
    }

    func testRestartReEnablesDiscovery() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        try await daemon.enableDiscovery()
        await daemon.stop()
        try await daemon.start()
        XCTAssertEqual(fixture.logLines.filter { $0 == "device.enable" }.count, 2)
        XCTAssertEqual(fixture.logLines.filter { $0 == "device.getDevices" }.count, 2)
        await daemon.stop()
    }

    func testEnableDiscoveryBeforeStartThrowsThenStartHonoursIt() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        do {
            try await daemon.enableDiscovery()
            XCTFail("Expected enableDiscovery to throw")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .notRunning)
        }
        try await daemon.start()
        XCTAssertTrue(fixture.logLines.contains("device.enable"))
        await daemon.stop()
    }
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter FlutterDaemonTests`
Expected: build failure, `value of type 'FlutterDaemon' has no member 'enableDiscovery'`.

- [ ] **Step 3: Add the discovery entry points**

In `Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift`, insert after the `close()` method:

```swift
    public func enableDiscovery() async throws {
        isDiscoveryEnabled = true
        try await enableAndSeed()
    }

    public func disableDiscovery() async throws {
        isDiscoveryEnabled = false
        guard isRunning, connected else { return }
        _ = try await call(.deviceDisable)
    }
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter FlutterDaemonTests`
Expected: `Executed 10 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift Tests/LaunchdotCoreTests/FlutterDaemonTests.swift
git commit -m "feat(flutter): enable and disable device discovery on the daemon"
```

---

### Task 7: Emulators list and launch

Spec §6: boot goes through the daemon (`emulator.launch`), with `coldBoot` for Android's cold boot. Shutdown is not offered by the daemon protocol; it stays with Plan 06.

**Files:**
- Modify: `Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift`
- Test: `Tests/LaunchdotCoreTests/FlutterDaemonTests.swift`

- [ ] **Step 1: Write the failing tests**

Append inside the `FlutterDaemonTests` class:

```swift
    func testEmulatorsAreDecoded() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        let emulators = try await daemon.emulators()
        XCTAssertEqual(emulators, [
            Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android),
            Emulator(id: "apple_ios_simulator", name: "iOS Simulator", platform: .ios)
        ])
        await daemon.stop()
    }

    func testLaunchEmulatorSendsColdBootFlag() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        try await daemon.launchEmulator(id: "Pixel_8", coldBoot: true)
        let launch = try XCTUnwrap(fixture.logLines.first { $0.hasPrefix("emulator.launch") })
        XCTAssertTrue(launch.contains(#""emulatorId":"Pixel_8""#))
        XCTAssertTrue(launch.contains(#""coldBoot":true"#))
        await daemon.stop()
    }

    func testLaunchFailureThrowsRequestFailed() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        try await daemon.start()
        do {
            try await daemon.launchEmulator(id: "Broken", coldBoot: false)
            XCTFail("Expected launchEmulator to throw")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .requestFailed("Emulator not found"))
        }
        await daemon.stop()
    }

    func testEmulatorRequestBeforeStartThrowsNotRunning() async throws {
        let fixture = try FakeDaemonFixture()
        let daemon = FlutterDaemon(sdk: fixture.sdk, environment: fixture.environment)
        do {
            _ = try await daemon.emulators()
            XCTFail("Expected emulators to throw")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .notRunning)
        }
    }
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter FlutterDaemonTests`
Expected: build failure, `value of type 'FlutterDaemon' has no member 'emulators'`.

- [ ] **Step 3: Add the emulator entry points**

In `Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift`, insert after `disableDiscovery()`:

```swift
    public func emulators() async throws -> [Emulator] {
        let line = try await call(.emulatorGetEmulators)
        return try DaemonParser.decodeResult([DaemonEmulatorPayload].self, from: line).map(\.emulator)
    }

    public func launchEmulator(id: String, coldBoot: Bool) async throws {
        _ = try await call(.emulatorLaunch, params: DaemonRequestParams(emulatorId: id, coldBoot: coldBoot))
    }
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter FlutterDaemonTests`
Expected: `Executed 14 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift Tests/LaunchdotCoreTests/FlutterDaemonTests.swift
git commit -m "feat(flutter): list and launch emulators through the daemon"
```

---

### Task 8: DaemonPool

Spec §11.6: lazy start, one daemon per SDK, shut down after 5 minutes with no client interest, and a warm path.

Semantics:
- `daemon(for:)` = acquire. It increments the SDK's interest count, cancels any pending idle shutdown, starts the daemon if it is not running (restarting a dead one) and returns it.
- `release(_:)` decrements. At zero interest an idle timer starts; when it fires the daemon is removed from the pool and `close()`d. The next `daemon(for:)` creates a fresh daemon.
- `warmUp(_:)` = acquire then release. If the daemon was stopped it starts; if nobody takes interest it expires after the idle timeout. The `environment` closure is evaluated when a daemon is created, so warming also warms Plan 02's environment cache.
- Each idle timer carries a token, so a timer that was superseded (by a later acquire or release) cannot stop a daemon.
- A daemon that exits unexpectedly while it still has interest is restarted with exponential backoff; see Task 11.

**Files:**
- Create: `Sources/LaunchdotCore/Flutter/Daemon/DaemonPool.swift`
- Test: `Tests/LaunchdotCoreTests/DaemonPoolTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class DaemonPoolTests: XCTestCase {
    private func makePool(
        environment: [String: String],
        idleTimeout: Duration,
        calls: LockedValue<Int> = LockedValue(0)
    ) -> DaemonPool {
        DaemonPool(
            environment: {
                calls.mutate { $0 += 1 }
                return environment
            },
            idleTimeout: idleTimeout
        )
    }

    func testDefaultIdleTimeoutIsFiveMinutes() {
        XCTAssertEqual(DaemonPool.defaultIdleTimeout, .seconds(300))
    }

    func testSameSDKSharesOneDaemon() async throws {
        let fixture = try FakeDaemonFixture()
        let calls = LockedValue(0)
        let pool = makePool(environment: fixture.environment, idleTimeout: .seconds(300), calls: calls)
        let first = try await pool.daemon(for: fixture.sdk)
        let second = try await pool.daemon(for: fixture.sdk)
        XCTAssertTrue(first === second)
        XCTAssertEqual(fixture.logLines.filter { $0 == "start daemon" }.count, 1)
        XCTAssertEqual(calls.value, 1)
        await pool.shutdown()
    }

    func testDifferentSDKsGetDifferentDaemons() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .seconds(300))
        let first = try await pool.daemon(for: fixture.sdk)
        let second = try await pool.daemon(for: fixture.alternateSDK)
        XCTAssertFalse(first === second)
        let count = await pool.daemonCount
        XCTAssertEqual(count, 2)
        await pool.shutdown()
    }

    func testDaemonStopsAfterIdleTimeoutWithoutInterest() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .milliseconds(300))
        let daemon = try await pool.daemon(for: fixture.sdk)
        await pool.release(fixture.sdk)
        let stillRunning = await daemon.isRunning
        XCTAssertTrue(stillRunning)
        try await eventually { await daemon.isRunning == false }
        let count = await pool.daemonCount
        XCTAssertEqual(count, 0)
    }

    func testInterestKeepsDaemonAlive() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .milliseconds(300))
        let daemon = try await pool.daemon(for: fixture.sdk)
        _ = try await pool.daemon(for: fixture.sdk)
        await pool.release(fixture.sdk)
        try await Task.sleep(for: .milliseconds(700))
        let running = await daemon.isRunning
        XCTAssertTrue(running)
        await pool.release(fixture.sdk)
        try await eventually { await daemon.isRunning == false }
    }

    func testAcquireAfterExpiryStartsFreshDaemon() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .milliseconds(300))
        let first = try await pool.daemon(for: fixture.sdk)
        await pool.release(fixture.sdk)
        try await eventually { await first.isRunning == false }

        var firstStream = first.devices.makeAsyncIterator()
        let finished = await firstStream.next()
        XCTAssertNil(finished)

        let second = try await pool.daemon(for: fixture.sdk)
        XCTAssertFalse(first === second)
        let running = await second.isRunning
        XCTAssertTrue(running)
        await pool.shutdown()
    }

    func testWarmUpStartsDaemonAndLetsItExpire() async throws {
        let fixture = try FakeDaemonFixture()
        let calls = LockedValue(0)
        let pool = makePool(environment: fixture.environment, idleTimeout: .milliseconds(300), calls: calls)
        await pool.warmUp(fixture.sdk)
        XCTAssertEqual(fixture.logLines, ["start daemon"])
        XCTAssertEqual(calls.value, 1)
        try await eventually { fixture.logLines.contains("daemon.shutdown") }
        let count = await pool.daemonCount
        XCTAssertEqual(count, 0)
    }

    func testStartFailureIsThrown() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .milliseconds(300))
        let broken = FlutterSDK(invocation: ["/nonexistent/flutter-binary"], workingDirectory: FileManager.default.temporaryDirectory)
        do {
            _ = try await pool.daemon(for: broken)
            XCTFail("Expected daemon(for:) to throw")
        } catch let error as FlutterDaemonError {
            XCTAssertEqual(error, .processExited)
        }
        try await eventually { await pool.daemonCount == 0 }
    }

    func testShutdownStopsEveryDaemon() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(environment: fixture.environment, idleTimeout: .seconds(300))
        let first = try await pool.daemon(for: fixture.sdk)
        let second = try await pool.daemon(for: fixture.alternateSDK)
        await pool.shutdown()
        let firstRunning = await first.isRunning
        let secondRunning = await second.isRunning
        let count = await pool.daemonCount
        XCTAssertFalse(firstRunning)
        XCTAssertFalse(secondRunning)
        XCTAssertEqual(count, 0)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DaemonPoolTests`
Expected: build failure, `cannot find 'DaemonPool' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Flutter/Daemon/DaemonPool.swift`:

```swift
import Foundation

public actor DaemonPool {
    public static let defaultIdleTimeout: Duration = .seconds(300)

    private struct Entry {
        let daemon: FlutterDaemon
        var interest: Int
        var idleTask: Task<Void, Never>?
        var idleToken: UUID?
    }

    private let environment: @Sendable () async -> [String: String]
    private let idleTimeout: Duration
    private var entries: [FlutterSDK: Entry] = [:]

    public init(environment: @escaping @Sendable () async -> [String: String], idleTimeout: Duration) {
        self.environment = environment
        self.idleTimeout = idleTimeout
    }

    var daemonCount: Int { entries.count }

    public func daemon(for sdk: FlutterSDK) async throws -> FlutterDaemon {
        var entry = await entryCreatingIfNeeded(for: sdk)
        entry.idleTask?.cancel()
        entry.idleTask = nil
        entry.idleToken = nil
        entry.interest += 1
        entries[sdk] = entry
        do {
            try await entry.daemon.start()
        } catch {
            dropInterest(for: sdk)
            throw error
        }
        return entry.daemon
    }

    public func release(_ sdk: FlutterSDK) async {
        dropInterest(for: sdk)
    }

    public func warmUp(_ sdk: FlutterSDK) async {
        guard (try? await daemon(for: sdk)) != nil else { return }
        dropInterest(for: sdk)
    }

    public func shutdown() async {
        let current = entries
        entries.removeAll()
        current.values.forEach { $0.idleTask?.cancel() }
        for entry in current.values {
            await entry.daemon.close()
        }
    }

    private func entryCreatingIfNeeded(for sdk: FlutterSDK) async -> Entry {
        if let existing = entries[sdk] { return existing }
        let resolved = await environment()
        if let existing = entries[sdk] { return existing }
        let created = Entry(
            daemon: FlutterDaemon(sdk: sdk, environment: resolved),
            interest: 0,
            idleTask: nil,
            idleToken: nil
        )
        entries[sdk] = created
        return created
    }

    private func dropInterest(for sdk: FlutterSDK) {
        guard var entry = entries[sdk] else { return }
        entry.interest = max(0, entry.interest - 1)
        entries[sdk] = entry
        if entry.interest == 0 {
            scheduleIdleExpiry(for: sdk)
        }
    }

    private func scheduleIdleExpiry(for sdk: FlutterSDK) {
        guard var entry = entries[sdk] else { return }
        entry.idleTask?.cancel()
        let token = UUID()
        let timeout = idleTimeout
        entry.idleToken = token
        entry.idleTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            await self?.expire(sdk, token: token)
        }
        entries[sdk] = entry
    }

    private func expire(_ sdk: FlutterSDK, token: UUID) async {
        guard let entry = entries[sdk], entry.interest == 0, entry.idleToken == token else { return }
        entries.removeValue(forKey: sdk)
        await entry.daemon.close()
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter DaemonPoolTests`
Expected: `Executed 9 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/Daemon/DaemonPool.swift Tests/LaunchdotCoreTests/DaemonPoolTests.swift
git commit -m "feat(flutter): pool one lazy daemon per SDK with idle shutdown"
```

---

### Task 9: Device cache on disk

The catalog shows the last known list immediately (spec §11.6). The snapshot is versioned so a future format change cannot crash a launch: an unreadable or mismatched file is treated as no cache.

**Files:**
- Create: `Sources/LaunchdotCore/Devices/DeviceCacheStore.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceCacheStoreTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class DeviceCacheStoreTests: XCTestCase {
    private func makeURL(file: String = "devices.json") -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("launchdot-cache-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent(file)
    }

    private let snapshot = DeviceCacheSnapshot(
        devices: [Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)],
        emulators: [Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android)]
    )

    func testRoundTrip() throws {
        let store = DeviceCacheStore(url: makeURL())
        try store.save(snapshot)
        XCTAssertEqual(store.load(), snapshot)
    }

    func testMissingFileLoadsNothing() {
        XCTAssertNil(DeviceCacheStore(url: makeURL()).load())
    }

    func testCorruptFileLoadsNothing() throws {
        let url = makeURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        XCTAssertNil(DeviceCacheStore(url: url).load())
    }

    func testOtherVersionLoadsNothing() throws {
        let url = makeURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"version":99,"devices":[],"emulators":[]}"#.utf8).write(to: url)
        XCTAssertNil(DeviceCacheStore(url: url).load())
    }

    func testSaveCreatesIntermediateDirectories() throws {
        let url = makeURL()
        try DeviceCacheStore(url: url).save(snapshot)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DeviceCacheStoreTests`
Expected: build failure, `cannot find 'DeviceCacheSnapshot' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Devices/DeviceCacheStore.swift`:

```swift
import Foundation

struct DeviceCacheSnapshot: Codable, Equatable, Sendable {
    static let currentVersion = 1

    let version: Int
    let devices: [Device]
    let emulators: [Emulator]

    init(devices: [Device], emulators: [Emulator]) {
        version = Self.currentVersion
        self.devices = devices
        self.emulators = emulators
    }
}

struct DeviceCacheStore: Sendable {
    let url: URL

    func load() -> DeviceCacheSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(DeviceCacheSnapshot.self, from: data),
              snapshot.version == DeviceCacheSnapshot.currentVersion else {
            return nil
        }
        return snapshot
    }

    func save(_ snapshot: DeviceCacheSnapshot) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(snapshot).write(to: url, options: .atomic)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter DeviceCacheStoreTests`
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Devices/DeviceCacheStore.swift Tests/LaunchdotCoreTests/DeviceCacheStoreTests.swift
git commit -m "feat(devices): persist the last known device list to disk"
```

---

### Task 10: DeviceCatalog

Behavior:
- `init` loads the cache synchronously (a few hundred bytes) and shows its devices with state `.offline` ("last known, not confirmed"). No process is started.
- `setInterest(_:active:sdk:)` records interests per SDK. A per-SDK reconcile loop makes the real state follow the wanted state: first interest for an SDK acquires the daemon from the pool, subscribes to its `devices` stream and sends `device.enable`; when the last interest for that SDK goes away it sends `device.disable` and releases the daemon to the pool (which starts the 5-minute idle timer). Toggles that arrive while a transition is in flight are picked up by the loop, so enable and disable never overlap.
- Each `FlutterDaemon` instance is iterated by exactly one consumer task for its whole life (an `AsyncStream` cannot be re-iterated once its consumer is cancelled). When the pool replaces a daemon with a new instance (after idle expiry), the catalog starts a new consumer, keyed by `FlutterDaemon.id`.
- Lists from several SDKs are merged by device id. Every change is persisted (latest snapshot wins, written off the main actor).
- `discoveryFailure` carries the last daemon start or request failure so the UI can show why the list is empty; it clears on the next success.
- `warmUp(sdk:)` is fire and forget: the Run button hover calls it; it starts the daemon (and warms the environment) without taking interest, so an unused warm daemon expires on its own.
- `launchEmulator(_:coldBoot:sdk:)` is the Plan 06 / Plan 08 entry point for booting through the daemon.

**Files:**
- Create: `Sources/LaunchdotCore/Devices/DiscoveryInterest.swift`
- Create: `Sources/LaunchdotCore/Devices/DeviceCatalog.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceCatalogTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
final class DeviceCatalogTests: XCTestCase {
    private func makeCacheURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-devices-\(UUID().uuidString).json")
    }

    private func makePool(_ environment: [String: String], idleTimeout: Duration = DaemonPool.defaultIdleTimeout) -> DaemonPool {
        DaemonPool(environment: { environment }, idleTimeout: idleTimeout)
    }

    func testShowsCachedDevicesImmediatelyWithoutStartingDaemon() async throws {
        let fixture = try FakeDaemonFixture()
        let cacheURL = makeCacheURL()
        try DeviceCacheStore(url: cacheURL).save(DeviceCacheSnapshot(
            devices: [Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)],
            emulators: [Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android)]
        ))
        let catalog = DeviceCatalog(pool: makePool(fixture.environment), cacheURL: cacheURL)
        XCTAssertEqual(catalog.devices.map(\.id), ["sim-1"])
        XCTAssertEqual(catalog.devices.map(\.state), [.offline])
        XCTAssertEqual(catalog.emulators.map(\.id), ["Pixel_8"])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(fixture.logLines, [])
    }

    func testDiscoveryRunsOnlyWhileSomeInterestIsActive() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())

        catalog.setInterest(.panelOpen, active: true, sdk: fixture.sdk)
        catalog.setInterest(.picker, active: true, sdk: fixture.sdk)
        try await eventually { await MainActor.run { catalog.devices.map(\.id) == ["sim-1", "emulator-5554"] } }
        XCTAssertTrue(fixture.logLines.contains("device.enable"))
        XCTAssertEqual(catalog.devices.map(\.state), [.booted, .booted])

        catalog.setInterest(.panelOpen, active: false, sdk: fixture.sdk)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(fixture.logLines.contains("device.disable"))

        catalog.setInterest(.picker, active: false, sdk: fixture.sdk)
        try await eventually { fixture.logLines.contains("device.disable") }
        await pool.shutdown()
    }

    func testDevicesArePersistedToCache() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let cacheURL = makeCacheURL()
        let catalog = DeviceCatalog(pool: pool, cacheURL: cacheURL)
        catalog.setInterest(.panelOpen, active: true, sdk: fixture.sdk)
        try await eventually { DeviceCacheStore(url: cacheURL).load()?.devices.map(\.id) == ["sim-1", "emulator-5554"] }
        await pool.shutdown()
    }

    func testRefreshEmulatorsPublishesList() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let cacheURL = makeCacheURL()
        let catalog = DeviceCatalog(pool: pool, cacheURL: cacheURL)
        await catalog.refreshEmulators(sdk: fixture.sdk)
        XCTAssertEqual(catalog.emulators.map(\.id), ["Pixel_8", "apple_ios_simulator"])
        try await eventually { DeviceCacheStore(url: cacheURL).load()?.emulators.map(\.id) == ["Pixel_8", "apple_ios_simulator"] }
        await pool.shutdown()
    }

    func testLaunchEmulatorWithColdBoot() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        let pixel = Emulator(id: "Pixel_8", name: "Pixel 8", platform: .android)
        try await catalog.launchEmulator(pixel, coldBoot: true, sdk: fixture.sdk)
        let launch = try XCTUnwrap(fixture.logLines.first { $0.hasPrefix("emulator.launch") })
        XCTAssertTrue(launch.contains(#""coldBoot":true"#))
        await pool.shutdown()
    }

    func testDaemonFailureIsSurfaced() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        let broken = FlutterSDK(invocation: ["/nonexistent/flutter-binary"], workingDirectory: FileManager.default.temporaryDirectory)
        catalog.setInterest(.panelOpen, active: true, sdk: broken)
        try await eventually { await MainActor.run { catalog.discoveryFailure != nil } }
        await pool.shutdown()
    }

    func testWarmUpStartsDaemonAndIdleShutdownFollows() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment, idleTimeout: .milliseconds(300))
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        catalog.warmUp(sdk: fixture.sdk)
        try await eventually { fixture.logLines.contains("start daemon") }
        try await eventually { fixture.logLines.contains("daemon.shutdown") }
    }

    func testDevicesFromTwoSDKsAreMerged() async throws {
        let fixture = try FakeDaemonFixture()
        let pool = makePool(fixture.environment)
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        catalog.setInterest(.panelOpen, active: true, sdk: fixture.sdk)
        catalog.setInterest(.panelOpen, active: true, sdk: fixture.alternateSDK)
        try await eventually { fixture.logLines.filter { $0 == "start daemon" }.count == 2 }
        try await eventually { await MainActor.run { catalog.devices.map(\.id) == ["sim-1", "emulator-5554"] } }
        await pool.shutdown()
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DeviceCatalogTests`
Expected: build failure, `cannot find 'DeviceCatalog' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Devices/DiscoveryInterest.swift`:

```swift
public enum DiscoveryInterest: Hashable, Sendable {
    case panelOpen
    case picker
    case controlRequest
}
```

`Sources/LaunchdotCore/Devices/DeviceCatalog.swift`:

```swift
import Foundation
import Observation

@MainActor
@Observable
public final class DeviceCatalog {
    private struct DeviceConsumer {
        let daemonID: UUID
        let task: Task<Void, Never>
    }

    public private(set) var devices: [Device]
    public private(set) var emulators: [Emulator]
    public private(set) var discoveryFailure: String?

    @ObservationIgnored private let pool: DaemonPool
    @ObservationIgnored private let cacheStore: DeviceCacheStore
    @ObservationIgnored private var interests: [FlutterSDK: Set<DiscoveryInterest>] = [:]
    @ObservationIgnored private var holding: [FlutterSDK: FlutterDaemon] = [:]
    @ObservationIgnored private var consumers: [FlutterSDK: DeviceConsumer] = [:]
    @ObservationIgnored private var reconciling: Set<FlutterSDK> = []
    @ObservationIgnored private var devicesBySDK: [FlutterSDK: [Device]] = [:]
    @ObservationIgnored private var pendingSnapshot: DeviceCacheSnapshot?
    @ObservationIgnored private var isWriting = false

    public init(pool: DaemonPool, cacheURL: URL) {
        let store = DeviceCacheStore(url: cacheURL)
        let snapshot = store.load()
        self.pool = pool
        cacheStore = store
        devices = snapshot?.devices.map { $0.settingState(.offline) } ?? []
        emulators = snapshot?.emulators ?? []
    }

    public func setInterest(_ interest: DiscoveryInterest, active: Bool, sdk: FlutterSDK) {
        var current = interests[sdk] ?? []
        if active {
            current.insert(interest)
        } else {
            current.remove(interest)
        }
        interests[sdk] = current.isEmpty ? nil : current
        reconcile(sdk)
    }

    public func warmUp(sdk: FlutterSDK) {
        let pool = pool
        Task {
            await pool.warmUp(sdk)
        }
    }

    public func refreshEmulators(sdk: FlutterSDK) async {
        let daemon: FlutterDaemon
        do {
            daemon = try await pool.daemon(for: sdk)
        } catch {
            discoveryFailure = String(describing: error)
            return
        }
        do {
            emulators = try await daemon.emulators()
            discoveryFailure = nil
            persist()
        } catch {
            discoveryFailure = String(describing: error)
        }
        await pool.release(sdk)
    }

    public func launchEmulator(_ emulator: Emulator, coldBoot: Bool, sdk: FlutterSDK) async throws {
        let daemon = try await pool.daemon(for: sdk)
        do {
            try await daemon.launchEmulator(id: emulator.id, coldBoot: coldBoot)
        } catch {
            await pool.release(sdk)
            throw error
        }
        await pool.release(sdk)
    }

    private func reconcile(_ sdk: FlutterSDK) {
        guard reconciling.insert(sdk).inserted else { return }
        Task {
            await converge(sdk)
            reconciling.remove(sdk)
        }
    }

    private func converge(_ sdk: FlutterSDK) async {
        while true {
            let wanted = interests[sdk] != nil
            let held = holding[sdk] != nil
            if wanted == held { return }
            if wanted {
                guard await acquire(sdk) else { return }
            } else {
                await relinquish(sdk)
            }
        }
    }

    private func acquire(_ sdk: FlutterSDK) async -> Bool {
        do {
            let daemon = try await pool.daemon(for: sdk)
            followDevices(of: daemon, sdk: sdk)
            do {
                try await daemon.enableDiscovery()
            } catch {
                await pool.release(sdk)
                throw error
            }
            holding[sdk] = daemon
            discoveryFailure = nil
            return true
        } catch {
            discoveryFailure = String(describing: error)
            return false
        }
    }

    private func relinquish(_ sdk: FlutterSDK) async {
        guard let daemon = holding.removeValue(forKey: sdk) else { return }
        try? await daemon.disableDiscovery()
        await pool.release(sdk)
    }

    private func followDevices(of daemon: FlutterDaemon, sdk: FlutterSDK) {
        if consumers[sdk]?.daemonID == daemon.id { return }
        consumers[sdk]?.task.cancel()
        let stream = daemon.devices
        let task = Task { [weak self] in
            for await list in stream {
                guard let self else { return }
                self.apply(list, from: sdk)
            }
        }
        consumers[sdk] = DeviceConsumer(daemonID: daemon.id, task: task)
    }

    private func apply(_ list: [Device], from sdk: FlutterSDK) {
        devicesBySDK[sdk] = list
        let merged = DeviceSorting.merged(Array(devicesBySDK.values))
        guard merged != devices else { return }
        devices = merged
        persist()
    }

    private func persist() {
        pendingSnapshot = DeviceCacheSnapshot(devices: devices, emulators: emulators)
        guard !isWriting else { return }
        isWriting = true
        let store = cacheStore
        Task {
            while let snapshot = pendingSnapshot {
                pendingSnapshot = nil
                _ = await Task.detached(priority: .utility) { try? store.save(snapshot) }.value
            }
            isWriting = false
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter DeviceCatalogTests`
Expected: `Executed 8 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Devices/DiscoveryInterest.swift Sources/LaunchdotCore/Devices/DeviceCatalog.swift Tests/LaunchdotCoreTests/DeviceCatalogTests.swift
git commit -m "feat(devices): add interest-driven device catalog with disk cache and warm-up"
```

---

### Task 11: Crash recovery with exponential backoff

Spec §9: "Daemon crash: restarted with backoff". `DaemonPool` supervises every daemon it started successfully:
- A daemon whose process exits on its own (not through `stop()`/`close()`, not a failed first start) while the pool still holds interest in it is restarted. `FlutterDaemon.start()` already re-enables discovery when it was enabled (Task 5), so devices keep flowing into the same `devices` stream.
- Delays: 1 s, 2 s, 4 s, 8 s ... doubling, capped at 30 s. If the daemon ran at least 60 s since its last successful start, the next crash counts as a first failure again (backoff reset).
- After 5 consecutive failures the pool gives up: it yields the SDK on `giveUps` and stops restarting. `DeviceCatalog` consumes `giveUps`, sets `discoveryFailure` and releases its interest, so the next `setInterest(..., active: true)` starts a fresh attempt (an explicit `daemon(for:)` resets the failure count).
- A daemon with zero interest is never restarted (the next `daemon(for:)` starts it).
- The sleep between attempts is injectable through `DaemonRestartPolicy.sleep`, so tests record the delays instead of waiting for them. The fake daemon gets a `crash` mode: it kills itself 0.5 s after start, for the first `FAKE_DAEMON_CRASHES` starts (counted from the `start` lines of its own log), and is healthy afterwards.

**Files:**
- Modify: `Tests/LaunchdotCoreTests/Fixtures/fake-daemon.sh`
- Modify: `Tests/LaunchdotCoreTests/Support/FakeDaemonFixture.swift`
- Modify: `Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift`
- Replace: `Sources/LaunchdotCore/Flutter/Daemon/DaemonPool.swift`
- Modify: `Sources/LaunchdotCore/Devices/DeviceCatalog.swift`
- Test: `Tests/LaunchdotCoreTests/DaemonRecoveryTests.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceCatalogTests.swift`

- [ ] **Step 1: Extend the fake daemon and its fixture**

In `Tests/LaunchdotCoreTests/Fixtures/fake-daemon.sh`, replace these two lines (the unindented `log` followed by the `connected` echo; the `never-connect` branch has an indented `log` and is not affected):

```bash
log "start $*"
echo '[{"event":"daemon.connected","params":{"version":"0.6.1","pid":4242}}]'
```

with:

```bash
log "start $*"

if [ "${FAKE_DAEMON_MODE}" = "crash" ]; then
  starts=$(grep -c '^start' "${FAKE_DAEMON_LOG}")
  if [ "${starts}" -le "${FAKE_DAEMON_CRASHES}" ]; then
    ( sleep 0.5; kill -9 $$ ) >/dev/null 2>&1 &
  fi
fi

echo '[{"event":"daemon.connected","params":{"version":"0.6.1","pid":4242}}]'
```

Replace `Tests/LaunchdotCoreTests/Support/FakeDaemonFixture.swift` entirely:

```swift
import XCTest
@testable import LaunchdotCore

enum FakeDaemonMode: String {
    case normal
    case neverConnect = "never-connect"
    case exitEarly = "exit-early"
    case crash
}

struct FakeDaemonFixture {
    let sdk: FlutterSDK
    let alternateSDK: FlutterSDK
    let environment: [String: String]
    let logURL: URL

    init(mode: FakeDaemonMode = .normal, crashes: Int = 0) throws {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-daemon", withExtension: "sh", subdirectory: "Fixtures"))
        let invocation = ["/bin/bash", script.path]
        logURL = FileManager.default.temporaryDirectory.appendingPathComponent("fake-daemon-\(UUID().uuidString).log")
        sdk = FlutterSDK(invocation: invocation, workingDirectory: FileManager.default.temporaryDirectory)
        alternateSDK = FlutterSDK(invocation: invocation, workingDirectory: URL(fileURLWithPath: "/tmp"))
        environment = ProcessInfo.processInfo.environment.merging([
            "FAKE_DAEMON_LOG": logURL.path,
            "FAKE_DAEMON_MODE": mode.rawValue,
            "FAKE_DAEMON_CRASHES": String(crashes)
        ]) { _, new in new }
    }

    var logLines: [String] {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init)
    }

    var startCount: Int {
        logLines.filter { $0 == "start daemon" }.count
    }
}
```

- [ ] **Step 2: Write the failing tests**

`Tests/LaunchdotCoreTests/DaemonRecoveryTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class DaemonRecoveryTests: XCTestCase {
    private func makePool(
        _ fixture: FakeDaemonFixture,
        sleeps: LockedValue<[Duration]>,
        healthyUptime: Duration = .seconds(60)
    ) -> DaemonPool {
        let environment = fixture.environment
        let policy = DaemonRestartPolicy(
            healthyUptime: healthyUptime,
            sleep: { duration in sleeps.mutate { $0.append(duration) } }
        )
        return DaemonPool(environment: { environment }, idleTimeout: .seconds(300), restartPolicy: policy)
    }

    func testBackoffDoublesAndIsCapped() {
        let policy = DaemonRestartPolicy()
        XCTAssertEqual(
            (1...7).map { policy.delay(forFailure: $0) },
            [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(30), .seconds(30)]
        )
    }

    func testCrashedDaemonIsRestartedAndDiscoveryReEnabled() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 1)
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps)
        let daemon = try await pool.daemon(for: fixture.sdk)
        try await daemon.enableDiscovery()
        try await eventually { fixture.startCount == 2 }
        try await eventually { fixture.logLines.filter { $0 == "device.enable" }.count == 2 }
        let running = await daemon.isRunning
        XCTAssertTrue(running)
        XCTAssertEqual(sleeps.value, [.seconds(1)])
        await pool.shutdown()
    }

    func testGivesUpAfterFiveConsecutiveCrashes() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 100)
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps)
        var giveUps = pool.giveUps.makeAsyncIterator()
        _ = try await pool.daemon(for: fixture.sdk)
        let gaveUp = await giveUps.next()
        XCTAssertEqual(gaveUp, fixture.sdk)
        XCTAssertEqual(fixture.startCount, 5)
        XCTAssertEqual(sleeps.value, [.seconds(1), .seconds(2), .seconds(4), .seconds(8)])
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(fixture.startCount, 5)
        await pool.shutdown()
    }

    func testHealthyUptimeResetsBackoff() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 2)
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps, healthyUptime: .zero)
        let daemon = try await pool.daemon(for: fixture.sdk)
        try await eventually { fixture.startCount == 3 }
        let running = await daemon.isRunning
        XCTAssertTrue(running)
        XCTAssertEqual(sleeps.value, [.seconds(1), .seconds(1)])
        await pool.shutdown()
    }

    func testExplicitStopDoesNotTriggerRestart() async throws {
        let fixture = try FakeDaemonFixture()
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps)
        let daemon = try await pool.daemon(for: fixture.sdk)
        await daemon.stop()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(fixture.startCount, 1)
        XCTAssertEqual(sleeps.value, [])
        await pool.shutdown()
    }

    func testCrashWithoutInterestIsNotRestarted() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 1)
        let sleeps = LockedValue<[Duration]>([])
        let pool = makePool(fixture, sleeps: sleeps)
        let daemon = try await pool.daemon(for: fixture.sdk)
        await pool.release(fixture.sdk)
        try await Task.sleep(for: .milliseconds(900))
        let running = await daemon.isRunning
        XCTAssertFalse(running)
        XCTAssertEqual(fixture.startCount, 1)
        XCTAssertEqual(sleeps.value, [])
        await pool.shutdown()
    }
}
```

Append inside the `DeviceCatalogTests` class (before its final `}`):

```swift
    func testRepeatedDaemonCrashesSurfaceThroughDiscoveryFailure() async throws {
        let fixture = try FakeDaemonFixture(mode: .crash, crashes: 100)
        let environment = fixture.environment
        let pool = DaemonPool(
            environment: { environment },
            idleTimeout: .seconds(300),
            restartPolicy: DaemonRestartPolicy(sleep: { _ in })
        )
        let catalog = DeviceCatalog(pool: pool, cacheURL: makeCacheURL())
        catalog.setInterest(.panelOpen, active: true, sdk: fixture.sdk)
        try await eventually { await MainActor.run { catalog.discoveryFailure == DeviceCatalog.daemonGaveUpMessage } }
        XCTAssertEqual(fixture.startCount, 5)
        await pool.shutdown()
    }
```

- [ ] **Step 3: Run the tests to verify they fail**

Run: `swift test --filter DaemonRecoveryTests`
Expected: build failure, `cannot find 'DaemonRestartPolicy' in scope` / `extra argument 'restartPolicy' in call`.

- [ ] **Step 4: Report unexpected exits from FlutterDaemon**

In `Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift`:

1. Add stored properties next to `startTimeout`:

```swift
    private let onUnexpectedExit: (@Sendable (UUID) async -> Void)?
    private var isStopping = false
```

2. Replace the initializer with:

```swift
    public init(
        sdk: FlutterSDK,
        environment: [String: String],
        startTimeout: Duration = .seconds(60),
        onUnexpectedExit: (@Sendable (UUID) async -> Void)? = nil
    ) {
        self.sdk = sdk
        self.environment = environment
        self.startTimeout = startTimeout
        self.onUnexpectedExit = onUnexpectedExit
        let (stream, continuation) = AsyncStream.makeStream(of: [Device].self, bufferingPolicy: .unbounded)
        devices = stream
        devicesContinuation = continuation
    }
```

3. In `stop()`, add `isStopping = true` right after `let stoppingGeneration = generation`.

4. In `spawn()`, add `isStopping = false` right after `generation += 1`.

5. In `consume(_:generation:)`, replace the `.exit` case body:

```swift
        case .exit:
            splitter.flush().forEach(handle(line:))
            finishProcess(unexpected: !isStopping)
```

6. Replace the signature and the end of `finishProcess` so it reads:

```swift
    private func finishProcess(unexpected: Bool = false) {
        guard isRunning else { return }
        isRunning = false
        connected = false
        isStopping = false
        process = nil
        startTimeoutTask?.cancel()
        startTimeoutTask = nil
        let waiters = connectWaiters
        connectWaiters = []
        waiters.forEach { $0.resume(throwing: FlutterDaemonError.processExited) }
        let requests = Array(pending.values)
        pending.removeAll()
        requests.forEach { $0.continuation.resume(throwing: FlutterDaemonError.processExited) }
        if unexpected, let handler = onUnexpectedExit {
            let daemonID = id
            Task {
                await handler(daemonID)
            }
        }
    }
```

- [ ] **Step 5: Replace DaemonPool with the supervising version**

`Sources/LaunchdotCore/Flutter/Daemon/DaemonPool.swift` (replace the whole file):

```swift
import Foundation

public struct DaemonRestartPolicy: Sendable {
    public var initialDelay: Duration
    public var maxDelay: Duration
    public var healthyUptime: Duration
    public var maxConsecutiveFailures: Int
    public var sleep: @Sendable (Duration) async throws -> Void

    public init(
        initialDelay: Duration = .seconds(1),
        maxDelay: Duration = .seconds(30),
        healthyUptime: Duration = .seconds(60),
        maxConsecutiveFailures: Int = 5,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.initialDelay = initialDelay
        self.maxDelay = maxDelay
        self.healthyUptime = healthyUptime
        self.maxConsecutiveFailures = maxConsecutiveFailures
        self.sleep = sleep
    }

    func delay(forFailure failure: Int) -> Duration {
        let exponent = min(max(failure - 1, 0), 20)
        return min(maxDelay, initialDelay * (1 << exponent))
    }
}

public actor DaemonPool {
    public static let defaultIdleTimeout: Duration = .seconds(300)

    private struct Entry {
        let daemon: FlutterDaemon
        var interest = 0
        var idleTask: Task<Void, Never>?
        var idleToken: UUID?
        var supervised = false
        var gaveUp = false
        var failures = 0
        var startedAt: ContinuousClock.Instant?
        var restartTask: Task<Void, Never>?
    }

    public nonisolated let giveUps: AsyncStream<FlutterSDK>
    private let giveUpContinuation: AsyncStream<FlutterSDK>.Continuation
    private let environment: @Sendable () async -> [String: String]
    private let idleTimeout: Duration
    private let restartPolicy: DaemonRestartPolicy
    private var entries: [FlutterSDK: Entry] = [:]

    public init(
        environment: @escaping @Sendable () async -> [String: String],
        idleTimeout: Duration,
        restartPolicy: DaemonRestartPolicy = DaemonRestartPolicy()
    ) {
        self.environment = environment
        self.idleTimeout = idleTimeout
        self.restartPolicy = restartPolicy
        let (stream, continuation) = AsyncStream.makeStream(of: FlutterSDK.self, bufferingPolicy: .unbounded)
        giveUps = stream
        giveUpContinuation = continuation
    }

    var daemonCount: Int { entries.count }

    public func daemon(for sdk: FlutterSDK) async throws -> FlutterDaemon {
        var entry = await entryCreatingIfNeeded(for: sdk)
        entry.idleTask?.cancel()
        entry.idleTask = nil
        entry.idleToken = nil
        entry.interest += 1
        if entry.gaveUp {
            entry.gaveUp = false
            entry.failures = 0
        }
        entries[sdk] = entry
        do {
            try await entry.daemon.start()
        } catch {
            dropInterest(for: sdk)
            throw error
        }
        markStarted(sdk)
        return entry.daemon
    }

    public func release(_ sdk: FlutterSDK) async {
        dropInterest(for: sdk)
    }

    public func warmUp(_ sdk: FlutterSDK) async {
        guard (try? await daemon(for: sdk)) != nil else { return }
        dropInterest(for: sdk)
    }

    public func shutdown() async {
        let current = entries
        entries.removeAll()
        for entry in current.values {
            entry.idleTask?.cancel()
            entry.restartTask?.cancel()
        }
        for entry in current.values {
            await entry.daemon.close()
        }
    }

    private func entryCreatingIfNeeded(for sdk: FlutterSDK) async -> Entry {
        if let existing = entries[sdk] { return existing }
        let resolved = await environment()
        if let existing = entries[sdk] { return existing }
        let daemon = FlutterDaemon(
            sdk: sdk,
            environment: resolved,
            onUnexpectedExit: { [weak self] id in
                await self?.daemonExited(sdk, id: id)
            }
        )
        let created = Entry(daemon: daemon)
        entries[sdk] = created
        return created
    }

    private func markStarted(_ sdk: FlutterSDK) {
        guard var entry = entries[sdk] else { return }
        entry.supervised = true
        if entry.startedAt == nil {
            entry.startedAt = .now
        }
        entries[sdk] = entry
    }

    private func daemonExited(_ sdk: FlutterSDK, id: UUID) {
        guard var entry = entries[sdk],
              entry.daemon.id == id,
              entry.supervised,
              entry.interest > 0,
              entry.restartTask == nil else { return }
        let uptime = entry.startedAt.map { $0.duration(to: .now) } ?? .zero
        entry.startedAt = nil
        entry.failures = uptime >= restartPolicy.healthyUptime ? 1 : entry.failures + 1
        if entry.failures >= restartPolicy.maxConsecutiveFailures {
            entry.supervised = false
            entry.gaveUp = true
            entries[sdk] = entry
            giveUpContinuation.yield(sdk)
            return
        }
        let policy = restartPolicy
        let delay = policy.delay(forFailure: entry.failures)
        entry.restartTask = Task { [weak self] in
            try? await policy.sleep(delay)
            guard !Task.isCancelled else { return }
            await self?.restart(sdk, id: id)
        }
        entries[sdk] = entry
    }

    private func restart(_ sdk: FlutterSDK, id: UUID) async {
        guard var entry = entries[sdk], entry.daemon.id == id else { return }
        entry.restartTask = nil
        entries[sdk] = entry
        guard entry.interest > 0 else { return }
        do {
            try await entry.daemon.start()
            markStarted(sdk)
        } catch {
            daemonExited(sdk, id: id)
        }
    }

    private func dropInterest(for sdk: FlutterSDK) {
        guard var entry = entries[sdk] else { return }
        entry.interest = max(0, entry.interest - 1)
        entries[sdk] = entry
        if entry.interest == 0 {
            scheduleIdleExpiry(for: sdk)
        }
    }

    private func scheduleIdleExpiry(for sdk: FlutterSDK) {
        guard var entry = entries[sdk] else { return }
        entry.idleTask?.cancel()
        let token = UUID()
        let timeout = idleTimeout
        entry.idleToken = token
        entry.idleTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            await self?.expire(sdk, token: token)
        }
        entries[sdk] = entry
    }

    private func expire(_ sdk: FlutterSDK, token: UUID) async {
        guard let entry = entries[sdk], entry.interest == 0, entry.idleToken == token else { return }
        entries.removeValue(forKey: sdk)
        entry.restartTask?.cancel()
        await entry.daemon.close()
    }
}
```

- [ ] **Step 6: Surface the give-up in DeviceCatalog**

In `Sources/LaunchdotCore/Devices/DeviceCatalog.swift`:

1. Add inside the class, above `public private(set) var devices`:

```swift
    static let daemonGaveUpMessage = "The Flutter daemon keeps crashing. Device discovery was stopped."
```

2. At the end of `init`, after `emulators = snapshot?.emulators ?? []`, add:

```swift
        let giveUps = pool.giveUps
        Task { [weak self] in
            for await sdk in giveUps {
                guard let self else { return }
                await self.handleGiveUp(sdk)
            }
        }
```

3. Add this method next to `relinquish`:

```swift
    private func handleGiveUp(_ sdk: FlutterSDK) async {
        discoveryFailure = Self.daemonGaveUpMessage
        guard holding.removeValue(forKey: sdk) != nil else { return }
        await pool.release(sdk)
    }
```

- [ ] **Step 7: Run the tests to verify they pass**

Run: `swift test --filter DaemonRecoveryTests`
Expected: `Executed 6 tests, with 0 failures` (the give-up test takes about 3 s of real time; the backoff delays are not waited for).

Run: `swift test --filter DaemonPoolTests`
Expected: `Executed 9 tests, with 0 failures`.

Run: `swift test --filter FlutterDaemonTests`
Expected: `Executed 14 tests, with 0 failures`.

Run: `swift test --filter DeviceCatalogTests`
Expected: `Executed 9 tests, with 0 failures`.

- [ ] **Step 8: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/Daemon/FlutterDaemon.swift Sources/LaunchdotCore/Flutter/Daemon/DaemonPool.swift Sources/LaunchdotCore/Devices/DeviceCatalog.swift Tests/LaunchdotCoreTests/Fixtures/fake-daemon.sh Tests/LaunchdotCoreTests/Support/FakeDaemonFixture.swift Tests/LaunchdotCoreTests/DaemonRecoveryTests.swift Tests/LaunchdotCoreTests/DeviceCatalogTests.swift
git commit -m "feat(flutter): restart crashed daemons with exponential backoff"
```

---

### Task 12: Whole suite and roadmap

**Files:**
- Modify: `docs/superpowers/plans/2026-12-01-roadmap.md`

- [ ] **Step 1: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures. Plan 01's `FlutterRunHandleTests`, `SessionStoreTests` and the new daemon, pool, cache and catalog tests all run; no `flutter` binary is required because every daemon test uses `Fixtures/fake-daemon.sh`.

- [ ] **Step 2: Check that no daemon process leaks**

Run: `pgrep -fl fake-daemon.sh || echo "no leftover fake daemons"`
Expected: `no leftover fake daemons`.

- [ ] **Step 3: Mark the plan done in the roadmap**

In `docs/superpowers/plans/2026-12-01-roadmap.md`, change the status of row 03 from `[written](2026-12-01-03-flutter-daemon-devices.md)` to `done`, then:

```bash
git add docs/superpowers/plans/2026-12-01-roadmap.md
git commit -m "docs: mark plan 03 as done"
```

---

## Spec coverage and hand-offs

| Spec requirement | Where |
|---|---|
| §4.3 one long-lived `flutter daemon` per SDK, `device.added` / `device.removed` feed the device list | Tasks 5, 6, 8 |
| §4.3 emulators via `emulator.getEmulators` | Task 7, `DeviceCatalog.refreshEmulators` (Task 10) |
| §6 boot via daemon, cold boot | Task 7 (`coldBoot`), `DeviceCatalog.launchEmulator` (Task 10) |
| §11.6 lazy start | `DaemonPool.daemon(for:)` starts on demand; the catalog starts nothing at init |
| §11.6 discovery only while someone is looking | `DiscoveryInterest` reconcile loop (Task 10) |
| §11.6 cached list shown immediately | `DeviceCacheStore` + `DeviceCatalog.init` (Tasks 9, 10) |
| §11.6 one daemon per SDK, 5 min idle shutdown, fvm sharing | `DaemonPool` (Task 8), `FlutterSDK(project:home:)` (Task 2) |
| §11.6 warm path on Run hover | `DaemonPool.warmUp`, `DeviceCatalog.warmUp(sdk:)` |
| §9 daemon crash restarted with backoff | Task 11: `DaemonRestartPolicy` (1 s doubling, cap 30 s, reset after 60 s healthy), discovery re-enabled by `start()`, give-up after 5 failures surfaced as `DeviceCatalog.discoveryFailure` |

Not in this plan: shutting an emulator down (the daemon protocol has no call for it; Plan 06 uses `simctl shutdown` / `adb emu kill`), `xcrun simctl` and `adb` device lists (Plan 06), and pill/panel UI.

Wiring for Plan 04's composition root:

```swift
let pool = DaemonPool(environment: { await environmentStore.current() }, idleTimeout: DaemonPool.defaultIdleTimeout)
let catalog = DeviceCatalog(pool: pool, cacheURL: supportDirectory.appendingPathComponent("devices-cache.json"))
let sdk = FlutterSDK(project: project, home: FileManager.default.homeDirectoryForCurrentUser)
```

Panel open: `catalog.setInterest(.panelOpen, active: true, sdk: sdk)`; Run hover: `catalog.warmUp(sdk: sdk)`; CLI/MCP device calls: `.controlRequest`; quit: `await pool.shutdown()`.
