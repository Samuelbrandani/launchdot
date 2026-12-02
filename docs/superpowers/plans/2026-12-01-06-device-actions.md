# Plan 06 — Devices and Emulator Actions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Typed wrappers over `xcrun simctl`, `adb`, `avdmanager`/`emulator`, `devicectl` and `bundletool`, a `DeviceActionRunner` implementing the support matrix of spec §6, a Devices section in the panel (actions, create dialog, per-project history) and drag-and-drop install of `.apk`/`.aab`/`.app`/`.ipa` onto the dot.

**Architecture:** Every external tool is called through a small injectable `CommandRunner` protocol, so tests never spawn real tools; the production `ProcessCommandRunner` drains stdout/stderr concurrently and can stream stdout straight to a file (screenshots never sit in memory, spec §11.9). `SimctlClient`, `AdbClient` and `AvdManagerClient` build argument lists and decode tool output with parsers tested against recorded real outputs stored as fixtures. `DeviceActionRunner` dispatches a `DeviceAction` by device category (simulator, emulator, physical Android, physical iOS) and returns `.done` or `.file(url)`. The UI layer (`DevicesPanelModel`, `CreateDeviceModel`, `DevicesSectionView`, drop target) holds no tool logic; it copies files to the clipboard and renders state.

**Tech Stack:** Swift 5.10 tools, macOS 14+, Foundation (`Process`, `Pipe`, `JSONDecoder`, `PropertyListDecoder`), Observation, SwiftUI + AppKit (`NSPasteboard`, `NSOpenPanel`), XCTest. No third-party dependencies.

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §3.5, §6, §11.6 (device lists on demand), §11.8 (second-emulator confirmation), §11.9 (screenshots written by the tools directly).

**Depends on (as declared in `2026-12-01-interfaces.md`):** Plan 01 (`Device`, `DevicePlatform`, `DeviceKind`, `Project`, `RunSession`, test helpers `LockedValue`/`eventually`), Plan 02 (`PreferencesStore`, `PreferenceKey`), Plan 03 (`DeviceState`, `Device.state`, `DeviceCatalog`, `DaemonPool`, `FlutterSDK`, `DiscoveryInterest`), Plan 04 (`AppModel`, `PanelView`, `PanelSection`, `DotContentView`, the composition root `AppDelegate`, `AppPaths`), Plan 05 (`SessionNotifier`, `DeviceDisconnectMonitor`, the post-Plan-05 `AppDelegate`), Plan 07 (`ProcessMonitor.shouldConfirmEmulatorLaunch()`, `.emulatorLaunchConfirmation(isPresented:onConfirm:)`, `EmulatorMemoryLabel(model:avdName:)`, the `processes:` argument Plan 07 adds to `AppModel`).

**Execution order:** 01 → 02 → (03, 04, 09) → 05 → 07 → **06** → 08. Every edit this plan makes to an earlier plan's file is an exact Before/After diff against the text those plans leave behind (Plan 04 as amended by Plans 05 and 07).

**Assumptions about other plans (verify when starting; each is a one-line fix if different):**
- `Device.init(id:name:platform:kind:state:)` exists with `state` last (Plan 03 says `state` is added with a default of `.booted`).
- `PreferenceKey` has a public `init(name:defaultValue:)` (Plan 02 declares only the two properties).
- `AppModel.presentation` is the value `DotPanelController` observes; setting it to `.panel` opens the panel.
- `Package.swift` already has `LaunchdotUI` and `LaunchdotUITests` targets (Plan 04), both depending on `LaunchdotCore`.
- Plan 04 files edited here: `Sources/LaunchdotUI/AppModel.swift`, `Sources/LaunchdotUI/PanelView.swift`, `Sources/LaunchdotUI/Views/DotContentView.swift`, `Sources/App/AppPaths.swift` and the composition root `Sources/App/AppDelegate.swift`.

**Conventions for every task:**
- No comments in code. Names carry the meaning.
- Tool vocabulary lives in typed enums (`ExternalTool`, `SimulatorState`, `AdbDeviceState`, `ArtifactKind`, `DeviceMenuItem`), never bare literals in `switch`.
- JSON and plists are decoded into typed `Decodable` structs, never `[String: Any]`.
- Commit messages: Conventional Commits, English, no co-author lines.

---

## File structure

```
Sources/LaunchdotCore/DeviceActions/
  Commands/CommandRunner.swift          CommandInvocation, CommandOutput, RunningCommand, CommandRunner, CommandError
  Commands/ProcessCommandRunner.swift   Foundation Process implementation (concurrent drain, stdout-to-file)
  Commands/ExternalTool.swift           ExternalTool enum, ToolLocator (PATH, ANDROID_HOME, build-tools)
  Commands/ToolInvoker.swift            locate + run + map failures to DeviceActionError
  Commands/ShellQuoting.swift           single-quote escaping for `adb shell` arguments
  Commands/CoordinateFormatting.swift   locale-independent coordinate strings
  DeviceActionError.swift               typed errors with user-facing descriptions
  Simctl/SimctlModels.swift             Simulator, SimulatorRuntime, SimulatorDeviceType, SimulatorState
  Simctl/SimctlParser.swift             `simctl list -j` decoding
  Simctl/SimctlClient.swift             simctl commands
  Adb/AdbModels.swift                   AdbDevice, AdbDeviceState
  Adb/AdbParser.swift                   `adb devices -l`, `emu avd name`, `am start`, `install` output
  Adb/AdbClient.swift                   adb commands
  Avd/AvdModels.swift                   AvdInfo, SystemImage
  Avd/AvdParser.swift                   `avdmanager list avd`, `sdkmanager --list_installed`, `list device -c`
  Avd/AvdManagerClient.swift            list/create/delete AVDs, launch emulator
  Install/AppArtifact.swift             ArtifactKind, AppArtifact, device eligibility
  Install/AppInspector.swift            bundle id / package name of an artifact
  Install/BundletoolClient.swift        .aab to connected Android device
  Install/DevicectlClient.swift         physical iOS install and launch
  Install/InstallCoordinator.swift      install then optionally launch
  DeviceAction.swift                    DeviceAction, DeviceActionResult
  DeviceActionSupport.swift             DeviceCategory and the §6 support matrix
  DeviceMenuItem.swift                  per-device menu entries and availability
  OutputFileNamer.swift                 timestamped file names in the output folder
  RecordingRegistry.swift               in-flight screen recordings by device
  DeviceActionRunner.swift              supports / perform / launchInstalled
  DeviceToolbox.swift                   one shared runner for all clients
  DeviceInventory.swift                 DeviceSnapshot and merge into [Device]
  History/ProjectActionHistory.swift    SavedLocation, ProjectActionHistory, input parsing
  History/DeviceHistoryStore.swift      DevicePreferences, per-project history store
Sources/LaunchdotUI/Devices/
  ClipboardWriting.swift                protocol + NSPasteboard implementation
  DevicesPanelModel.swift               refresh, perform, history, drop, install state
  CreateDeviceModel.swift               create dialog state
  DevicesSectionView.swift              the panel section
  DeviceRowView.swift                   one device with its action menu, DeviceRowText, menu item to action mapping
  DevicePromptSheets.swift              deep link and location prompts
  CreateDeviceSheet.swift               create simulator / emulator dialog
  InstallChooserSheet.swift             platform-filtered device chooser
  InstallDropTarget.swift               drop modifier for the dot
  OpenPanels.swift                      NSOpenPanel wrappers (output folder, build file)
Modify (Plan 04): Sources/LaunchdotUI/AppModel.swift (Task 17), Sources/LaunchdotUI/PanelView.swift (Task 17),
                 Sources/LaunchdotUI/Views/DotContentView.swift (Task 18),
                 Sources/App/AppPaths.swift and Sources/App/AppDelegate.swift (Task 19)
Tests/LaunchdotCoreTests/DeviceActions/
  Support/ScriptedCommandRunner.swift, Support/Fixture.swift, Support/TestDevices.swift, Support/RunnerHarness.swift
  ProcessCommandRunnerTests, ToolLocatorTests, ShellQuotingTests, SimctlParserTests, SimctlClientTests,
  AdbParserTests, AdbClientTests, AvdParserTests, AvdManagerClientTests, SupportMatrixTests, DeviceMenuItemTests,
  AppArtifactTests, AppInspectorTests, OutputFileNamerTests, DeviceActionRunnerSimulatorTests,
  DeviceActionRunnerAndroidTests, DeviceActionRunnerInstallTests, DeviceInventoryTests, HistoryTests
Tests/LaunchdotCoreTests/Fixtures/DeviceActions/
  simctl-devices.json, simctl-runtimes.json, adb-devices-l.txt, adb-emu-avd-name.txt,
  am-start-success.txt, am-start-failure.txt, adb-install-failure.txt,
  avdmanager-list-avd.txt, sdkmanager-list-installed.txt, avdmanager-list-device-compact.txt, Info.plist.xml
Tests/LaunchdotUITests/Devices/
  Support/StubCommandRunner.swift, DevicesPanelModelTests.swift, CreateDeviceModelTests.swift, DeviceRowTextTests.swift
```

---

### Task 1: CommandRunner abstraction and process implementation

Spec §11.5 applies to every tool we spawn: pipes are always drained. `adb` starts its server on first use and the server inherits our pipes, so output collection ends 1 s after the process exits even when a grandchild keeps the pipe open (same rule as Plan 01's `ChildProcess`).

**Files:**
- Create: `Sources/LaunchdotCore/DeviceActions/Commands/CommandRunner.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Commands/ProcessCommandRunner.swift`
- Create: `Tests/LaunchdotCoreTests/DeviceActions/Support/ScriptedCommandRunner.swift`
- Create: `Tests/LaunchdotCoreTests/DeviceActions/Support/Fixture.swift`
- Create: `Tests/LaunchdotCoreTests/DeviceActions/Support/TestDevices.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/ProcessCommandRunnerTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/DeviceActions/ProcessCommandRunnerTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ProcessCommandRunnerTests: XCTestCase {
    private let runner = ProcessCommandRunner(environment: ProcessInfo.processInfo.environment)
    private let shell = URL(fileURLWithPath: "/bin/sh")

    func testCapturesStdoutStderrAndExitCode() async throws {
        let output = try await runner.run(CommandInvocation(executable: shell, arguments: ["-c", "echo out; echo err 1>&2; exit 3"]))
        XCTAssertEqual(output.exitCode, 3)
        XCTAssertEqual(output.text, "out\n")
        XCTAssertEqual(output.errorText, "err\n")
        XCTAssertFalse(output.isSuccess)
    }

    func testDeliversStandardInput() async throws {
        let output = try await runner.run(CommandInvocation(executable: URL(fileURLWithPath: "/bin/cat"), arguments: [], standardInput: "no\n"))
        XCTAssertEqual(output.text, "no\n")
    }

    func testStreamsStandardOutputToFile() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: file) }
        let output = try await runner.run(CommandInvocation(executable: shell, arguments: ["-c", "printf abc"], standardOutputFile: file))
        XCTAssertEqual(output.standardOutput, Data())
        XCTAssertEqual(try Data(contentsOf: file), Data("abc".utf8))
    }

    func testLargeOutputDoesNotDeadlock() async throws {
        let output = try await runner.run(CommandInvocation(executable: shell, arguments: ["-c", "head -c 2000000 /dev/zero"]))
        XCTAssertEqual(output.standardOutput.count, 2_000_000)
    }

    func testMissingExecutableThrowsLaunchFailed() async {
        do {
            _ = try await runner.run(CommandInvocation(executable: URL(fileURLWithPath: "/nonexistent/tool"), arguments: []))
            XCTFail("Expected launchFailed")
        } catch let error as CommandError {
            guard case .launchFailed(let executable, _) = error else { return XCTFail("Wrong error \(error)") }
            XCTAssertEqual(executable, "/nonexistent/tool")
        } catch {
            XCTFail("Wrong error \(error)")
        }
    }

    func testStartedCommandStopsOnInterrupt() async throws {
        let running = try runner.start(CommandInvocation(executable: shell, arguments: ["-c", "sleep 30"]))
        let stillRunning = await running.exitCode(within: .milliseconds(100))
        XCTAssertNil(stillRunning)
        running.interrupt()
        let exit = await running.exitCode(within: .seconds(3))
        XCTAssertNotNil(exit)
    }

    func testStartedCommandReportsEarlyExit() async throws {
        let running = try runner.start(CommandInvocation(executable: shell, arguments: ["-c", "exit 4"]))
        let exit = await running.exitCode(within: .seconds(3))
        XCTAssertEqual(exit, 4)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ProcessCommandRunnerTests`
Expected: build failure, `cannot find 'ProcessCommandRunner' in scope`.

- [ ] **Step 3: Write the abstraction**

`Sources/LaunchdotCore/DeviceActions/Commands/CommandRunner.swift`:

```swift
import Foundation

public struct CommandInvocation: Equatable, Sendable {
    public let executable: URL
    public let arguments: [String]
    public let standardInput: String?
    public let standardOutputFile: URL?

    public init(executable: URL, arguments: [String], standardInput: String? = nil, standardOutputFile: URL? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.standardInput = standardInput
        self.standardOutputFile = standardOutputFile
    }

    public var commandLine: String {
        ([executable.lastPathComponent] + arguments).joined(separator: " ")
    }
}

public struct CommandOutput: Equatable, Sendable {
    public let exitCode: Int32
    public let standardOutput: Data
    public let standardError: Data

    public init(exitCode: Int32, standardOutput: Data = Data(), standardError: Data = Data()) {
        self.exitCode = exitCode
        self.standardOutput = standardOutput
        self.standardError = standardError
    }

    public var isSuccess: Bool { exitCode == 0 }

    public var text: String { String(decoding: standardOutput, as: UTF8.self) }

    public var errorText: String { String(decoding: standardError, as: UTF8.self) }

    public var diagnostic: String {
        let error = errorText.trimmingCharacters(in: .whitespacesAndNewlines)
        return error.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : error
    }
}

public enum CommandError: Error, Equatable, Sendable {
    case launchFailed(executable: String, reason: String)
}

public protocol RunningCommand: Sendable {
    func interrupt()
    func terminate()
    func exitCode(within timeout: Duration) async -> Int32?
}

public protocol CommandRunner: Sendable {
    func run(_ invocation: CommandInvocation) async throws -> CommandOutput
    func start(_ invocation: CommandInvocation) throws -> any RunningCommand
}
```

- [ ] **Step 4: Write the process implementation**

`Sources/LaunchdotCore/DeviceActions/Commands/ProcessCommandRunner.swift`:

```swift
import Foundation

public struct ProcessCommandRunner: CommandRunner {
    private static let ignoreBrokenPipe: Void = {
        _ = signal(SIGPIPE, SIG_IGN)
    }()

    private static let outputDrainGrace: DispatchTimeInterval = .seconds(1)

    private let environment: [String: String]

    public init(environment: [String: String]) {
        _ = Self.ignoreBrokenPipe
        self.environment = environment
    }

    public func run(_ invocation: CommandInvocation) async throws -> CommandOutput {
        let process = makeProcess(for: invocation)
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        let outputCollector = OutputCollector()
        let errorCollector = OutputCollector()
        var outputFile: FileHandle?
        defer { try? outputFile?.close() }

        process.standardInput = inputPipe
        process.standardError = errorPipe
        errorCollector.attach(to: errorPipe.fileHandleForReading)
        if let fileURL = invocation.standardOutputFile {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: fileURL)
            outputFile = handle
            process.standardOutput = handle
        } else {
            process.standardOutput = outputPipe
            outputCollector.attach(to: outputPipe.fileHandleForReading)
        }

        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { finished in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(returning: CommandOutput(
                        exitCode: finished.terminationStatus,
                        standardOutput: outputCollector.finish(waiting: Self.outputDrainGrace),
                        standardError: errorCollector.finish(waiting: Self.outputDrainGrace)
                    ))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: CommandError.launchFailed(executable: invocation.executable.path, reason: "\(error)"))
                return
            }
            if let input = invocation.standardInput {
                try? inputPipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            }
            try? inputPipe.fileHandleForWriting.close()
        }
    }

    public func start(_ invocation: CommandInvocation) throws -> any RunningCommand {
        let process = makeProcess(for: invocation)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw CommandError.launchFailed(executable: invocation.executable.path, reason: "\(error)")
        }
        return ProcessRunningCommand(process: process)
    }

    private func makeProcess(for invocation: CommandInvocation) -> Process {
        let process = Process()
        process.executableURL = invocation.executable
        process.arguments = invocation.arguments
        process.environment = environment
        return process
    }
}

private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private let reachedEndOfOutput = DispatchSemaphore(value: 0)
    private var collected = Data()
    private var isAttached = false

    func attach(to handle: FileHandle) {
        isAttached = true
        handle.readabilityHandler = { [self] readable in
            let chunk = readable.availableData
            if chunk.isEmpty {
                readable.readabilityHandler = nil
                reachedEndOfOutput.signal()
            } else {
                lock.withLock { collected.append(chunk) }
            }
        }
    }

    func finish(waiting grace: DispatchTimeInterval) -> Data {
        guard isAttached else { return Data() }
        _ = reachedEndOfOutput.wait(timeout: .now() + grace)
        return lock.withLock { collected }
    }
}

private final class ProcessRunningCommand: RunningCommand, @unchecked Sendable {
    private static let pollInterval: Duration = .milliseconds(25)

    private let process: Process

    init(process: Process) {
        self.process = process
    }

    func interrupt() {
        guard process.isRunning else { return }
        kill(process.processIdentifier, SIGINT)
    }

    func terminate() {
        guard process.isRunning else { return }
        process.terminate()
    }

    func exitCode(within timeout: Duration) async -> Int32? {
        let deadline = ContinuousClock.now + timeout
        while process.isRunning {
            if ContinuousClock.now >= deadline { return nil }
            try? await Task.sleep(for: Self.pollInterval)
        }
        return process.terminationStatus
    }
}
```

- [ ] **Step 5: Write the test support files**

`Tests/LaunchdotCoreTests/DeviceActions/Support/ScriptedCommandRunner.swift`:

```swift
import Foundation
@testable import LaunchdotCore

extension CommandOutput {
    static func success(_ text: String = "") -> CommandOutput {
        CommandOutput(exitCode: 0, standardOutput: Data(text.utf8))
    }

    static func success(data: Data) -> CommandOutput {
        CommandOutput(exitCode: 0, standardOutput: data)
    }

    static func failure(_ code: Int32 = 1, _ message: String) -> CommandOutput {
        CommandOutput(exitCode: code, standardError: Data(message.utf8))
    }
}

final class FakeRunningCommand: RunningCommand, @unchecked Sendable {
    let interruptCount = LockedValue(0)
    let terminateCount = LockedValue(0)
    private let earlyExit: Int32?

    init(earlyExit: Int32? = nil) {
        self.earlyExit = earlyExit
    }

    func interrupt() {
        interruptCount.mutate { $0 += 1 }
    }

    func terminate() {
        terminateCount.mutate { $0 += 1 }
    }

    func exitCode(within timeout: Duration) async -> Int32? {
        if let earlyExit { return earlyExit }
        return interruptCount.value > 0 ? 0 : nil
    }
}

final class ScriptedCommandRunner: CommandRunner, @unchecked Sendable {
    typealias Responder = @Sendable (CommandInvocation) -> CommandOutput

    let invocations = LockedValue<[CommandInvocation]>([])
    let started = LockedValue<[FakeRunningCommand]>([])
    private let responder: Responder
    private let startedEarlyExit: Int32?

    init(startedEarlyExit: Int32? = nil, _ responder: @escaping Responder = { _ in .success() }) {
        self.startedEarlyExit = startedEarlyExit
        self.responder = responder
    }

    var commandLines: [String] {
        invocations.value.map(\.commandLine)
    }

    func run(_ invocation: CommandInvocation) async throws -> CommandOutput {
        invocations.mutate { $0.append(invocation) }
        let output = responder(invocation)
        if let file = invocation.standardOutputFile {
            try output.standardOutput.write(to: file)
        }
        return output
    }

    func start(_ invocation: CommandInvocation) throws -> any RunningCommand {
        invocations.mutate { $0.append(invocation) }
        let command = FakeRunningCommand(earlyExit: startedEarlyExit)
        started.mutate { $0.append(command) }
        return command
    }
}
```

`Tests/LaunchdotCoreTests/DeviceActions/Support/Fixture.swift`:

```swift
import Foundation
import XCTest

enum Fixture {
    static func data(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> Data {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures/DeviceActions"),
            "Missing fixture \(name)",
            file: file,
            line: line
        )
        return try Data(contentsOf: url)
    }

    static func text(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        String(decoding: try data(name, file: file, line: line), as: UTF8.self)
    }
}
```

`Tests/LaunchdotCoreTests/DeviceActions/Support/TestDevices.swift`:

```swift
import Foundation
@testable import LaunchdotCore

enum TestDevices {
    static let simulator = Device(id: "A1B2C3D4-0000-4000-8000-000000000016", name: "iPhone 16", platform: .ios, kind: .simulator, state: .booted)
    static let shutdownSimulator = Device(id: "A1B2C3D4-0000-4000-8000-000000000017", name: "iPhone 16 Pro Max", platform: .ios, kind: .simulator, state: .available)
    static let runningEmulator = Device(id: "emulator-5554", name: "Pixel 8", platform: .android, kind: .emulator, state: .booted)
    static let stoppedEmulator = Device(id: "Pixel_8_API_34", name: "Pixel 8 API 34", platform: .android, kind: .emulator, state: .available)
    static let androidPhone = Device(id: "R5CT20ABCDE", name: "Galaxy A54", platform: .android, kind: .physical, state: .booted)
    static let iPhone = Device(id: "00008110-001A2B3C4D5E6F01", name: "Samuel iPhone", platform: .ios, kind: .physical, state: .booted)
    static let chrome = Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser, state: .booted)
}
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter ProcessCommandRunnerTests`
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions/Commands Tests/LaunchdotCoreTests/DeviceActions
git commit -m "feat(devices): add injectable command runner with process implementation"
```

---

### Task 2: ExternalTool, ToolLocator, ToolInvoker, errors, quoting

Android SDK tools are usually not on the login-shell `PATH` (`adb` lives in `platform-tools`, `avdmanager` in `cmdline-tools/latest/bin`, `aapt2` in the newest `build-tools/<version>`). `ToolLocator` searches `PATH` first, then `ANDROID_HOME`, `ANDROID_SDK_ROOT` and `~/Library/Android/sdk`. `bundletool` is looked up on `PATH` only (Homebrew installs a wrapper).

**Files:**
- Create: `Sources/LaunchdotCore/DeviceActions/Commands/ExternalTool.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/DeviceActionError.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Commands/ToolInvoker.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Commands/ShellQuoting.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Commands/CoordinateFormatting.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/ToolLocatorTests.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/ShellQuotingTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/DeviceActions/ToolLocatorTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

extension ToolLocator {
    static var fake: ToolLocator {
        ToolLocator(environment: ["PATH": "/fake/bin", "HOME": "/Users/test"], isExecutable: { _ in true }, listDirectory: { _ in [] })
    }
}

final class ToolLocatorTests: XCTestCase {
    func testFixedSystemToolsIgnorePath() {
        let locator = ToolLocator(environment: ["PATH": "/opt/x"], isExecutable: { $0 == "/usr/bin/xcrun" }, listDirectory: { _ in [] })
        XCTAssertEqual(locator.locate(.xcrun)?.path, "/usr/bin/xcrun")
    }

    func testFindsToolOnPath() {
        let locator = ToolLocator(
            environment: ["PATH": "/opt/homebrew/bin:/usr/local/bin"],
            isExecutable: { $0 == "/usr/local/bin/adb" },
            listDirectory: { _ in [] }
        )
        XCTAssertEqual(locator.locate(.adb)?.path, "/usr/local/bin/adb")
    }

    func testFallsBackToAndroidHome() {
        let locator = ToolLocator(
            environment: ["PATH": "/usr/bin", "ANDROID_HOME": "/sdk"],
            isExecutable: { $0 == "/sdk/platform-tools/adb" },
            listDirectory: { _ in [] }
        )
        XCTAssertEqual(locator.locate(.adb)?.path, "/sdk/platform-tools/adb")
    }

    func testFallsBackToDefaultSdkInHome() {
        let locator = ToolLocator(
            environment: ["PATH": "", "HOME": "/Users/dev"],
            isExecutable: { $0 == "/Users/dev/Library/Android/sdk/emulator/emulator" },
            listDirectory: { _ in [] }
        )
        XCTAssertEqual(locator.locate(.emulator)?.path, "/Users/dev/Library/Android/sdk/emulator/emulator")
    }

    func testAvdManagerLivesInCmdlineTools() {
        let locator = ToolLocator(
            environment: ["ANDROID_SDK_ROOT": "/sdk"],
            isExecutable: { $0 == "/sdk/cmdline-tools/latest/bin/avdmanager" },
            listDirectory: { _ in [] }
        )
        XCTAssertEqual(locator.locate(.avdmanager)?.path, "/sdk/cmdline-tools/latest/bin/avdmanager")
    }

    func testAapt2PicksNewestBuildTools() {
        let locator = ToolLocator(
            environment: ["ANDROID_HOME": "/sdk"],
            isExecutable: { $0.hasSuffix("/aapt2") },
            listDirectory: { $0 == "/sdk/build-tools" ? ["33.0.2", "9.0.0", "34.0.0"] : [] }
        )
        XCTAssertEqual(locator.locate(.aapt2)?.path, "/sdk/build-tools/34.0.0/aapt2")
    }

    func testPathWinsOverSdk() {
        let locator = ToolLocator(
            environment: ["PATH": "/usr/local/bin", "ANDROID_HOME": "/sdk"],
            isExecutable: { _ in true },
            listDirectory: { _ in [] }
        )
        XCTAssertEqual(locator.locate(.adb)?.path, "/usr/local/bin/adb")
    }

    func testMissingToolIsNil() {
        let locator = ToolLocator(environment: ["PATH": "/usr/bin"], isExecutable: { _ in false }, listDirectory: { _ in [] })
        XCTAssertNil(locator.locate(.bundletool))
    }
}
```

`Tests/LaunchdotCoreTests/DeviceActions/ShellQuotingTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ShellQuotingTests: XCTestCase {
    func testPlainValueIsWrapped() {
        XCTAssertEqual(ShellQuoting.singleQuoted("myapp://home"), "'myapp://home'")
    }

    func testAmpersandSurvivesInsideQuotes() {
        XCTAssertEqual(ShellQuoting.singleQuoted("https://x.com/a?b=1&c=2"), "'https://x.com/a?b=1&c=2'")
    }

    func testEmbeddedSingleQuoteIsEscaped() {
        XCTAssertEqual(ShellQuoting.singleQuoted("a'b"), #"'a'\''b'"#)
    }

    func testCoordinateFormattingIsLocaleIndependent() {
        XCTAssertEqual(CoordinateFormatting.string(37.7749), "37.774900")
        XCTAssertEqual(CoordinateFormatting.string(-122.4194), "-122.419400")
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter ToolLocatorTests`
Expected: build failure, `cannot find 'ToolLocator' in scope`.

- [ ] **Step 3: Implement ExternalTool and ToolLocator**

`Sources/LaunchdotCore/DeviceActions/Commands/ExternalTool.swift`:

```swift
import Foundation

public enum ExternalTool: String, CaseIterable, Sendable {
    case xcrun
    case open
    case unzip
    case adb
    case emulator
    case avdmanager
    case sdkmanager
    case aapt2
    case bundletool

    var fixedPath: String? {
        switch self {
        case .xcrun: "/usr/bin/xcrun"
        case .open: "/usr/bin/open"
        case .unzip: "/usr/bin/unzip"
        default: nil
        }
    }

    var sdkDirectories: [String] {
        switch self {
        case .adb: ["platform-tools"]
        case .emulator: ["emulator"]
        case .avdmanager, .sdkmanager: ["cmdline-tools/latest/bin", "tools/bin"]
        default: []
        }
    }
}

public struct ToolLocator: Sendable {
    private static let buildToolsDirectory = "build-tools"
    private static let defaultSdkSubpath = "Library/Android/sdk"

    private let searchPath: [String]
    private let sdkRoots: [String]
    private let isExecutable: @Sendable (String) -> Bool
    private let listDirectory: @Sendable (String) -> [String]

    public init(
        environment: [String: String],
        isExecutable: @escaping @Sendable (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) },
        listDirectory: @escaping @Sendable (String) -> [String] = { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
    ) {
        searchPath = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var roots = [environment["ANDROID_HOME"], environment["ANDROID_SDK_ROOT"]].compactMap { $0 }
        if let home = environment["HOME"] {
            roots.append("\(home)/\(Self.defaultSdkSubpath)")
        }
        sdkRoots = roots
        self.isExecutable = isExecutable
        self.listDirectory = listDirectory
    }

    public func locate(_ tool: ExternalTool) -> URL? {
        candidates(for: tool)
            .first(where: isExecutable)
            .map { URL(fileURLWithPath: $0) }
    }

    private func candidates(for tool: ExternalTool) -> [String] {
        if let fixed = tool.fixedPath { return [fixed] }
        var paths = searchPath.map { "\($0)/\(tool.rawValue)" }
        for root in sdkRoots {
            if tool == .aapt2 {
                paths += buildToolsVersions(in: root).map { "\(root)/\(Self.buildToolsDirectory)/\($0)/aapt2" }
            } else {
                paths += tool.sdkDirectories.map { "\(root)/\($0)/\(tool.rawValue)" }
            }
        }
        return paths
    }

    private func buildToolsVersions(in root: String) -> [String] {
        listDirectory("\(root)/\(Self.buildToolsDirectory)")
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    }
}
```

- [ ] **Step 4: Implement the error type, invoker, quoting and coordinate formatting**

`Sources/LaunchdotCore/DeviceActions/DeviceActionError.swift`:

```swift
import Foundation

public enum DeviceActionError: Error, Equatable, Sendable {
    case toolMissing(ExternalTool)
    case commandFailed(tool: ExternalTool, exitCode: Int32, message: String)
    case malformedOutput(String)
    case rejected(String)
    case unsupported(action: String, device: String)
    case invalidState(String)
    case alreadyRecording
    case notRecording
    case unsupportedArtifact(String)
    case emulatorExited(Int32)
    case invalidName(String)
}

extension DeviceActionError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .toolMissing(let tool):
            "\(tool.rawValue) was not found. Open Diagnostics to see which tools are missing."
        case .commandFailed(let tool, let exitCode, let message):
            message.isEmpty ? "\(tool.rawValue) failed with exit code \(exitCode)." : "\(tool.rawValue) failed: \(message)"
        case .malformedOutput(let what):
            "Could not read the output of \(what)."
        case .rejected(let message):
            message
        case .unsupported(let action, let device):
            "\(device) does not support \(action)."
        case .invalidState(let message):
            message
        case .alreadyRecording:
            "This device is already being recorded."
        case .notRecording:
            "This device is not being recorded."
        case .unsupportedArtifact(let name):
            "\(name) cannot be installed on this device."
        case .emulatorExited(let code):
            "The emulator exited right after starting (code \(code))."
        case .invalidName(let name):
            "\"\(name)\" is not a valid name. Use letters, digits, dot, dash and underscore."
        }
    }
}
```

`Sources/LaunchdotCore/DeviceActions/Commands/ToolInvoker.swift`:

```swift
import Foundation

struct ToolInvoker: Sendable {
    let runner: any CommandRunner
    let locator: ToolLocator

    func invocation(_ tool: ExternalTool, _ arguments: [String], input: String? = nil, outputFile: URL? = nil) throws -> CommandInvocation {
        guard let executable = locator.locate(tool) else {
            throw DeviceActionError.toolMissing(tool)
        }
        return CommandInvocation(executable: executable, arguments: arguments, standardInput: input, standardOutputFile: outputFile)
    }

    @discardableResult
    func run(_ tool: ExternalTool, _ arguments: [String], input: String? = nil, outputFile: URL? = nil) async throws -> CommandOutput {
        let output = try await runner.run(invocation(tool, arguments, input: input, outputFile: outputFile))
        guard output.isSuccess else {
            throw DeviceActionError.commandFailed(tool: tool, exitCode: output.exitCode, message: output.diagnostic)
        }
        return output
    }

    @discardableResult
    func runAllowingFailure(_ tool: ExternalTool, _ arguments: [String]) async throws -> CommandOutput {
        try await runner.run(invocation(tool, arguments))
    }

    func start(_ tool: ExternalTool, _ arguments: [String]) throws -> any RunningCommand {
        try runner.start(invocation(tool, arguments))
    }
}
```

`Sources/LaunchdotCore/DeviceActions/Commands/ShellQuoting.swift`:

```swift
enum ShellQuoting {
    static func singleQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
```

`Sources/LaunchdotCore/DeviceActions/Commands/CoordinateFormatting.swift`:

```swift
import Foundation

enum CoordinateFormatting {
    static func string(_ value: Double) -> String {
        String(format: "%.6f", value)
    }
}
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `swift test --filter ToolLocatorTests && swift test --filter ShellQuotingTests`
Expected: `Executed 8 tests, with 0 failures` then `Executed 4 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions Tests/LaunchdotCoreTests/DeviceActions
git commit -m "feat(devices): locate external tools and map failures to typed errors"
```

---

### Task 3: simctl models and parsing

`xcrun simctl list -j devices available` returns an object whose `devices` member maps a runtime identifier to an array of device records. `list -j runtimes available` returns `runtimes` with `supportedDeviceTypes` per runtime, which feeds the device type picker of the create dialog. Only iOS runtimes are kept (the identifier contains `.iOS-`).

**Files:**
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/simctl-devices.json`
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/simctl-runtimes.json`
- Create: `Sources/LaunchdotCore/DeviceActions/Simctl/SimctlModels.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Simctl/SimctlParser.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/SimctlParserTests.swift`

- [ ] **Step 1: Write the fixtures (recorded shape of real Xcode output)**

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/simctl-devices.json`:

```json
{
  "devices" : {
    "com.apple.CoreSimulator.SimRuntime.iOS-18-2" : [
      {
        "dataPath" : "\/Users\/dev\/Library\/Developer\/CoreSimulator\/Devices\/A1B2C3D4-0000-4000-8000-000000000016\/data",
        "dataPathSize" : 1847296000,
        "logPath" : "\/Users\/dev\/Library\/Logs\/CoreSimulator\/A1B2C3D4-0000-4000-8000-000000000016",
        "udid" : "A1B2C3D4-0000-4000-8000-000000000016",
        "isAvailable" : true,
        "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-16",
        "state" : "Booted",
        "name" : "iPhone 16"
      },
      {
        "dataPath" : "\/Users\/dev\/Library\/Developer\/CoreSimulator\/Devices\/A1B2C3D4-0000-4000-8000-000000000017\/data",
        "dataPathSize" : 20480,
        "logPath" : "\/Users\/dev\/Library\/Logs\/CoreSimulator\/A1B2C3D4-0000-4000-8000-000000000017",
        "udid" : "A1B2C3D4-0000-4000-8000-000000000017",
        "isAvailable" : true,
        "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro-Max",
        "state" : "Shutdown",
        "name" : "iPhone 16 Pro Max"
      }
    ],
    "com.apple.CoreSimulator.SimRuntime.iOS-17-5" : [
      {
        "dataPath" : "\/Users\/dev\/Library\/Developer\/CoreSimulator\/Devices\/A1B2C3D4-0000-4000-8000-000000000011\/data",
        "dataPathSize" : 20480,
        "logPath" : "\/Users\/dev\/Library\/Logs\/CoreSimulator\/A1B2C3D4-0000-4000-8000-000000000011",
        "udid" : "A1B2C3D4-0000-4000-8000-000000000011",
        "isAvailable" : true,
        "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-11-inch-M4",
        "state" : "Shutdown",
        "name" : "iPad Pro 11-inch (M4)"
      },
      {
        "dataPath" : "\/Users\/dev\/Library\/Developer\/CoreSimulator\/Devices\/A1B2C3D4-0000-4000-8000-000000000015\/data",
        "dataPathSize" : 1239040000,
        "logPath" : "\/Users\/dev\/Library\/Logs\/CoreSimulator\/A1B2C3D4-0000-4000-8000-000000000015",
        "udid" : "A1B2C3D4-0000-4000-8000-000000000015",
        "isAvailable" : true,
        "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro",
        "state" : "Shutting Down",
        "name" : "iPhone 15 Pro"
      }
    ],
    "com.apple.CoreSimulator.SimRuntime.iOS-16-4" : [
      {
        "dataPath" : "\/Users\/dev\/Library\/Developer\/CoreSimulator\/Devices\/A1B2C3D4-0000-4000-8000-000000000014\/data",
        "dataPathSize" : 20480,
        "logPath" : "\/Users\/dev\/Library\/Logs\/CoreSimulator\/A1B2C3D4-0000-4000-8000-000000000014",
        "udid" : "A1B2C3D4-0000-4000-8000-000000000014",
        "isAvailable" : false,
        "availabilityError" : "runtime profile not found",
        "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-14",
        "state" : "Shutdown",
        "name" : "iPhone 14"
      }
    ],
    "com.apple.CoreSimulator.SimRuntime.tvOS-18-2" : [
      {
        "dataPath" : "\/Users\/dev\/Library\/Developer\/CoreSimulator\/Devices\/A1B2C3D4-0000-4000-8000-000000000099\/data",
        "dataPathSize" : 20480,
        "logPath" : "\/Users\/dev\/Library\/Logs\/CoreSimulator\/A1B2C3D4-0000-4000-8000-000000000099",
        "udid" : "A1B2C3D4-0000-4000-8000-000000000099",
        "isAvailable" : true,
        "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.Apple-TV-4K-3rd-generation-4K",
        "state" : "Shutdown",
        "name" : "Apple TV 4K (3rd generation)"
      }
    ]
  }
}
```

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/simctl-runtimes.json`:

```json
{
  "runtimes" : [
    {
      "bundlePath" : "\/Library\/Developer\/CoreSimulator\/Volumes\/iOS_22C150\/Library\/Developer\/CoreSimulator\/Profiles\/Runtimes\/iOS 18.2.simruntime",
      "buildversion" : "22C150",
      "platform" : "iOS",
      "runtimeRoot" : "\/Library\/Developer\/CoreSimulator\/Volumes\/iOS_22C150\/Library\/Developer\/CoreSimulator\/Profiles\/Runtimes\/iOS 18.2.simruntime\/Contents\/Resources\/RuntimeRoot",
      "identifier" : "com.apple.CoreSimulator.SimRuntime.iOS-18-2",
      "version" : "18.2",
      "isInternal" : false,
      "isAvailable" : true,
      "name" : "iOS 18.2",
      "supportedDeviceTypes" : [
        {
          "bundlePath" : "\/Applications\/Xcode.app\/Contents\/Developer\/Platforms\/iPhoneOS.platform\/Library\/Developer\/CoreSimulator\/Profiles\/DeviceTypes\/iPhone 16.simdevicetype",
          "name" : "iPhone 16",
          "identifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-16",
          "productFamily" : "iPhone"
        },
        {
          "bundlePath" : "\/Applications\/Xcode.app\/Contents\/Developer\/Platforms\/iPhoneOS.platform\/Library\/Developer\/CoreSimulator\/Profiles\/DeviceTypes\/iPhone 16 Pro Max.simdevicetype",
          "name" : "iPhone 16 Pro Max",
          "identifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro-Max",
          "productFamily" : "iPhone"
        },
        {
          "bundlePath" : "\/Applications\/Xcode.app\/Contents\/Developer\/Platforms\/iPhoneOS.platform\/Library\/Developer\/CoreSimulator\/Profiles\/DeviceTypes\/iPad Pro 11-inch (M4).simdevicetype",
          "name" : "iPad Pro 11-inch (M4)",
          "identifier" : "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-11-inch-M4-8GB",
          "productFamily" : "iPad"
        }
      ]
    },
    {
      "bundlePath" : "\/Library\/Developer\/CoreSimulator\/Volumes\/iOS_21F79\/Library\/Developer\/CoreSimulator\/Profiles\/Runtimes\/iOS 17.5.simruntime",
      "buildversion" : "21F79",
      "platform" : "iOS",
      "runtimeRoot" : "\/Library\/Developer\/CoreSimulator\/Volumes\/iOS_21F79\/Library\/Developer\/CoreSimulator\/Profiles\/Runtimes\/iOS 17.5.simruntime\/Contents\/Resources\/RuntimeRoot",
      "identifier" : "com.apple.CoreSimulator.SimRuntime.iOS-17-5",
      "version" : "17.5",
      "isInternal" : false,
      "isAvailable" : true,
      "name" : "iOS 17.5",
      "supportedDeviceTypes" : [
        {
          "bundlePath" : "\/Applications\/Xcode.app\/Contents\/Developer\/Platforms\/iPhoneOS.platform\/Library\/Developer\/CoreSimulator\/Profiles\/DeviceTypes\/iPhone 15 Pro.simdevicetype",
          "name" : "iPhone 15 Pro",
          "identifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro",
          "productFamily" : "iPhone"
        },
        {
          "bundlePath" : "\/Applications\/Xcode.app\/Contents\/Developer\/Platforms\/iPhoneOS.platform\/Library\/Developer\/CoreSimulator\/Profiles\/DeviceTypes\/iPhone SE (3rd generation).simdevicetype",
          "name" : "iPhone SE (3rd generation)",
          "identifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation",
          "productFamily" : "iPhone"
        }
      ]
    },
    {
      "bundlePath" : "\/Library\/Developer\/CoreSimulator\/Volumes\/tvOS_22J5\/Library\/Developer\/CoreSimulator\/Profiles\/Runtimes\/tvOS 18.2.simruntime",
      "buildversion" : "22K154",
      "platform" : "tvOS",
      "runtimeRoot" : "\/Library\/Developer\/CoreSimulator\/Volumes\/tvOS_22K154\/Library\/Developer\/CoreSimulator\/Profiles\/Runtimes\/tvOS 18.2.simruntime\/Contents\/Resources\/RuntimeRoot",
      "identifier" : "com.apple.CoreSimulator.SimRuntime.tvOS-18-2",
      "version" : "18.2",
      "isInternal" : false,
      "isAvailable" : true,
      "name" : "tvOS 18.2",
      "supportedDeviceTypes" : [
        {
          "bundlePath" : "\/Applications\/Xcode.app\/Contents\/Developer\/Platforms\/AppleTVOS.platform\/Library\/Developer\/CoreSimulator\/Profiles\/DeviceTypes\/Apple TV 4K (3rd generation).simdevicetype",
          "name" : "Apple TV 4K (3rd generation)",
          "identifier" : "com.apple.CoreSimulator.SimDeviceType.Apple-TV-4K-3rd-generation-4K",
          "productFamily" : "Apple TV"
        }
      ]
    },
    {
      "bundlePath" : "\/Library\/Developer\/CoreSimulator\/Volumes\/iOS_20E247\/Library\/Developer\/CoreSimulator\/Profiles\/Runtimes\/iOS 16.4.simruntime",
      "buildversion" : "20E247",
      "platform" : "iOS",
      "runtimeRoot" : "\/Library\/Developer\/CoreSimulator\/Volumes\/iOS_20E247\/Library\/Developer\/CoreSimulator\/Profiles\/Runtimes\/iOS 16.4.simruntime\/Contents\/Resources\/RuntimeRoot",
      "identifier" : "com.apple.CoreSimulator.SimRuntime.iOS-16-4",
      "version" : "16.4",
      "isInternal" : false,
      "isAvailable" : false,
      "name" : "iOS 16.4",
      "supportedDeviceTypes" : []
    }
  ]
}
```

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/DeviceActions/SimctlParserTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class SimctlParserTests: XCTestCase {
    func testSimulatorsKeepOnlyAvailableIOSSortedNewestRuntimeFirst() throws {
        let simulators = try SimctlParser.simulators(from: Fixture.data("simctl-devices.json"))
        XCTAssertEqual(simulators.map(\.name), ["iPhone 16", "iPhone 16 Pro Max", "iPad Pro 11-inch (M4)", "iPhone 15 Pro"])
    }

    func testSimulatorFields() throws {
        let simulators = try SimctlParser.simulators(from: Fixture.data("simctl-devices.json"))
        let first = try XCTUnwrap(simulators.first)
        XCTAssertEqual(first.udid, "A1B2C3D4-0000-4000-8000-000000000016")
        XCTAssertEqual(first.runtimeIdentifier, "com.apple.CoreSimulator.SimRuntime.iOS-18-2")
        XCTAssertEqual(first.runtimeName, "iOS 18.2")
        XCTAssertEqual(first.state, .booted)
    }

    func testStatesMapToDeviceStates() throws {
        let simulators = try SimctlParser.simulators(from: Fixture.data("simctl-devices.json"))
        XCTAssertEqual(simulators.map(\.state), [.booted, .shutdown, .shutdown, .shuttingDown])
        XCTAssertEqual(simulators.map(\.device.state), [.booted, .available, .available, .offline])
        XCTAssertEqual(simulators[0].device.platform, .ios)
        XCTAssertEqual(simulators[0].device.kind, .simulator)
        XCTAssertEqual(simulators[0].device.id, simulators[0].udid)
    }

    func testRuntimesKeepAvailableIOSNewestFirst() throws {
        let runtimes = try SimctlParser.runtimes(from: Fixture.data("simctl-runtimes.json"))
        XCTAssertEqual(runtimes.map(\.name), ["iOS 18.2", "iOS 17.5"])
        XCTAssertEqual(runtimes[0].identifier, "com.apple.CoreSimulator.SimRuntime.iOS-18-2")
    }

    func testRuntimeDeviceTypesFeedThePicker() throws {
        let runtimes = try SimctlParser.runtimes(from: Fixture.data("simctl-runtimes.json"))
        XCTAssertEqual(runtimes[0].supportedDeviceTypes.map(\.name), ["iPhone 16", "iPhone 16 Pro Max", "iPad Pro 11-inch (M4)"])
        XCTAssertEqual(runtimes[1].supportedDeviceTypes.map(\.identifier), [
            "com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro",
            "com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation"
        ])
    }

    func testRuntimeDisplayNameFromIdentifier() {
        XCTAssertEqual(SimulatorRuntime.displayName(forIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-17-5"), "iOS 17.5")
        XCTAssertEqual(SimulatorRuntime.displayName(forIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-26-0"), "iOS 26.0")
    }

    func testMalformedJsonThrows() {
        XCTAssertThrowsError(try SimctlParser.simulators(from: Data("not json".utf8))) { error in
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("simctl list devices"))
        }
        XCTAssertThrowsError(try SimctlParser.runtimes(from: Data("{}".utf8))) { error in
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("simctl list runtimes"))
        }
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter SimctlParserTests`
Expected: build failure, `cannot find 'SimctlParser' in scope`.

- [ ] **Step 4: Implement models and parser**

`Sources/LaunchdotCore/DeviceActions/Simctl/SimctlModels.swift`:

```swift
import Foundation

public enum SimulatorState: String, Sendable {
    case booted = "Booted"
    case shutdown = "Shutdown"
    case booting = "Booting"
    case shuttingDown = "Shutting Down"
    case creating = "Creating"
    case unknown

    init(simctlValue: String) {
        self = SimulatorState(rawValue: simctlValue) ?? .unknown
    }

    var deviceState: DeviceState {
        switch self {
        case .booted: .booted
        case .shutdown: .available
        case .booting, .shuttingDown, .creating, .unknown: .offline
        }
    }
}

public struct Simulator: Identifiable, Hashable, Sendable {
    public let udid: String
    public let name: String
    public let runtimeIdentifier: String
    public let runtimeName: String
    public let state: SimulatorState

    public init(udid: String, name: String, runtimeIdentifier: String, runtimeName: String, state: SimulatorState) {
        self.udid = udid
        self.name = name
        self.runtimeIdentifier = runtimeIdentifier
        self.runtimeName = runtimeName
        self.state = state
    }

    public var id: String { udid }

    public var device: Device {
        Device(id: udid, name: name, platform: .ios, kind: .simulator, state: state.deviceState)
    }
}

public struct SimulatorDeviceType: Identifiable, Hashable, Sendable {
    public let identifier: String
    public let name: String

    public init(identifier: String, name: String) {
        self.identifier = identifier
        self.name = name
    }

    public var id: String { identifier }
}

public struct SimulatorRuntime: Identifiable, Hashable, Sendable {
    public let identifier: String
    public let name: String
    public let version: String
    public let supportedDeviceTypes: [SimulatorDeviceType]

    public init(identifier: String, name: String, version: String, supportedDeviceTypes: [SimulatorDeviceType]) {
        self.identifier = identifier
        self.name = name
        self.version = version
        self.supportedDeviceTypes = supportedDeviceTypes
    }

    public var id: String { identifier }

    public static func displayName(forIdentifier identifier: String) -> String {
        let tail = identifier.components(separatedBy: "SimRuntime.").last ?? identifier
        let parts = tail.split(separator: "-").map(String.init)
        guard let platform = parts.first else { return tail }
        let version = parts.dropFirst().joined(separator: ".")
        return version.isEmpty ? platform : "\(platform) \(version)"
    }
}
```

`Sources/LaunchdotCore/DeviceActions/Simctl/SimctlParser.swift`:

```swift
import Foundation

struct SimctlDevicesResponse: Decodable {
    let devices: [String: [SimctlDeviceRecord]]
}

struct SimctlDeviceRecord: Decodable {
    let udid: String
    let name: String
    let state: String
    let isAvailable: Bool?
}

struct SimctlRuntimesResponse: Decodable {
    let runtimes: [SimctlRuntimeRecord]
}

struct SimctlRuntimeRecord: Decodable {
    let identifier: String
    let name: String
    let version: String
    let isAvailable: Bool?
    let supportedDeviceTypes: [SimctlDeviceTypeRecord]?
}

struct SimctlDeviceTypeRecord: Decodable {
    let identifier: String
    let name: String
}

public enum SimctlParser {
    private static let iosRuntimeMarker = ".iOS-"

    public static func simulators(from data: Data) throws -> [Simulator] {
        guard let response = try? JSONDecoder().decode(SimctlDevicesResponse.self, from: data) else {
            throw DeviceActionError.malformedOutput("simctl list devices")
        }
        var simulators: [Simulator] = []
        for (runtimeIdentifier, records) in response.devices where runtimeIdentifier.contains(iosRuntimeMarker) {
            let runtimeName = SimulatorRuntime.displayName(forIdentifier: runtimeIdentifier)
            for record in records where record.isAvailable != false {
                simulators.append(Simulator(
                    udid: record.udid,
                    name: record.name,
                    runtimeIdentifier: runtimeIdentifier,
                    runtimeName: runtimeName,
                    state: SimulatorState(simctlValue: record.state)
                ))
            }
        }
        return simulators.sorted(by: simulatorOrder)
    }

    public static func runtimes(from data: Data) throws -> [SimulatorRuntime] {
        guard let response = try? JSONDecoder().decode(SimctlRuntimesResponse.self, from: data) else {
            throw DeviceActionError.malformedOutput("simctl list runtimes")
        }
        return response.runtimes
            .filter { $0.identifier.contains(iosRuntimeMarker) && $0.isAvailable != false }
            .map { record in
                SimulatorRuntime(
                    identifier: record.identifier,
                    name: record.name,
                    version: record.version,
                    supportedDeviceTypes: (record.supportedDeviceTypes ?? []).map {
                        SimulatorDeviceType(identifier: $0.identifier, name: $0.name)
                    }
                )
            }
            .sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }

    private static func simulatorOrder(_ lhs: Simulator, _ rhs: Simulator) -> Bool {
        if lhs.runtimeIdentifier != rhs.runtimeIdentifier {
            return lhs.runtimeIdentifier.compare(rhs.runtimeIdentifier, options: .numeric) == .orderedDescending
        }
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter SimctlParserTests`
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions/Simctl Tests/LaunchdotCoreTests/DeviceActions/SimctlParserTests.swift Tests/LaunchdotCoreTests/Fixtures/DeviceActions
git commit -m "feat(devices): decode simctl simulators and runtimes"
```

---

### Task 4: SimctlClient

Command shapes from spec §6: `boot`, `shutdown`, `erase`, `create`, `delete`, `io screenshot`, `io recordVideo`, `openurl`, `location set`, `ui appearance`, `install`, plus `launch` (launch after install) and `open -a Simulator` after boot so the window appears. `boot` of a booted device and `shutdown` of a shut-down device are not errors for us.

**Files:**
- Create: `Sources/LaunchdotCore/DeviceActions/Simctl/SimctlClient.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/SimctlClientTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class SimctlClientTests: XCTestCase {
    private let udid = "A1B2C3D4-0000-4000-8000-000000000016"

    private func makeClient(_ runner: ScriptedCommandRunner) -> SimctlClient {
        SimctlClient(environment: [:], runner: runner, locator: .fake)
    }

    func testListsSimulatorsFromJson() async throws {
        let json = try Fixture.text("simctl-devices.json")
        let runner = ScriptedCommandRunner { _ in .success(json) }
        let simulators = try await makeClient(runner).simulators()
        XCTAssertEqual(simulators.count, 4)
        XCTAssertEqual(runner.commandLines, ["xcrun simctl list -j devices available"])
    }

    func testListsRuntimesFromJson() async throws {
        let json = try Fixture.text("simctl-runtimes.json")
        let runner = ScriptedCommandRunner { _ in .success(json) }
        let runtimes = try await makeClient(runner).runtimes()
        XCTAssertEqual(runtimes.count, 2)
        XCTAssertEqual(runner.commandLines, ["xcrun simctl list -j runtimes available"])
    }

    func testBootShutdownEraseDelete() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        try await client.boot(udid: udid)
        try await client.shutdown(udid: udid)
        try await client.erase(udid: udid)
        try await client.delete(udid: udid)
        XCTAssertEqual(runner.commandLines, [
            "xcrun simctl boot \(udid)",
            "xcrun simctl shutdown \(udid)",
            "xcrun simctl erase \(udid)",
            "xcrun simctl delete \(udid)"
        ])
    }

    func testBootingABootedDeviceIsNotAnError() async throws {
        let runner = ScriptedCommandRunner { _ in .failure(149, "Unable to boot device in current state: Booted") }
        try await makeClient(runner).boot(udid: udid)
    }

    func testShuttingDownAShutdownDeviceIsNotAnError() async throws {
        let runner = ScriptedCommandRunner { _ in .failure(149, "Unable to shutdown device in current state: Shutdown") }
        try await makeClient(runner).shutdown(udid: udid)
    }

    func testOtherBootFailuresSurface() async {
        let runner = ScriptedCommandRunner { _ in .failure(163, "Unable to boot device because it cannot be located on disk.") }
        do {
            try await makeClient(runner).boot(udid: udid)
            XCTFail("Expected failure")
        } catch let error as DeviceActionError {
            XCTAssertEqual(error, .commandFailed(tool: .xcrun, exitCode: 163, message: "Unable to boot device because it cannot be located on disk."))
        } catch {
            XCTFail("Wrong error \(error)")
        }
    }

    func testCreateReturnsTrimmedUdid() async throws {
        let runner = ScriptedCommandRunner { _ in .success("C0FFEE00-0000-4000-8000-000000000001\n") }
        let created = try await makeClient(runner).create(
            name: "QA iPhone",
            deviceTypeIdentifier: "com.apple.CoreSimulator.SimDeviceType.iPhone-16",
            runtimeIdentifier: "com.apple.CoreSimulator.SimRuntime.iOS-18-2"
        )
        XCTAssertEqual(created, "C0FFEE00-0000-4000-8000-000000000001")
        XCTAssertEqual(runner.commandLines, [
            "xcrun simctl create QA iPhone com.apple.CoreSimulator.SimDeviceType.iPhone-16 com.apple.CoreSimulator.SimRuntime.iOS-18-2"
        ])
        XCTAssertEqual(runner.invocations.value[0].arguments[2], "QA iPhone")
    }

    func testCreateWithEmptyOutputThrows() async {
        let runner = ScriptedCommandRunner { _ in .success("") }
        do {
            _ = try await makeClient(runner).create(name: "x", deviceTypeIdentifier: "t", runtimeIdentifier: "r")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("simctl create"))
        }
    }

    func testScreenshotAndOpenUrl() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        let file = URL(fileURLWithPath: "/tmp/shot.png")
        try await client.screenshot(udid: udid, to: file)
        try await client.openURL(udid: udid, url: URL(string: "myapp://home?tab=2")!)
        XCTAssertEqual(runner.commandLines, [
            "xcrun simctl io \(udid) screenshot --type=png /tmp/shot.png",
            "xcrun simctl openurl \(udid) myapp://home?tab=2"
        ])
    }

    func testLocationAppearanceInstallLaunch() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        try await client.setLocation(udid: udid, latitude: -23.5505, longitude: -46.6333)
        try await client.setAppearance(udid: udid, dark: true)
        try await client.setAppearance(udid: udid, dark: false)
        try await client.install(udid: udid, appPath: "/tmp/Runner.app")
        try await client.launch(udid: udid, bundleIdentifier: "com.isalab.atende.dev")
        XCTAssertEqual(runner.commandLines, [
            "xcrun simctl location \(udid) set -23.550500,-46.633300",
            "xcrun simctl ui \(udid) appearance dark",
            "xcrun simctl ui \(udid) appearance light",
            "xcrun simctl install \(udid) /tmp/Runner.app",
            "xcrun simctl launch \(udid) com.isalab.atende.dev"
        ])
    }

    func testStartRecordingStartsAStreamingProcess() throws {
        let runner = ScriptedCommandRunner()
        _ = try makeClient(runner).startRecording(udid: udid, to: URL(fileURLWithPath: "/tmp/clip.mp4"))
        XCTAssertEqual(runner.commandLines, ["xcrun simctl io \(udid) recordVideo --codec=h264 --force /tmp/clip.mp4"])
        XCTAssertEqual(runner.started.value.count, 1)
    }

    func testOpenSimulatorApp() async throws {
        let runner = ScriptedCommandRunner()
        try await makeClient(runner).openSimulatorApp(udid: udid)
        XCTAssertEqual(runner.commandLines, ["open -a Simulator --args -CurrentDeviceUDID \(udid)"])
    }

    func testMissingXcrunThrowsToolMissing() async {
        let locator = ToolLocator(environment: [:], isExecutable: { _ in false }, listDirectory: { _ in [] })
        let client = SimctlClient(environment: [:], runner: ScriptedCommandRunner(), locator: locator)
        do {
            try await client.boot(udid: udid)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .toolMissing(.xcrun))
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter SimctlClientTests`
Expected: build failure, `cannot find 'SimctlClient' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/DeviceActions/Simctl/SimctlClient.swift`:

```swift
import Foundation

public struct SimctlClient: Sendable {
    private static let alreadyBootedMarker = "current state: Booted"
    private static let alreadyShutdownMarker = "current state: Shutdown"

    let environment: [String: String]
    let invoker: ToolInvoker

    public init(environment: [String: String], runner: (any CommandRunner)? = nil, locator: ToolLocator? = nil) {
        self.environment = environment
        invoker = ToolInvoker(
            runner: runner ?? ProcessCommandRunner(environment: environment),
            locator: locator ?? ToolLocator(environment: environment)
        )
    }

    public func simulators() async throws -> [Simulator] {
        let output = try await simctl("list", "-j", "devices", "available")
        return try SimctlParser.simulators(from: output.standardOutput)
    }

    public func runtimes() async throws -> [SimulatorRuntime] {
        let output = try await simctl("list", "-j", "runtimes", "available")
        return try SimctlParser.runtimes(from: output.standardOutput)
    }

    public func boot(udid: String) async throws {
        try await tolerating(Self.alreadyBootedMarker) {
            try await simctl("boot", udid)
        }
    }

    public func shutdown(udid: String) async throws {
        try await tolerating(Self.alreadyShutdownMarker) {
            try await simctl("shutdown", udid)
        }
    }

    public func erase(udid: String) async throws {
        try await simctl("erase", udid)
    }

    public func delete(udid: String) async throws {
        try await simctl("delete", udid)
    }

    public func create(name: String, deviceTypeIdentifier: String, runtimeIdentifier: String) async throws -> String {
        let output = try await simctl("create", name, deviceTypeIdentifier, runtimeIdentifier)
        let udid = output.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !udid.isEmpty else { throw DeviceActionError.malformedOutput("simctl create") }
        return udid
    }

    public func screenshot(udid: String, to file: URL) async throws {
        try await simctl("io", udid, "screenshot", "--type=png", file.path)
    }

    public func startRecording(udid: String, to file: URL) throws -> any RunningCommand {
        try invoker.start(.xcrun, ["simctl", "io", udid, "recordVideo", "--codec=h264", "--force", file.path])
    }

    public func openURL(udid: String, url: URL) async throws {
        try await simctl("openurl", udid, url.absoluteString)
    }

    public func setLocation(udid: String, latitude: Double, longitude: Double) async throws {
        let coordinates = "\(CoordinateFormatting.string(latitude)),\(CoordinateFormatting.string(longitude))"
        try await simctl("location", udid, "set", coordinates)
    }

    public func setAppearance(udid: String, dark: Bool) async throws {
        try await simctl("ui", udid, "appearance", dark ? "dark" : "light")
    }

    public func install(udid: String, appPath: String) async throws {
        try await simctl("install", udid, appPath)
    }

    public func launch(udid: String, bundleIdentifier: String) async throws {
        try await simctl("launch", udid, bundleIdentifier)
    }

    public func openSimulatorApp(udid: String) async throws {
        try await invoker.run(.open, ["-a", "Simulator", "--args", "-CurrentDeviceUDID", udid])
    }

    @discardableResult
    private func simctl(_ arguments: String...) async throws -> CommandOutput {
        try await invoker.run(.xcrun, ["simctl"] + arguments)
    }

    private func tolerating(_ marker: String, _ body: () async throws -> CommandOutput) async throws {
        do {
            _ = try await body()
        } catch DeviceActionError.commandFailed(_, _, let message) where message.contains(marker) {
            return
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter SimctlClientTests`
Expected: `Executed 13 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions/Simctl/SimctlClient.swift Tests/LaunchdotCoreTests/DeviceActions/SimctlClientTests.swift
git commit -m "feat(devices): add simctl client for boot, create, capture and install"
```

---

### Task 5: adb models and output parsing

`adb devices -l` prints daemon notices (`* daemon started successfully`) before the `List of devices attached` header when the server was not running; those lines are ignored. Fields after the state are `key:value` pairs. `adb emu avd name` returns the AVD name followed by `OK` (CRLF line endings). `adb shell am start` exits 0 even when the intent cannot be resolved, so its output is inspected for `Error:`.

**Files:**
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/adb-devices-l.txt`
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/adb-emu-avd-name.txt`
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/am-start-success.txt`
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/am-start-failure.txt`
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/adb-install-failure.txt`
- Create: `Sources/LaunchdotCore/DeviceActions/Adb/AdbModels.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Adb/AdbParser.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/AdbParserTests.swift`

- [ ] **Step 1: Write the fixtures**

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/adb-devices-l.txt` (the file has a trailing blank line, as real adb output does):

```
* daemon not running; starting now at tcp:5037
* daemon started successfully
List of devices attached
emulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:1
R5CT20ABCDE            device usb:1-1 product:a54xnsxx model:SM_A546E device:a54x transport_id:2
192.168.0.42:5555      offline product:raven model:Pixel_6_Pro device:raven transport_id:3
ZY22XXXXXXX            unauthorized usb:1-2 transport_id:4

```

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/adb-emu-avd-name.txt` (CRLF line endings, written with `printf 'Pixel_8_API_34\r\nOK\r\n' > …`):

```
Pixel_8_API_34
OK
```

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/am-start-success.txt`:

```
Starting: Intent { act=android.intent.action.VIEW dat=isaatende://home }
```

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/am-start-failure.txt`:

```
Starting: Intent { act=android.intent.action.VIEW dat=nope://x }
Error: Activity not started, unable to resolve Intent { act=android.intent.action.VIEW dat=nope://x flg=0x10000000 }
```

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/adb-install-failure.txt`:

```
Performing Streamed Install
adb: failed to install /tmp/app.apk: Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package com.isalab.atende signatures do not match newer version; ignoring!]
```

Create the CRLF file with: `printf 'Pixel_8_API_34\r\nOK\r\n' > Tests/LaunchdotCoreTests/Fixtures/DeviceActions/adb-emu-avd-name.txt`.

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/DeviceActions/AdbParserTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class AdbParserTests: XCTestCase {
    func testDevicesSkipDaemonNoticesAndParseFields() throws {
        let devices = AdbParser.devices(from: try Fixture.text("adb-devices-l.txt"))
        XCTAssertEqual(devices.map(\.serial), ["emulator-5554", "R5CT20ABCDE", "192.168.0.42:5555", "ZY22XXXXXXX"])
        XCTAssertEqual(devices.map(\.state), [.device, .device, .offline, .unauthorized])
        XCTAssertEqual(devices[1].model, "SM_A546E")
        XCTAssertEqual(devices[1].product, "a54xnsxx")
        XCTAssertEqual(devices[1].transportID, "2")
        XCTAssertNil(devices[3].model)
    }

    func testEmulatorDetection() throws {
        let devices = AdbParser.devices(from: try Fixture.text("adb-devices-l.txt"))
        XCTAssertEqual(devices.map(\.isEmulator), [true, false, false, false])
    }

    func testConversionToDevice() throws {
        let devices = AdbParser.devices(from: try Fixture.text("adb-devices-l.txt"))
        XCTAssertEqual(devices[0].device, Device(id: "emulator-5554", name: "sdk gphone64 arm64", platform: .android, kind: .emulator, state: .booted))
        XCTAssertEqual(devices[1].device, Device(id: "R5CT20ABCDE", name: "SM A546E", platform: .android, kind: .physical, state: .booted))
        XCTAssertEqual(devices[2].device.state, .offline)
        XCTAssertEqual(devices[3].device.name, "ZY22XXXXXXX")
        XCTAssertEqual(devices[3].device.state, .offline)
    }

    func testMissingHeaderYieldsNothing() {
        XCTAssertEqual(AdbParser.devices(from: "error: no devices/emulators found\n"), [])
        XCTAssertEqual(AdbParser.devices(from: ""), [])
    }

    func testEmptyList() {
        XCTAssertEqual(AdbParser.devices(from: "List of devices attached\n\n"), [])
    }

    func testAvdNameStopsAtOk() throws {
        XCTAssertEqual(AdbParser.avdName(from: try Fixture.text("adb-emu-avd-name.txt")), "Pixel_8_API_34")
    }

    func testAvdNameMissing() {
        XCTAssertNil(AdbParser.avdName(from: "OK\r\n"))
        XCTAssertNil(AdbParser.avdName(from: ""))
    }

    func testActivityStartSuccess() throws {
        XCTAssertNoThrow(try AdbParser.checkActivityStart(Fixture.text("am-start-success.txt")))
    }

    func testActivityStartFailureCarriesTheToolMessage() throws {
        let text = try Fixture.text("am-start-failure.txt")
        XCTAssertThrowsError(try AdbParser.checkActivityStart(text)) { error in
            XCTAssertEqual(
                error as? DeviceActionError,
                .rejected("Activity not started, unable to resolve Intent { act=android.intent.action.VIEW dat=nope://x flg=0x10000000 }")
            )
        }
    }

    func testInstallFailureMessage() throws {
        let text = try Fixture.text("adb-install-failure.txt")
        XCTAssertThrowsError(try AdbParser.checkInstall(text)) { error in
            XCTAssertEqual(
                error as? DeviceActionError,
                .rejected("INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package com.isalab.atende signatures do not match newer version; ignoring!")
            )
        }
    }

    func testInstallSuccess() {
        XCTAssertNoThrow(try AdbParser.checkInstall("Performing Streamed Install\nSuccess\n"))
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter AdbParserTests`
Expected: build failure, `cannot find 'AdbParser' in scope`.

- [ ] **Step 4: Implement**

`Sources/LaunchdotCore/DeviceActions/Adb/AdbModels.swift`:

```swift
import Foundation

public enum AdbDeviceState: String, Sendable {
    case device
    case offline
    case unauthorized
    case unknown

    init(adbValue: String) {
        self = AdbDeviceState(rawValue: adbValue) ?? .unknown
    }

    var deviceState: DeviceState {
        self == .device ? .booted : .offline
    }
}

public struct AdbDevice: Identifiable, Hashable, Sendable {
    public static let emulatorSerialPrefix = "emulator-"

    public let serial: String
    public let state: AdbDeviceState
    public let model: String?
    public let product: String?
    public let transportID: String?

    public init(serial: String, state: AdbDeviceState, model: String? = nil, product: String? = nil, transportID: String? = nil) {
        self.serial = serial
        self.state = state
        self.model = model
        self.product = product
        self.transportID = transportID
    }

    public var id: String { serial }

    public var isEmulator: Bool { serial.hasPrefix(Self.emulatorSerialPrefix) }

    public var device: Device {
        Device(
            id: serial,
            name: model.map { $0.replacingOccurrences(of: "_", with: " ") } ?? serial,
            platform: .android,
            kind: isEmulator ? .emulator : .physical,
            state: state.deviceState
        )
    }
}

extension Device {
    var hasEmulatorSerial: Bool {
        kind == .emulator && id.hasPrefix(AdbDevice.emulatorSerialPrefix)
    }
}
```

`Sources/LaunchdotCore/DeviceActions/Adb/AdbParser.swift`:

```swift
import Foundation

public enum AdbParser {
    private static let deviceListHeader = "List of devices attached"
    private static let okLine = "OK"
    private static let errorPrefix = "Error:"
    private static let successMarker = "Success"
    private static let failureOpening = "Failure ["

    private enum Field: String {
        case model
        case product
        case transportID = "transport_id"
    }

    public static func devices(from text: String) -> [AdbDevice] {
        let lines = text.split(whereSeparator: \.isNewline).map { String($0) }
        guard let headerIndex = lines.firstIndex(where: { $0.hasPrefix(deviceListHeader) }) else { return [] }
        return lines[(headerIndex + 1)...].compactMap(device(from:))
    }

    public static func avdName(from text: String) -> String? {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && $0 != okLine }
    }

    public static func checkActivityStart(_ text: String) throws {
        guard let errorLine = text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix(errorPrefix) }) else { return }
        let message = errorLine.dropFirst(errorPrefix.count).trimmingCharacters(in: .whitespaces)
        throw DeviceActionError.rejected(message)
    }

    public static func checkInstall(_ text: String) throws {
        if let range = text.range(of: failureOpening) {
            let remainder = text[range.upperBound...]
            let reason = remainder.lastIndex(of: "]").map { String(remainder[..<$0]) } ?? String(remainder)
            throw DeviceActionError.rejected(reason.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard text.contains(successMarker) else {
            throw DeviceActionError.rejected(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private static func device(from line: String) -> AdbDevice? {
        let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.count >= 2 else { return nil }
        var properties: [Field: String] = [:]
        for token in tokens.dropFirst(2) {
            guard let separator = token.firstIndex(of: ":"), let field = Field(rawValue: String(token[..<separator])) else { continue }
            properties[field] = String(token[token.index(after: separator)...])
        }
        return AdbDevice(
            serial: tokens[0],
            state: AdbDeviceState(adbValue: tokens[1]),
            model: properties[.model],
            product: properties[.product],
            transportID: properties[.transportID]
        )
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter AdbParserTests`
Expected: `Executed 11 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions/Adb Tests/LaunchdotCoreTests/DeviceActions/AdbParserTests.swift Tests/LaunchdotCoreTests/Fixtures/DeviceActions
git commit -m "feat(devices): parse adb device lists and command results"
```

---

### Task 6: AdbClient

Command shapes from spec §6. Notes that matter:
- `adb emu geo fix` takes **longitude first, then latitude**.
- `adb shell` joins its arguments into one remote command line, so a deep link containing `&` must be single-quoted for the device shell.
- Screenshots use `exec-out screencap -p` with stdout streamed to the target file.
- Recording runs `screenrecord` on the device; stopping sends SIGINT to it with `pkill -2 screenrecord`, then the file is pulled and removed.
- Launchdot never runs `adb start-server` or `kill-server` (spec §11.6); the first `adb` call starts the server by itself.

**Files:**
- Create: `Sources/LaunchdotCore/DeviceActions/Adb/AdbClient.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/AdbClientTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class AdbClientTests: XCTestCase {
    private let serial = "emulator-5554"

    private func makeClient(_ runner: ScriptedCommandRunner) -> AdbClient {
        AdbClient(environment: [:], runner: runner, locator: .fake)
    }

    func testDevicesUsesLongFormat() async throws {
        let listing = try Fixture.text("adb-devices-l.txt")
        let runner = ScriptedCommandRunner { _ in .success(listing) }
        let devices = try await makeClient(runner).devices()
        XCTAssertEqual(devices.count, 4)
        XCTAssertEqual(runner.commandLines, ["adb devices -l"])
    }

    func testAvdNameOfRunningEmulator() async throws {
        let text = try Fixture.text("adb-emu-avd-name.txt")
        let runner = ScriptedCommandRunner { _ in .success(text) }
        let name = try await makeClient(runner).avdName(serial: serial)
        XCTAssertEqual(name, "Pixel_8_API_34")
        XCTAssertEqual(runner.commandLines, ["adb -s emulator-5554 emu avd name"])
    }

    func testKillEmulator() async throws {
        let runner = ScriptedCommandRunner()
        try await makeClient(runner).killEmulator(serial: serial)
        XCTAssertEqual(runner.commandLines, ["adb -s emulator-5554 emu kill"])
    }

    func testScreenshotStreamsToFile() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let runner = ScriptedCommandRunner { _ in .success(data: png) }
        try await makeClient(runner).screenshot(serial: serial, to: file)
        XCTAssertEqual(runner.commandLines, ["adb -s emulator-5554 exec-out screencap -p"])
        XCTAssertEqual(runner.invocations.value[0].standardOutputFile, file)
        XCTAssertEqual(try Data(contentsOf: file), png)
    }

    func testEmptyScreenshotIsRejected() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let runner = ScriptedCommandRunner { _ in .success(data: Data()) }
        do {
            try await makeClient(runner).screenshot(serial: serial, to: file)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .rejected("The device returned an empty screenshot."))
        }
    }

    func testScreenRecordingCommands() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        _ = try client.startScreenRecording(serial: serial, remotePath: "/sdcard/clip.mp4")
        try await client.stopScreenRecording(serial: serial)
        try await client.pull(serial: serial, remotePath: "/sdcard/clip.mp4", to: URL(fileURLWithPath: "/tmp/clip.mp4"))
        try await client.remove(serial: serial, remotePath: "/sdcard/clip.mp4")
        XCTAssertEqual(runner.commandLines, [
            "adb -s emulator-5554 shell screenrecord /sdcard/clip.mp4",
            "adb -s emulator-5554 shell pkill -2 screenrecord",
            "adb -s emulator-5554 pull /sdcard/clip.mp4 /tmp/clip.mp4",
            "adb -s emulator-5554 shell rm /sdcard/clip.mp4"
        ])
    }

    func testStopRecordingToleratesNothingToKill() async throws {
        let runner = ScriptedCommandRunner { _ in .failure(1, "") }
        try await makeClient(runner).stopScreenRecording(serial: serial)
    }

    func testDeepLinkIsQuotedForTheDeviceShell() async throws {
        let runner = ScriptedCommandRunner { _ in .success("Starting: Intent { act=android.intent.action.VIEW }") }
        try await makeClient(runner).openURL(serial: serial, url: URL(string: "https://isa.example/a?b=1&c=2")!)
        XCTAssertEqual(runner.commandLines, [
            "adb -s emulator-5554 shell am start -a android.intent.action.VIEW -d 'https://isa.example/a?b=1&c=2'"
        ])
    }

    func testDeepLinkThatResolvesNothingIsRejected() async throws {
        let text = try Fixture.text("am-start-failure.txt")
        let runner = ScriptedCommandRunner { _ in .success(text) }
        do {
            try await makeClient(runner).openURL(serial: serial, url: URL(string: "nope://x")!)
            XCTFail("Expected failure")
        } catch let error as DeviceActionError {
            guard case .rejected = error else { return XCTFail("Wrong error \(error)") }
        }
    }

    func testLocationSendsLongitudeFirst() async throws {
        let runner = ScriptedCommandRunner()
        try await makeClient(runner).setLocation(serial: serial, latitude: 37.7749, longitude: -122.4194)
        XCTAssertEqual(runner.commandLines, ["adb -s emulator-5554 emu geo fix -122.419400 37.774900"])
    }

    func testNightModeAndNetwork() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        try await client.setNightMode(serial: serial, dark: true)
        try await client.setNightMode(serial: serial, dark: false)
        try await client.setNetwork(serial: serial, enabled: false)
        try await client.setNetwork(serial: serial, enabled: true)
        XCTAssertEqual(runner.commandLines, [
            "adb -s emulator-5554 shell cmd uimode night yes",
            "adb -s emulator-5554 shell cmd uimode night no",
            "adb -s emulator-5554 shell svc wifi disable",
            "adb -s emulator-5554 shell svc data disable",
            "adb -s emulator-5554 shell svc wifi enable",
            "adb -s emulator-5554 shell svc data enable"
        ])
    }

    func testInstallAndLaunch() async throws {
        let runner = ScriptedCommandRunner { _ in .success("Performing Streamed Install\nSuccess\n") }
        let client = makeClient(runner)
        try await client.install(serial: serial, apkPath: "/tmp/app.apk")
        try await client.launch(serial: serial, package: "com.isalab.atende")
        XCTAssertEqual(runner.commandLines, [
            "adb -s emulator-5554 install -r /tmp/app.apk",
            "adb -s emulator-5554 shell monkey -p com.isalab.atende -c android.intent.category.LAUNCHER 1"
        ])
    }

    func testInstallFailureSurfacesThePackageManagerReason() async throws {
        let text = try Fixture.text("adb-install-failure.txt")
        let runner = ScriptedCommandRunner { _ in .failure(1, text) }
        do {
            try await makeClient(runner).install(serial: serial, apkPath: "/tmp/app.apk")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(
                error as? DeviceActionError,
                .rejected("INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package com.isalab.atende signatures do not match newer version; ignoring!")
            )
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter AdbClientTests`
Expected: build failure, `cannot find 'AdbClient' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/DeviceActions/Adb/AdbClient.swift`:

```swift
import Foundation

public struct AdbClient: Sendable {
    private static let viewAction = "android.intent.action.VIEW"
    private static let launcherCategory = "android.intent.category.LAUNCHER"

    let environment: [String: String]
    let invoker: ToolInvoker

    public init(environment: [String: String], runner: (any CommandRunner)? = nil, locator: ToolLocator? = nil) {
        self.environment = environment
        invoker = ToolInvoker(
            runner: runner ?? ProcessCommandRunner(environment: environment),
            locator: locator ?? ToolLocator(environment: environment)
        )
    }

    public func devices() async throws -> [AdbDevice] {
        let output = try await invoker.run(.adb, ["devices", "-l"])
        return AdbParser.devices(from: output.text)
    }

    public func avdName(serial: String) async throws -> String? {
        let output = try await adb(serial, "emu", "avd", "name")
        return AdbParser.avdName(from: output.text)
    }

    public func killEmulator(serial: String) async throws {
        try await adb(serial, "emu", "kill")
    }

    public func screenshot(serial: String, to file: URL) async throws {
        try await invoker.run(.adb, ["-s", serial, "exec-out", "screencap", "-p"], outputFile: file)
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0 else {
            throw DeviceActionError.rejected("The device returned an empty screenshot.")
        }
    }

    public func startScreenRecording(serial: String, remotePath: String) throws -> any RunningCommand {
        try invoker.start(.adb, ["-s", serial, "shell", "screenrecord", remotePath])
    }

    public func stopScreenRecording(serial: String) async throws {
        try await invoker.runAllowingFailure(.adb, ["-s", serial, "shell", "pkill", "-2", "screenrecord"])
    }

    public func pull(serial: String, remotePath: String, to file: URL) async throws {
        try await adb(serial, "pull", remotePath, file.path)
    }

    public func remove(serial: String, remotePath: String) async throws {
        try await adb(serial, "shell", "rm", remotePath)
    }

    public func openURL(serial: String, url: URL) async throws {
        let output = try await adb(
            serial, "shell", "am", "start", "-a", Self.viewAction, "-d", ShellQuoting.singleQuoted(url.absoluteString)
        )
        try AdbParser.checkActivityStart(output.text)
    }

    public func setLocation(serial: String, latitude: Double, longitude: Double) async throws {
        try await adb(serial, "emu", "geo", "fix", CoordinateFormatting.string(longitude), CoordinateFormatting.string(latitude))
    }

    public func setNightMode(serial: String, dark: Bool) async throws {
        try await adb(serial, "shell", "cmd", "uimode", "night", dark ? "yes" : "no")
    }

    public func setNetwork(serial: String, enabled: Bool) async throws {
        let verb = enabled ? "enable" : "disable"
        try await adb(serial, "shell", "svc", "wifi", verb)
        try await adb(serial, "shell", "svc", "data", verb)
    }

    public func install(serial: String, apkPath: String) async throws {
        let output = try await invoker.runAllowingFailure(.adb, ["-s", serial, "install", "-r", apkPath])
        try AdbParser.checkInstall(output.text + output.errorText)
    }

    public func launch(serial: String, package: String) async throws {
        try await adb(serial, "shell", "monkey", "-p", package, "-c", Self.launcherCategory, "1")
    }

    @discardableResult
    private func adb(_ serial: String, _ arguments: String...) async throws -> CommandOutput {
        try await invoker.run(.adb, ["-s", serial] + arguments)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter AdbClientTests`
Expected: `Executed 13 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions/Adb/AdbClient.swift Tests/LaunchdotCoreTests/DeviceActions/AdbClientTests.swift
git commit -m "feat(devices): add adb client for capture, links, location and install"
```

---

### Task 7: AVD parsing and AvdManagerClient

`avdmanager list avd` prints blocks of `Name:`/`Device:`/`Path:`/`Target:`/`Based on:` lines and, when some AVDs are broken, a trailing "could not be loaded" section that is ignored. System images come from `sdkmanager --list_installed` (rows `path | version | description | location`). `avdmanager create avd` asks whether to create a custom hardware profile, so `no` is sent on stdin. Launching uses the `emulator` binary directly; `-no-snapshot-load` is a cold boot, `-wipe-data` wipes. If the emulator process exits within 1.5 s the launch is reported as failed.

**Files:**
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/avdmanager-list-avd.txt`
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/sdkmanager-list-installed.txt`
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/avdmanager-list-device-compact.txt`
- Create: `Sources/LaunchdotCore/DeviceActions/Avd/AvdModels.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Avd/AvdParser.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Avd/AvdManagerClient.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/AvdParserTests.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/AvdManagerClientTests.swift`

- [ ] **Step 1: Write the fixtures**

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/avdmanager-list-avd.txt`:

```
Available Android Virtual Devices:
    Name: Pixel_8_API_34
  Device: pixel_8 (Google)
    Path: /Users/dev/.android/avd/Pixel_8_API_34.avd
  Target: Google APIs (Google Inc.)
          Based on: Android 14.0 ("UpsideDownCake") Tag/ABI: google_apis/arm64-v8a
  Sdcard: 512 MB
---------
    Name: Pixel_Tablet_API_35
  Device: pixel_tablet (Google)
    Path: /Users/dev/.android/avd/Pixel_Tablet_API_35.avd
  Target: Google Play (Google Inc.)
          Based on: Android 15.0 ("VanillaIceCream") Tag/ABI: google_apis_playstore/arm64-v8a
  Sdcard: 1024 MB
---------
The following Android Virtual Devices could not be loaded:
    Name: Broken_AVD
    Path: /Users/dev/.android/avd/Broken_AVD.avd
   Error: Missing system image for google_apis arm64-v8a Broken_AVD.
```

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/sdkmanager-list-installed.txt`:

```
Installed packages:
  Path                                                     | Version | Description                         | Location
  -------                                                  | ------- | -------                             | -------
  build-tools;34.0.0                                       | 34.0.0  | Android SDK Build-Tools 34          | build-tools/34.0.0
  emulator                                                 | 35.4.9  | Android Emulator                    | emulator
  platform-tools                                           | 35.0.2  | Android SDK Platform-Tools          | platform-tools
  platforms;android-34                                     | 3       | Android SDK Platform 34             | platforms/android-34
  system-images;android-34;google_apis;arm64-v8a           | 14      | Google APIs ARM 64 v8a System Image | system-images/android-34/google_apis/arm64-v8a
  system-images;android-35;google_apis_playstore;arm64-v8a | 9       | Google Play ARM 64 v8a System Image | system-images/android-35/google_apis_playstore/arm64-v8a
```

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/avdmanager-list-device-compact.txt`:

```
medium_phone
pixel_8
pixel_8_pro
pixel_tablet
Nexus 5
tv_1080p
```

- [ ] **Step 2: Write the failing tests**

`Tests/LaunchdotCoreTests/DeviceActions/AvdParserTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class AvdParserTests: XCTestCase {
    func testAvdsAreParsedAndBrokenOnesIgnored() throws {
        let avds = AvdParser.avds(from: try Fixture.text("avdmanager-list-avd.txt"))
        XCTAssertEqual(avds.map(\.name), ["Pixel_8_API_34", "Pixel_Tablet_API_35"])
    }

    func testAvdFields() throws {
        let avds = AvdParser.avds(from: try Fixture.text("avdmanager-list-avd.txt"))
        XCTAssertEqual(avds[0].deviceProfile, "pixel_8")
        XCTAssertEqual(avds[0].path, "/Users/dev/.android/avd/Pixel_8_API_34.avd")
        XCTAssertEqual(avds[0].target, "Google APIs (Google Inc.)")
        XCTAssertEqual(avds[0].tagABI, "google_apis/arm64-v8a")
        XCTAssertEqual(avds[1].tagABI, "google_apis_playstore/arm64-v8a")
    }

    func testAvdBecomesAnAvailableEmulatorDevice() throws {
        let avd = try XCTUnwrap(AvdParser.avds(from: try Fixture.text("avdmanager-list-avd.txt")).first)
        XCTAssertEqual(avd.device, Device(id: "Pixel_8_API_34", name: "Pixel 8 API 34", platform: .android, kind: .emulator, state: .available))
    }

    func testNoAvds() {
        XCTAssertEqual(AvdParser.avds(from: "Available Android Virtual Devices:\n"), [])
    }

    func testSystemImagesNewestApiFirst() throws {
        let images = AvdParser.systemImages(from: try Fixture.text("sdkmanager-list-installed.txt"))
        XCTAssertEqual(images.map(\.packageID), [
            "system-images;android-35;google_apis_playstore;arm64-v8a",
            "system-images;android-34;google_apis;arm64-v8a"
        ])
    }

    func testSystemImageFields() throws {
        let image = try XCTUnwrap(AvdParser.systemImages(from: try Fixture.text("sdkmanager-list-installed.txt")).last)
        XCTAssertEqual(image.apiLevel, "android-34")
        XCTAssertEqual(image.tag, "google_apis")
        XCTAssertEqual(image.abi, "arm64-v8a")
        XCTAssertEqual(image.description, "Google APIs ARM 64 v8a System Image")
    }

    func testDeviceProfilesOnePerLine() throws {
        let profiles = AvdParser.deviceProfiles(from: try Fixture.text("avdmanager-list-device-compact.txt"))
        XCTAssertEqual(profiles, ["medium_phone", "pixel_8", "pixel_8_pro", "pixel_tablet", "Nexus 5", "tv_1080p"])
    }
}
```

`Tests/LaunchdotCoreTests/DeviceActions/AvdManagerClientTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class AvdManagerClientTests: XCTestCase {
    private func makeClient(_ runner: ScriptedCommandRunner) -> AvdManagerClient {
        AvdManagerClient(environment: [:], runner: runner, locator: .fake)
    }

    func testListAvds() async throws {
        let text = try Fixture.text("avdmanager-list-avd.txt")
        let runner = ScriptedCommandRunner { _ in .success(text) }
        let avds = try await makeClient(runner).avds()
        XCTAssertEqual(avds.count, 2)
        XCTAssertEqual(runner.commandLines, ["avdmanager list avd"])
    }

    func testListSystemImagesAndProfiles() async throws {
        let installed = try Fixture.text("sdkmanager-list-installed.txt")
        let profiles = try Fixture.text("avdmanager-list-device-compact.txt")
        let runner = ScriptedCommandRunner { invocation in
            invocation.executable.lastPathComponent == "sdkmanager" ? .success(installed) : .success(profiles)
        }
        let client = makeClient(runner)
        let images = try await client.systemImages()
        let deviceProfiles = try await client.deviceProfiles()
        XCTAssertEqual(images.count, 2)
        XCTAssertEqual(deviceProfiles.count, 6)
        XCTAssertEqual(runner.commandLines, ["sdkmanager --list_installed", "avdmanager list device -c"])
    }

    func testCreateAnswersNoToTheHardwareProfilePrompt() async throws {
        let runner = ScriptedCommandRunner()
        try await makeClient(runner).create(name: "QA_Pixel", systemImagePackage: "system-images;android-34;google_apis;arm64-v8a", deviceProfile: "pixel_8")
        XCTAssertEqual(runner.commandLines, ["avdmanager create avd -n QA_Pixel -k system-images;android-34;google_apis;arm64-v8a -d pixel_8"])
        XCTAssertEqual(runner.invocations.value[0].standardInput, "no\n")
    }

    func testCreateRejectsInvalidNames() async {
        let runner = ScriptedCommandRunner()
        do {
            try await makeClient(runner).create(name: "bad name!", systemImagePackage: "x", deviceProfile: "y")
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .invalidName("bad name!"))
            XCTAssertTrue(runner.invocations.value.isEmpty)
        }
    }

    func testDelete() async throws {
        let runner = ScriptedCommandRunner()
        try await makeClient(runner).delete(name: "Pixel_8_API_34")
        XCTAssertEqual(runner.commandLines, ["avdmanager delete avd -n Pixel_8_API_34"])
    }

    func testLaunchVariants() async throws {
        let runner = ScriptedCommandRunner()
        let client = makeClient(runner)
        try await client.launch(name: "Pixel_8_API_34", coldBoot: false, wipeData: false)
        try await client.launch(name: "Pixel_8_API_34", coldBoot: true, wipeData: false)
        try await client.launch(name: "Pixel_8_API_34", coldBoot: false, wipeData: true)
        XCTAssertEqual(runner.commandLines, [
            "emulator -avd Pixel_8_API_34",
            "emulator -avd Pixel_8_API_34 -no-snapshot-load",
            "emulator -avd Pixel_8_API_34 -wipe-data"
        ])
        XCTAssertEqual(runner.started.value.count, 3)
    }

    func testLaunchReportsAnEmulatorThatDiesImmediately() async {
        let runner = ScriptedCommandRunner(startedEarlyExit: 1)
        do {
            try await makeClient(runner).launch(name: "Pixel_8_API_34", coldBoot: false, wipeData: false)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .emulatorExited(1))
        }
    }
}
```

- [ ] **Step 3: Run the tests to verify they fail**

Run: `swift test --filter AvdParserTests`
Expected: build failure, `cannot find 'AvdParser' in scope`.

- [ ] **Step 4: Implement models and parser**

`Sources/LaunchdotCore/DeviceActions/Avd/AvdModels.swift`:

```swift
import Foundation

public struct AvdInfo: Identifiable, Hashable, Sendable {
    public let name: String
    public let deviceProfile: String?
    public let path: String?
    public let target: String?
    public let tagABI: String?

    public init(name: String, deviceProfile: String? = nil, path: String? = nil, target: String? = nil, tagABI: String? = nil) {
        self.name = name
        self.deviceProfile = deviceProfile
        self.path = path
        self.target = target
        self.tagABI = tagABI
    }

    public var id: String { name }

    public var displayName: String { name.replacingOccurrences(of: "_", with: " ") }

    public var device: Device {
        Device(id: name, name: displayName, platform: .android, kind: .emulator, state: .available)
    }
}

public struct SystemImage: Identifiable, Hashable, Sendable {
    public let packageID: String
    public let apiLevel: String
    public let tag: String
    public let abi: String
    public let description: String

    public init(packageID: String, apiLevel: String, tag: String, abi: String, description: String) {
        self.packageID = packageID
        self.apiLevel = apiLevel
        self.tag = tag
        self.abi = abi
        self.description = description
    }

    public var id: String { packageID }
}
```

`Sources/LaunchdotCore/DeviceActions/Avd/AvdParser.swift`:

```swift
import Foundation

public enum AvdParser {
    private static let unloadableSectionMarker = "could not be loaded"
    private static let systemImagePrefix = "system-images;"
    private static let tagABIMarker = "Tag/ABI:"

    private enum AvdField: String {
        case name = "Name:"
        case device = "Device:"
        case path = "Path:"
        case target = "Target:"
        case basedOn = "Based on:"
    }

    public static func avds(from text: String) -> [AvdInfo] {
        var avds: [AvdInfo] = []
        var current: AvdBuilder?
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.contains(unloadableSectionMarker) { break }
            guard let (field, value) = matchField(in: line) else { continue }
            if field == .name {
                if let finished = current?.build() { avds.append(finished) }
                current = AvdBuilder(name: value)
            } else {
                current?.set(field, value)
            }
        }
        if let finished = current?.build() { avds.append(finished) }
        return avds
    }

    public static func systemImages(from text: String) -> [SystemImage] {
        text.split(whereSeparator: \.isNewline)
            .compactMap { systemImage(from: $0.trimmingCharacters(in: .whitespaces)) }
            .sorted { lhs, rhs in
                if lhs.apiLevel != rhs.apiLevel {
                    return lhs.apiLevel.compare(rhs.apiLevel, options: .numeric) == .orderedDescending
                }
                return lhs.tag < rhs.tag
            }
    }

    public static func deviceProfiles(from text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func matchField(in line: String) -> (AvdField, String)? {
        for candidate in [AvdField.name, .device, .path, .target, .basedOn] where line.hasPrefix(candidate.rawValue) {
            return (candidate, line.dropFirst(candidate.rawValue.count).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private static func systemImage(from line: String) -> SystemImage? {
        guard line.hasPrefix(systemImagePrefix) else { return nil }
        let columns = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard columns.count >= 3 else { return nil }
        let parts = columns[0].split(separator: ";").map(String.init)
        guard parts.count == 4 else { return nil }
        return SystemImage(packageID: columns[0], apiLevel: parts[1], tag: parts[2], abi: parts[3], description: columns[2])
    }

    private struct AvdBuilder {
        let name: String
        var deviceProfile: String?
        var path: String?
        var target: String?
        var tagABI: String?

        init(name: String) {
            self.name = name
        }

        mutating func set(_ field: AvdField, _ value: String) {
            switch field {
            case .name:
                break
            case .device:
                deviceProfile = value.split(separator: " ").first.map(String.init)
            case .path:
                path = value
            case .target:
                target = value
            case .basedOn:
                if let range = value.range(of: AvdParser.tagABIMarker) {
                    tagABI = value[range.upperBound...].trimmingCharacters(in: .whitespaces)
                }
            }
        }

        func build() -> AvdInfo {
            AvdInfo(name: name, deviceProfile: deviceProfile, path: path, target: target, tagABI: tagABI)
        }
    }
}
```

- [ ] **Step 5: Implement the client**

`Sources/LaunchdotCore/DeviceActions/Avd/AvdManagerClient.swift`:

```swift
import Foundation

public struct AvdManagerClient: Sendable {
    private static let earlyExitWindow: Duration = .milliseconds(1500)
    private static let hardwareProfileAnswer = "no\n"
    private static let validNamePattern = "^[A-Za-z0-9._-]+$"

    let environment: [String: String]
    let invoker: ToolInvoker

    public init(environment: [String: String], runner: (any CommandRunner)? = nil, locator: ToolLocator? = nil) {
        self.environment = environment
        invoker = ToolInvoker(
            runner: runner ?? ProcessCommandRunner(environment: environment),
            locator: locator ?? ToolLocator(environment: environment)
        )
    }

    public func avds() async throws -> [AvdInfo] {
        let output = try await invoker.run(.avdmanager, ["list", "avd"])
        return AvdParser.avds(from: output.text)
    }

    public func systemImages() async throws -> [SystemImage] {
        let output = try await invoker.run(.sdkmanager, ["--list_installed"])
        return AvdParser.systemImages(from: output.text)
    }

    public func deviceProfiles() async throws -> [String] {
        let output = try await invoker.run(.avdmanager, ["list", "device", "-c"])
        return AvdParser.deviceProfiles(from: output.text)
    }

    public func create(name: String, systemImagePackage: String, deviceProfile: String) async throws {
        guard name.range(of: Self.validNamePattern, options: .regularExpression) != nil else {
            throw DeviceActionError.invalidName(name)
        }
        try await invoker.run(
            .avdmanager,
            ["create", "avd", "-n", name, "-k", systemImagePackage, "-d", deviceProfile],
            input: Self.hardwareProfileAnswer
        )
    }

    public func delete(name: String) async throws {
        try await invoker.run(.avdmanager, ["delete", "avd", "-n", name])
    }

    public func launch(name: String, coldBoot: Bool, wipeData: Bool) async throws {
        var arguments = ["-avd", name]
        if coldBoot { arguments.append("-no-snapshot-load") }
        if wipeData { arguments.append("-wipe-data") }
        let running = try invoker.start(.emulator, arguments)
        if let code = await running.exitCode(within: Self.earlyExitWindow) {
            throw DeviceActionError.emulatorExited(code)
        }
    }
}
```

- [ ] **Step 6: Run the tests to verify they pass**

Run: `swift test --filter AvdParserTests && swift test --filter AvdManagerClientTests`
Expected: `Executed 7 tests, with 0 failures` then `Executed 7 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions/Avd Tests/LaunchdotCoreTests/DeviceActions/AvdParserTests.swift Tests/LaunchdotCoreTests/DeviceActions/AvdManagerClientTests.swift Tests/LaunchdotCoreTests/Fixtures/DeviceActions
git commit -m "feat(devices): add avdmanager client and emulator launch"
```

---

### Task 8: DeviceAction, support matrix, menu items and artifacts

`DeviceActionSupport` encodes the table in spec §6 literally, by device category. `DeviceMenuItem` is the UI-facing list (what the per-device menu can offer), combining the matrix with device state and whether a recording is running. `AppArtifact` classifies a dropped file by extension: `.apk` and `.aab` go to Android, `.app` to simulators and physical iPhones, `.ipa` to physical iPhones only.

**Files:**
- Create: `Sources/LaunchdotCore/DeviceActions/DeviceAction.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/DeviceActionSupport.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Install/AppArtifact.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/DeviceMenuItem.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/SupportMatrixTests.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/AppArtifactTests.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/DeviceMenuItemTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/DeviceActions/SupportMatrixTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class SupportMatrixTests: XCTestCase {
    private func supports(_ action: DeviceAction, _ device: Device) -> Bool {
        DeviceActionSupport.supports(action, on: device)
    }

    private func assertRow(
        _ action: DeviceAction,
        simulator: Bool,
        emulator: Bool,
        physicalAndroid: Bool,
        physicalIOS: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(supports(action, TestDevices.simulator), simulator, "simulator \(action)", file: file, line: line)
        XCTAssertEqual(supports(action, TestDevices.runningEmulator), emulator, "emulator \(action)", file: file, line: line)
        XCTAssertEqual(supports(action, TestDevices.androidPhone), physicalAndroid, "physical android \(action)", file: file, line: line)
        XCTAssertEqual(supports(action, TestDevices.iPhone), physicalIOS, "physical ios \(action)", file: file, line: line)
        XCTAssertFalse(supports(action, TestDevices.chrome), "web \(action)", file: file, line: line)
    }

    func testBootShutdownWipeDelete() {
        for action in [DeviceAction.boot, .shutdown, .wipe, .delete] {
            assertRow(action, simulator: true, emulator: true, physicalAndroid: false, physicalIOS: false)
        }
    }

    func testColdBootIsAndroidEmulatorOnly() {
        assertRow(.coldBoot, simulator: false, emulator: true, physicalAndroid: false, physicalIOS: false)
    }

    func testCaptureLinksAndAppearanceCoverAndroidPhones() {
        let link = URL(string: "myapp://home")!
        for action in [DeviceAction.screenshot, .startRecording, .stopRecording, .openDeepLink(link), .setAppearance(dark: true)] {
            assertRow(action, simulator: true, emulator: true, physicalAndroid: true, physicalIOS: false)
        }
    }

    func testLocationIsEmulatorAndSimulatorOnly() {
        assertRow(.setLocation(latitude: 1, longitude: 2), simulator: true, emulator: true, physicalAndroid: false, physicalIOS: false)
    }

    func testNetworkIsAndroidOnly() {
        assertRow(.setNetwork(enabled: false), simulator: false, emulator: true, physicalAndroid: true, physicalIOS: false)
    }

    func testInstallDependsOnTheArtifact() {
        assertRow(.install(URL(fileURLWithPath: "/tmp/app.apk")), simulator: false, emulator: true, physicalAndroid: true, physicalIOS: false)
        assertRow(.install(URL(fileURLWithPath: "/tmp/app.aab")), simulator: false, emulator: true, physicalAndroid: true, physicalIOS: false)
        assertRow(.install(URL(fileURLWithPath: "/tmp/Runner.app")), simulator: true, emulator: false, physicalAndroid: false, physicalIOS: true)
        assertRow(.install(URL(fileURLWithPath: "/tmp/Runner.ipa")), simulator: false, emulator: false, physicalAndroid: false, physicalIOS: true)
        assertRow(.install(URL(fileURLWithPath: "/tmp/notes.txt")), simulator: false, emulator: false, physicalAndroid: false, physicalIOS: false)
    }
}
```

`Tests/LaunchdotCoreTests/DeviceActions/AppArtifactTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class AppArtifactTests: XCTestCase {
    func testKindFromExtensionIsCaseInsensitive() {
        XCTAssertEqual(AppArtifact(url: URL(fileURLWithPath: "/tmp/a.APK"))?.kind, .apk)
        XCTAssertEqual(AppArtifact(url: URL(fileURLWithPath: "/tmp/a.aab"))?.kind, .aab)
        XCTAssertEqual(AppArtifact(url: URL(fileURLWithPath: "/tmp/Runner.app"))?.kind, .app)
        XCTAssertEqual(AppArtifact(url: URL(fileURLWithPath: "/tmp/App.ipa"))?.kind, .ipa)
        XCTAssertNil(AppArtifact(url: URL(fileURLWithPath: "/tmp/readme.txt")))
    }

    func testApkTargetsOnlyBootedAndroidDevices() throws {
        let apk = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/a.apk")))
        XCTAssertTrue(apk.isInstallable(on: TestDevices.androidPhone, bundletoolAvailable: false))
        XCTAssertTrue(apk.isInstallable(on: TestDevices.runningEmulator, bundletoolAvailable: false))
        XCTAssertFalse(apk.isInstallable(on: TestDevices.stoppedEmulator, bundletoolAvailable: false))
        XCTAssertFalse(apk.isInstallable(on: TestDevices.simulator, bundletoolAvailable: false))
    }

    func testAabNeedsBundletool() throws {
        let aab = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/a.aab")))
        XCTAssertFalse(aab.isInstallable(on: TestDevices.androidPhone, bundletoolAvailable: false))
        XCTAssertTrue(aab.isInstallable(on: TestDevices.androidPhone, bundletoolAvailable: true))
    }

    func testAppTargetsSimulatorsAndPhones() throws {
        let app = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/Runner.app")))
        XCTAssertTrue(app.isInstallable(on: TestDevices.simulator, bundletoolAvailable: false))
        XCTAssertTrue(app.isInstallable(on: TestDevices.iPhone, bundletoolAvailable: false))
        XCTAssertFalse(app.isInstallable(on: TestDevices.shutdownSimulator, bundletoolAvailable: false))
        XCTAssertFalse(app.isInstallable(on: TestDevices.androidPhone, bundletoolAvailable: false))
    }

    func testIpaTargetsOnlyPhysicalIPhones() throws {
        let ipa = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/App.ipa")))
        XCTAssertTrue(ipa.isInstallable(on: TestDevices.iPhone, bundletoolAvailable: false))
        XCTAssertFalse(ipa.isInstallable(on: TestDevices.simulator, bundletoolAvailable: false))
    }

    func testEligibleDevicesFiltersAndKeepsOrder() throws {
        let apk = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/a.apk")))
        let all = [TestDevices.simulator, TestDevices.androidPhone, TestDevices.stoppedEmulator, TestDevices.runningEmulator, TestDevices.chrome]
        XCTAssertEqual(apk.eligibleDevices(among: all, bundletoolAvailable: false).map(\.id), ["R5CT20ABCDE", "emulator-5554"])
    }
}
```

`Tests/LaunchdotCoreTests/DeviceActions/DeviceMenuItemTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class DeviceMenuItemTests: XCTestCase {
    private func available(on device: Device, recording: Bool = false) -> Set<DeviceMenuItem> {
        Set(DeviceMenuItem.allCases.filter { $0.isAvailable(on: device, isRecording: recording) })
    }

    func testBootedSimulator() {
        XCTAssertEqual(available(on: TestDevices.simulator), [
            .shutdown, .wipe, .delete, .screenshot, .startRecording, .openDeepLink, .setLocation,
            .lightMode, .darkMode, .install, .copyID, .copyName
        ])
    }

    func testShutdownSimulatorOffersBootAndMaintenanceOnly() {
        XCTAssertEqual(available(on: TestDevices.shutdownSimulator), [.boot, .wipe, .delete, .copyID, .copyName])
    }

    func testRunningEmulator() {
        XCTAssertEqual(available(on: TestDevices.runningEmulator), [
            .shutdown, .coldBoot, .wipe, .delete, .screenshot, .startRecording, .openDeepLink, .setLocation,
            .lightMode, .darkMode, .networkOn, .networkOff, .install, .copyID, .copyName
        ])
    }

    func testStoppedEmulator() {
        XCTAssertEqual(available(on: TestDevices.stoppedEmulator), [.boot, .coldBoot, .wipe, .delete, .copyID, .copyName])
    }

    func testPhysicalAndroid() {
        XCTAssertEqual(available(on: TestDevices.androidPhone), [
            .screenshot, .startRecording, .openDeepLink, .lightMode, .darkMode, .networkOn, .networkOff, .install, .copyID, .copyName
        ])
    }

    func testPhysicalIPhone() {
        XCTAssertEqual(available(on: TestDevices.iPhone), [.install, .copyID, .copyName])
    }

    func testRecordingSwapsStartForStop() {
        let items = available(on: TestDevices.simulator, recording: true)
        XCTAssertTrue(items.contains(.stopRecording))
        XCTAssertFalse(items.contains(.startRecording))
    }

    func testDestructiveItems() {
        XCTAssertEqual(Set(DeviceMenuItem.allCases.filter(\.isDestructive)), [.wipe, .delete])
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter SupportMatrixTests`
Expected: build failure, `cannot find 'DeviceActionSupport' in scope`.

- [ ] **Step 3: Implement the action types**

`Sources/LaunchdotCore/DeviceActions/DeviceAction.swift`:

```swift
import Foundation

public enum DeviceAction: Hashable, Sendable {
    case boot, shutdown, coldBoot, wipe, delete
    case screenshot, startRecording, stopRecording
    case openDeepLink(URL), setLocation(latitude: Double, longitude: Double)
    case setAppearance(dark: Bool), setNetwork(enabled: Bool)
    case install(URL)
}

public enum DeviceActionResult: Equatable, Sendable { case done, file(URL) }
```

`Sources/LaunchdotCore/DeviceActions/Install/AppArtifact.swift`:

```swift
import Foundation

public enum ArtifactKind: String, Sendable {
    case apk
    case aab
    case app
    case ipa
}

public struct AppArtifact: Hashable, Identifiable, Sendable {
    public let url: URL
    public let kind: ArtifactKind

    public init?(url: URL) {
        guard let kind = ArtifactKind(rawValue: url.pathExtension.lowercased()) else { return nil }
        self.url = url
        self.kind = kind
    }

    public var id: URL { url }

    public var displayName: String { url.lastPathComponent }

    public func isInstallable(on device: Device, bundletoolAvailable: Bool) -> Bool {
        guard device.state == .booted, DeviceActionSupport.supports(.install(url), on: device) else { return false }
        return kind != .aab || bundletoolAvailable
    }

    public func eligibleDevices(among devices: [Device], bundletoolAvailable: Bool) -> [Device] {
        devices.filter { isInstallable(on: $0, bundletoolAvailable: bundletoolAvailable) }
    }

    func canTarget(_ category: DeviceCategory) -> Bool {
        switch kind {
        case .apk, .aab: category == .emulator || category == .physicalAndroid
        case .app: category == .simulator || category == .physicalIOS
        case .ipa: category == .physicalIOS
        }
    }
}
```

`Sources/LaunchdotCore/DeviceActions/DeviceActionSupport.swift`:

```swift
import Foundation

enum DeviceCategory: Equatable {
    case simulator
    case emulator
    case physicalAndroid
    case physicalIOS
    case unsupported

    init(_ device: Device) {
        switch (device.platform, device.kind) {
        case (.ios, .simulator): self = .simulator
        case (.ios, .physical): self = .physicalIOS
        case (.android, .emulator): self = .emulator
        case (.android, .physical): self = .physicalAndroid
        default: self = .unsupported
        }
    }
}

public enum DeviceActionSupport {
    public static func supports(_ action: DeviceAction, on device: Device) -> Bool {
        let category = DeviceCategory(device)
        switch action {
        case .boot, .shutdown, .wipe, .delete, .setLocation:
            return category == .simulator || category == .emulator
        case .coldBoot:
            return category == .emulator
        case .screenshot, .startRecording, .stopRecording, .openDeepLink, .setAppearance:
            return category == .simulator || category == .emulator || category == .physicalAndroid
        case .setNetwork:
            return category == .emulator || category == .physicalAndroid
        case .install(let url):
            return AppArtifact(url: url)?.canTarget(category) ?? false
        }
    }
}
```

`Sources/LaunchdotCore/DeviceActions/DeviceMenuItem.swift`:

```swift
import Foundation

public enum DeviceMenuItem: CaseIterable, Hashable, Sendable {
    case boot, shutdown, coldBoot, wipe, delete
    case screenshot, startRecording, stopRecording
    case openDeepLink, setLocation
    case lightMode, darkMode
    case networkOn, networkOff
    case install
    case copyID, copyName

    private static let sampleDeepLink = URL(string: "https://launchdot.invalid")!
    private static let sampleAndroidArtifact = URL(fileURLWithPath: "/launchdot-sample.apk")
    private static let sampleAppleArtifact = URL(fileURLWithPath: "/launchdot-sample.app")

    public var title: String {
        switch self {
        case .boot: "Boot"
        case .shutdown: "Shut down"
        case .coldBoot: "Cold boot"
        case .wipe: "Wipe data"
        case .delete: "Delete"
        case .screenshot: "Screenshot"
        case .startRecording: "Start recording"
        case .stopRecording: "Stop recording"
        case .openDeepLink: "Open deep link…"
        case .setLocation: "Set location…"
        case .lightMode: "Light mode"
        case .darkMode: "Dark mode"
        case .networkOn: "Network on"
        case .networkOff: "Network off"
        case .install: "Install build…"
        case .copyID: "Copy ID"
        case .copyName: "Copy name"
        }
    }

    public var isDestructive: Bool {
        self == .wipe || self == .delete
    }

    public func representativeAction(for device: Device) -> DeviceAction? {
        switch self {
        case .boot: .boot
        case .shutdown: .shutdown
        case .coldBoot: .coldBoot
        case .wipe: .wipe
        case .delete: .delete
        case .screenshot: .screenshot
        case .startRecording: .startRecording
        case .stopRecording: .stopRecording
        case .openDeepLink: .openDeepLink(Self.sampleDeepLink)
        case .setLocation: .setLocation(latitude: 0, longitude: 0)
        case .lightMode: .setAppearance(dark: false)
        case .darkMode: .setAppearance(dark: true)
        case .networkOn: .setNetwork(enabled: true)
        case .networkOff: .setNetwork(enabled: false)
        case .install: .install(device.platform == .android ? Self.sampleAndroidArtifact : Self.sampleAppleArtifact)
        case .copyID, .copyName: nil
        }
    }

    public func isAvailable(on device: Device, isRecording: Bool) -> Bool {
        guard let action = representativeAction(for: device) else { return true }
        guard DeviceActionSupport.supports(action, on: device) else { return false }
        switch self {
        case .boot: return device.state != .booted
        case .shutdown: return device.state == .booted
        case .coldBoot, .wipe, .delete: return true
        case .startRecording: return device.state == .booted && !isRecording
        case .stopRecording: return isRecording
        case .screenshot, .openDeepLink, .setLocation, .lightMode, .darkMode, .networkOn, .networkOff, .install:
            return device.state == .booted
        case .copyID, .copyName: return true
        }
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter SupportMatrixTests && swift test --filter AppArtifactTests && swift test --filter DeviceMenuItemTests`
Expected: `Executed 6 tests, with 0 failures`, `Executed 6 tests, with 0 failures`, `Executed 8 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions Tests/LaunchdotCoreTests/DeviceActions
git commit -m "feat(devices): add action support matrix, menu items and build artifacts"
```

---

### Task 9: Install helpers (AppInspector, bundletool, devicectl)

"Launch after install" needs the bundle identifier (iOS) or package name (Android) of the artifact: a `.app` is read from its `Info.plist` into a typed `Decodable`; an `.ipa` through `unzip -p … Payload/*.app/Info.plist`; an `.apk` with `aapt2 dump packagename`; an `.aab` with `bundletool dump manifest --xpath`. `.aab` installs build a device-specific `.apks` set for the connected device and install it, passing the located `adb` explicitly. Physical iPhones use `xcrun devicectl`.

**Files:**
- Create: `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/Info.plist.xml`
- Create: `Sources/LaunchdotCore/DeviceActions/Install/AppInspector.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Install/BundletoolClient.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Install/DevicectlClient.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/AppInspectorTests.swift`

- [ ] **Step 1: Write the fixture**

`Tests/LaunchdotCoreTests/Fixtures/DeviceActions/Info.plist.xml`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>Runner</string>
	<key>CFBundleIdentifier</key>
	<string>com.isalab.atende.dev</string>
	<key>CFBundleName</key>
	<string>ISA Atende</string>
	<key>CFBundleShortVersionString</key>
	<string>2.14.0</string>
	<key>CFBundleVersion</key>
	<string>412</string>
	<key>UIRequiredDeviceCapabilities</key>
	<array>
		<string>arm64</string>
	</array>
</dict>
</plist>
```

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/DeviceActions/AppInspectorTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class AppInspectorTests: XCTestCase {
    private func invoker(_ runner: ScriptedCommandRunner) -> ToolInvoker {
        ToolInvoker(runner: runner, locator: .fake)
    }

    private func artifact(_ path: String) throws -> AppArtifact {
        try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: path)))
    }

    func testAppBundleIdentifierIsReadFromInfoPlist() async throws {
        let bundle = FileManager.default.temporaryDirectory.appendingPathComponent("Runner-\(UUID().uuidString).app")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: bundle) }
        try Fixture.data("Info.plist.xml").write(to: bundle.appendingPathComponent("Info.plist"))
        let inspector = AppInspector(invoker: invoker(ScriptedCommandRunner()))
        let identifier = try await inspector.identifier(of: try XCTUnwrap(AppArtifact(url: bundle)))
        XCTAssertEqual(identifier, "com.isalab.atende.dev")
    }

    func testAppWithoutInfoPlistThrows() async throws {
        let inspector = AppInspector(invoker: invoker(ScriptedCommandRunner()))
        do {
            _ = try await inspector.identifier(of: try artifact("/nonexistent/Runner.app"))
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("Info.plist"))
        }
    }

    func testIpaIdentifierComesFromUnzippedPlist() async throws {
        let plist = try Fixture.data("Info.plist.xml")
        let runner = ScriptedCommandRunner { _ in .success(data: plist) }
        let identifier = try await AppInspector(invoker: invoker(runner)).identifier(of: try artifact("/tmp/App.ipa"))
        XCTAssertEqual(identifier, "com.isalab.atende.dev")
        XCTAssertEqual(runner.commandLines, ["unzip -p /tmp/App.ipa Payload/*.app/Info.plist"])
    }

    func testApkPackageNameComesFromAapt2() async throws {
        let runner = ScriptedCommandRunner { _ in .success("com.isalab.atende\n") }
        let identifier = try await AppInspector(invoker: invoker(runner)).identifier(of: try artifact("/tmp/app.apk"))
        XCTAssertEqual(identifier, "com.isalab.atende")
        XCTAssertEqual(runner.commandLines, ["aapt2 dump packagename /tmp/app.apk"])
    }

    func testAabPackageNameComesFromBundletool() async throws {
        let runner = ScriptedCommandRunner { _ in .success("com.isalab.atende\n") }
        let identifier = try await AppInspector(invoker: invoker(runner)).identifier(of: try artifact("/tmp/app.aab"))
        XCTAssertEqual(identifier, "com.isalab.atende")
        XCTAssertEqual(runner.commandLines, ["bundletool dump manifest --bundle=/tmp/app.aab --xpath=/manifest/@package"])
    }

    func testEmptyPackageNameThrows() async throws {
        let runner = ScriptedCommandRunner { _ in .success("\n") }
        do {
            _ = try await AppInspector(invoker: invoker(runner)).identifier(of: try artifact("/tmp/app.apk"))
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .malformedOutput("package name"))
        }
    }

    func testBundletoolInstallBuildsThenInstallsAndPassesAdb() async throws {
        let runner = ScriptedCommandRunner()
        let directory = FileManager.default.temporaryDirectory
        try await BundletoolClient(invoker: invoker(runner)).install(bundle: URL(fileURLWithPath: "/tmp/app.aab"), serial: "R5CT20ABCDE", workDirectory: directory)
        let lines = runner.commandLines
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("bundletool build-apks --bundle=/tmp/app.aab --output=\(directory.path)/launchdot-"))
        XCTAssertTrue(lines[0].hasSuffix(".apks --connected-device --device-id=R5CT20ABCDE --overwrite --adb=/fake/bin/adb"))
        XCTAssertTrue(lines[1].hasPrefix("bundletool install-apks --apks=\(directory.path)/launchdot-"))
        XCTAssertTrue(lines[1].hasSuffix(".apks --device-id=R5CT20ABCDE --adb=/fake/bin/adb"))
    }

    func testDevicectlCommands() async throws {
        let runner = ScriptedCommandRunner()
        let client = DevicectlClient(invoker: invoker(runner))
        try await client.install(deviceID: "00008110-001A2B3C4D5E6F01", path: "/tmp/Runner.app")
        try await client.launch(deviceID: "00008110-001A2B3C4D5E6F01", bundleIdentifier: "com.isalab.atende.dev")
        XCTAssertEqual(runner.commandLines, [
            "xcrun devicectl device install app --device 00008110-001A2B3C4D5E6F01 /tmp/Runner.app",
            "xcrun devicectl device process launch --device 00008110-001A2B3C4D5E6F01 com.isalab.atende.dev"
        ])
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter AppInspectorTests`
Expected: build failure, `cannot find 'AppInspector' in scope`.

- [ ] **Step 4: Implement**

`Sources/LaunchdotCore/DeviceActions/Install/AppInspector.swift`:

```swift
import Foundation

private struct InfoPlist: Decodable {
    let bundleIdentifier: String

    private enum CodingKeys: String, CodingKey {
        case bundleIdentifier = "CFBundleIdentifier"
    }
}

struct AppInspector: Sendable {
    private static let infoPlistFileName = "Info.plist"
    private static let ipaInfoPlistPattern = "Payload/*.app/Info.plist"

    let invoker: ToolInvoker

    func identifier(of artifact: AppArtifact) async throws -> String {
        switch artifact.kind {
        case .app:
            guard let data = try? Data(contentsOf: artifact.url.appendingPathComponent(Self.infoPlistFileName)) else {
                throw DeviceActionError.malformedOutput(Self.infoPlistFileName)
            }
            return try Self.bundleIdentifier(fromPropertyList: data)
        case .ipa:
            let output = try await invoker.run(.unzip, ["-p", artifact.url.path, Self.ipaInfoPlistPattern])
            return try Self.bundleIdentifier(fromPropertyList: output.standardOutput)
        case .apk:
            let output = try await invoker.run(.aapt2, ["dump", "packagename", artifact.url.path])
            return try Self.packageName(from: output.text)
        case .aab:
            let output = try await invoker.run(.bundletool, ["dump", "manifest", "--bundle=\(artifact.url.path)", "--xpath=/manifest/@package"])
            return try Self.packageName(from: output.text)
        }
    }

    private static func bundleIdentifier(fromPropertyList data: Data) throws -> String {
        guard let plist = try? PropertyListDecoder().decode(InfoPlist.self, from: data) else {
            throw DeviceActionError.malformedOutput(infoPlistFileName)
        }
        return plist.bundleIdentifier
    }

    private static func packageName(from text: String) throws -> String {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw DeviceActionError.malformedOutput("package name") }
        return name
    }
}
```

`Sources/LaunchdotCore/DeviceActions/Install/BundletoolClient.swift`:

```swift
import Foundation

struct BundletoolClient: Sendable {
    let invoker: ToolInvoker

    func install(bundle: URL, serial: String, workDirectory: URL = FileManager.default.temporaryDirectory) async throws {
        let apkSet = workDirectory.appendingPathComponent("launchdot-\(UUID().uuidString).apks")
        defer { try? FileManager.default.removeItem(at: apkSet) }
        let adbArguments = invoker.locator.locate(.adb).map { ["--adb=\($0.path)"] } ?? []
        try await invoker.run(
            .bundletool,
            ["build-apks", "--bundle=\(bundle.path)", "--output=\(apkSet.path)", "--connected-device", "--device-id=\(serial)", "--overwrite"] + adbArguments
        )
        try await invoker.run(
            .bundletool,
            ["install-apks", "--apks=\(apkSet.path)", "--device-id=\(serial)"] + adbArguments
        )
    }
}
```

`Sources/LaunchdotCore/DeviceActions/Install/DevicectlClient.swift`:

```swift
import Foundation

struct DevicectlClient: Sendable {
    let invoker: ToolInvoker

    func install(deviceID: String, path: String) async throws {
        try await invoker.run(.xcrun, ["devicectl", "device", "install", "app", "--device", deviceID, path])
    }

    func launch(deviceID: String, bundleIdentifier: String) async throws {
        try await invoker.run(.xcrun, ["devicectl", "device", "process", "launch", "--device", deviceID, bundleIdentifier])
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter AppInspectorTests`
Expected: `Executed 8 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions/Install Tests/LaunchdotCoreTests/DeviceActions/AppInspectorTests.swift Tests/LaunchdotCoreTests/Fixtures/DeviceActions/Info.plist.xml
git commit -m "feat(devices): inspect artifacts and add bundletool and devicectl clients"
```

---

### Task 10: Output naming, recording registry and DeviceActionRunner (simulators)

`DeviceActionRunner` is a struct of clients; it owns no state except the shared `RecordingRegistry` (an actor keyed by device id, so a recording started from the panel can be stopped from the CLI later). Files land in `outputDirectory` as `Launchdot-<Screenshot|Recording>-<device>-<yyyyMMdd-HHmmss>.<png|mp4>`, with `-2`, `-3` appended on collision. Clipboard copying is deliberately not here: Core stays free of AppKit and the UI layer copies the returned file.

Platform branches live in extensions in separate files so each stays small; members they share are internal.

**Files:**
- Create: `Sources/LaunchdotCore/DeviceActions/OutputFileNamer.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/RecordingRegistry.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/DeviceActionRunner.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/DeviceActionRunner+Simulator.swift`
- Create: `Tests/LaunchdotCoreTests/DeviceActions/Support/RunnerHarness.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/OutputFileNamerTests.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/DeviceActionRunnerSimulatorTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/DeviceActions/OutputFileNamerTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class OutputFileNamerTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/Users/dev/Desktop", isDirectory: true)
    private let utc = TimeZone(identifier: "UTC")!

    func testScreenshotName() {
        let namer = OutputFileNamer(timeZone: utc, fileExists: { _ in false })
        let url = namer.fileURL(in: directory, kind: .screenshot, deviceName: "iPhone 16 Pro Max", date: RunnerHarness.fixedDate)
        XCTAssertEqual(url.path, "/Users/dev/Desktop/Launchdot-Screenshot-iPhone-16-Pro-Max-20261201-143005.png")
    }

    func testRecordingNameSanitizesPunctuation() {
        let namer = OutputFileNamer(timeZone: utc, fileExists: { _ in false })
        let url = namer.fileURL(in: directory, kind: .recording, deviceName: "iPad Pro 11-inch (M4)", date: RunnerHarness.fixedDate)
        XCTAssertEqual(url.lastPathComponent, "Launchdot-Recording-iPad-Pro-11-inch-M4-20261201-143005.mp4")
    }

    func testCollisionAppendsCounter() {
        let taken: Set<String> = [
            "/Users/dev/Desktop/Launchdot-Screenshot-Pixel-8-20261201-143005.png",
            "/Users/dev/Desktop/Launchdot-Screenshot-Pixel-8-20261201-143005-2.png"
        ]
        let namer = OutputFileNamer(timeZone: utc, fileExists: { taken.contains($0) })
        let url = namer.fileURL(in: directory, kind: .screenshot, deviceName: "Pixel 8", date: RunnerHarness.fixedDate)
        XCTAssertEqual(url.lastPathComponent, "Launchdot-Screenshot-Pixel-8-20261201-143005-3.png")
    }

    func testTimeZoneIsApplied() {
        let saoPaulo = TimeZone(identifier: "America/Sao_Paulo")!
        let namer = OutputFileNamer(timeZone: saoPaulo, fileExists: { _ in false })
        let url = namer.fileURL(in: directory, kind: .screenshot, deviceName: "Pixel", date: RunnerHarness.fixedDate)
        XCTAssertEqual(url.lastPathComponent, "Launchdot-Screenshot-Pixel-20261201-113005.png")
    }
}
```

`Tests/LaunchdotCoreTests/DeviceActions/Support/RunnerHarness.swift`:

```swift
import Foundation
@testable import LaunchdotCore

struct RunnerHarness {
    static let fixedDate: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 14, minute: 30, second: 5))!
    }()

    let runner: ScriptedCommandRunner
    let actions: DeviceActionRunner
    let outputDirectory: URL

    init(startedEarlyExit: Int32? = nil, responder: @escaping ScriptedCommandRunner.Responder = { _ in .success() }) {
        outputDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-actions-\(UUID().uuidString)", isDirectory: true)
        runner = ScriptedCommandRunner(startedEarlyExit: startedEarlyExit, responder)
        actions = DeviceActionRunner(
            simctl: SimctlClient(environment: [:], runner: runner, locator: .fake),
            adb: AdbClient(environment: [:], runner: runner, locator: .fake),
            avd: AvdManagerClient(environment: [:], runner: runner, locator: .fake),
            outputDirectory: outputDirectory,
            now: { RunnerHarness.fixedDate },
            timeZone: TimeZone(identifier: "UTC")!
        )
    }

    func file(_ name: String) -> URL {
        outputDirectory.appendingPathComponent(name)
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: outputDirectory)
    }
}
```

`Tests/LaunchdotCoreTests/DeviceActions/DeviceActionRunnerSimulatorTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class DeviceActionRunnerSimulatorTests: XCTestCase {
    private let simulator = TestDevices.simulator
    private var udid: String { simulator.id }

    private func makeHarness(_ responder: @escaping ScriptedCommandRunner.Responder = { _ in .success() }) -> RunnerHarness {
        let harness = RunnerHarness(responder: responder)
        addTeardownBlock { harness.cleanUp() }
        return harness
    }

    func testSupportsDelegatesToTheMatrix() {
        let harness = makeHarness()
        XCTAssertTrue(harness.actions.supports(.screenshot, on: simulator))
        XCTAssertFalse(harness.actions.supports(.setNetwork(enabled: true), on: simulator))
    }

    func testUnsupportedActionThrowsWithoutRunningAnything() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.setNetwork(enabled: true), on: simulator)
            XCTFail("Expected failure")
        } catch {
            guard case .unsupported(_, let name) = error as? DeviceActionError else { return XCTFail("Wrong error \(error)") }
            XCTAssertEqual(name, "iPhone 16")
        }
        XCTAssertTrue(harness.runner.invocations.value.isEmpty)
    }

    func testBootOpensTheSimulatorWindow() async throws {
        let harness = makeHarness()
        let result = try await harness.actions.perform(.boot, on: TestDevices.shutdownSimulator)
        XCTAssertEqual(result, .done)
        XCTAssertEqual(harness.runner.commandLines, [
            "xcrun simctl boot \(TestDevices.shutdownSimulator.id)",
            "open -a Simulator --args -CurrentDeviceUDID \(TestDevices.shutdownSimulator.id)"
        ])
    }

    func testBootSucceedsEvenWhenOpeningTheWindowFails() async throws {
        let harness = makeHarness { invocation in
            invocation.executable.lastPathComponent == "open" ? .failure(1, "no display") : .success()
        }
        let result = try await harness.actions.perform(.boot, on: TestDevices.shutdownSimulator)
        XCTAssertEqual(result, .done)
    }

    func testShutdown() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.shutdown, on: simulator)
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl shutdown \(udid)"])
    }

    func testWipeShutsDownThenErases() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.wipe, on: simulator)
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl shutdown \(udid)", "xcrun simctl erase \(udid)"])
    }

    func testDeleteShutsDownThenDeletes() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.delete, on: simulator)
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl shutdown \(udid)", "xcrun simctl delete \(udid)"])
    }

    func testScreenshotReturnsTheTimestampedFile() async throws {
        let harness = makeHarness()
        let result = try await harness.actions.perform(.screenshot, on: simulator)
        let expected = harness.file("Launchdot-Screenshot-iPhone-16-20261201-143005.png")
        XCTAssertEqual(result, .file(expected))
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl io \(udid) screenshot --type=png \(expected.path)"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: harness.outputDirectory.path))
    }

    func testRecordingStartThenStopInterruptsTheProcess() async throws {
        let harness = makeHarness()
        let expected = harness.file("Launchdot-Recording-iPhone-16-20261201-143005.mp4")

        let started = try await harness.actions.perform(.startRecording, on: simulator)
        XCTAssertEqual(started, .done)
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl io \(udid) recordVideo --codec=h264 --force \(expected.path)"])

        let stopped = try await harness.actions.perform(.stopRecording, on: simulator)
        XCTAssertEqual(stopped, .file(expected))
        XCTAssertEqual(harness.runner.started.value[0].interruptCount.value, 1)
    }

    func testStartingTwiceIsRejected() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.startRecording, on: simulator)
        do {
            _ = try await harness.actions.perform(.startRecording, on: simulator)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .alreadyRecording)
        }
        XCTAssertEqual(harness.runner.started.value.count, 1)
    }

    func testStoppingWithoutStartingIsRejected() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.stopRecording, on: simulator)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .notRecording)
        }
    }

    func testLinkLocationAppearanceInstall() async throws {
        let harness = makeHarness()
        let actions = harness.actions
        _ = try await actions.perform(.openDeepLink(URL(string: "isaatende://agenda")!), on: simulator)
        _ = try await actions.perform(.setLocation(latitude: -23.5505, longitude: -46.6333), on: simulator)
        _ = try await actions.perform(.setAppearance(dark: true), on: simulator)
        _ = try await actions.perform(.install(URL(fileURLWithPath: "/tmp/Runner.app")), on: simulator)
        XCTAssertEqual(harness.runner.commandLines, [
            "xcrun simctl openurl \(udid) isaatende://agenda",
            "xcrun simctl location \(udid) set -23.550500,-46.633300",
            "xcrun simctl ui \(udid) appearance dark",
            "xcrun simctl install \(udid) /tmp/Runner.app"
        ])
    }

    func testToolFailureSurfaces() async {
        let harness = makeHarness { _ in .failure(1, "Invalid device state") }
        do {
            _ = try await harness.actions.perform(.setAppearance(dark: true), on: simulator)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .commandFailed(tool: .xcrun, exitCode: 1, message: "Invalid device state"))
        }
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter OutputFileNamerTests`
Expected: build failure, `cannot find 'OutputFileNamer' in scope`.

- [ ] **Step 3: Implement naming and registry**

`Sources/LaunchdotCore/DeviceActions/OutputFileNamer.swift`:

```swift
import Foundation

enum OutputKind {
    case screenshot
    case recording

    var label: String {
        switch self {
        case .screenshot: "Screenshot"
        case .recording: "Recording"
        }
    }

    var fileExtension: String {
        switch self {
        case .screenshot: "png"
        case .recording: "mp4"
        }
    }
}

struct OutputFileNamer: Sendable {
    private static let timestampFormat = "yyyyMMdd-HHmmss"
    private static let firstCollisionSuffix = 2

    private let timeZone: TimeZone
    private let fileExists: @Sendable (String) -> Bool

    init(
        timeZone: TimeZone = .current,
        fileExists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) {
        self.timeZone = timeZone
        self.fileExists = fileExists
    }

    func fileURL(in directory: URL, kind: OutputKind, deviceName: String, date: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = Self.timestampFormat
        let base = "Launchdot-\(kind.label)-\(Self.sanitized(deviceName))-\(formatter.string(from: date))"
        var candidate = directory.appendingPathComponent("\(base).\(kind.fileExtension)")
        var suffix = Self.firstCollisionSuffix
        while fileExists(candidate.path) {
            candidate = directory.appendingPathComponent("\(base)-\(suffix).\(kind.fileExtension)")
            suffix += 1
        }
        return candidate
    }

    static func sanitized(_ name: String) -> String {
        let mapped = name.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" }
        return String(mapped).split(separator: "-").joined(separator: "-")
    }
}
```

`Sources/LaunchdotCore/DeviceActions/RecordingRegistry.swift`:

```swift
import Foundation

struct ActiveRecording: Sendable {
    let command: any RunningCommand
    let localFile: URL
    let remoteFile: String?
}

public actor RecordingRegistry {
    private var recordings: [String: ActiveRecording] = [:]

    public init() {}

    public func isRecording(_ deviceID: String) -> Bool {
        recordings[deviceID] != nil
    }

    func begin(_ deviceID: String, _ recording: ActiveRecording) {
        recordings[deviceID] = recording
    }

    func end(_ deviceID: String) throws -> ActiveRecording {
        guard let recording = recordings.removeValue(forKey: deviceID) else {
            throw DeviceActionError.notRecording
        }
        return recording
    }
}
```

- [ ] **Step 4: Implement the runner and the simulator branch**

`Sources/LaunchdotCore/DeviceActions/DeviceActionRunner.swift`:

```swift
import Foundation

public struct DeviceActionRunner: Sendable {
    static let recordingStopTimeout: Duration = .seconds(10)

    let simctl: SimctlClient
    let adb: AdbClient
    let avd: AvdManagerClient
    let outputDirectory: URL
    let recordings: RecordingRegistry
    let namer: OutputFileNamer
    let now: @Sendable () -> Date
    let bundletool: BundletoolClient
    let devicectl: DevicectlClient
    let inspector: AppInspector

    public init(
        simctl: SimctlClient,
        adb: AdbClient,
        avd: AvdManagerClient,
        outputDirectory: URL,
        recordings: RecordingRegistry = RecordingRegistry(),
        now: @escaping @Sendable () -> Date = { Date() },
        timeZone: TimeZone = .current
    ) {
        self.simctl = simctl
        self.adb = adb
        self.avd = avd
        self.outputDirectory = outputDirectory
        self.recordings = recordings
        self.now = now
        namer = OutputFileNamer(timeZone: timeZone)
        bundletool = BundletoolClient(invoker: adb.invoker)
        devicectl = DevicectlClient(invoker: adb.invoker)
        inspector = AppInspector(invoker: adb.invoker)
    }

    public func supports(_ action: DeviceAction, on device: Device) -> Bool {
        DeviceActionSupport.supports(action, on: device)
    }

    public func perform(_ action: DeviceAction, on device: Device) async throws -> DeviceActionResult {
        guard supports(action, on: device) else { throw unsupported(action, device) }
        switch DeviceCategory(device) {
        case .simulator:
            return try await performOnSimulator(action, device)
        case .emulator, .physicalAndroid:
            return try await performOnAndroid(action, device)
        case .physicalIOS:
            return try await performOnPhysicalIOS(action, device)
        case .unsupported:
            throw unsupported(action, device)
        }
    }

    func unsupported(_ action: DeviceAction, _ device: Device) -> DeviceActionError {
        .unsupported(action: String(describing: action), device: device.name)
    }

    func outputFile(_ kind: OutputKind, for device: Device) throws -> URL {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        return namer.fileURL(in: outputDirectory, kind: kind, deviceName: device.name, date: now())
    }

    func beginRecording(on device: Device, start: (URL) throws -> ActiveRecording) async throws {
        guard await !recordings.isRecording(device.id) else { throw DeviceActionError.alreadyRecording }
        let file = try outputFile(.recording, for: device)
        let recording = try start(file)
        await recordings.begin(device.id, recording)
    }

    func finishRecording(on device: Device) async throws -> URL {
        let recording = try await recordings.end(device.id)
        if let remoteFile = recording.remoteFile {
            try await adb.stopScreenRecording(serial: device.id)
            await waitForRecordingToEnd(recording.command)
            try await adb.pull(serial: device.id, remotePath: remoteFile, to: recording.localFile)
            try? await adb.remove(serial: device.id, remotePath: remoteFile)
        } else {
            recording.command.interrupt()
            await waitForRecordingToEnd(recording.command)
        }
        return recording.localFile
    }

    private func waitForRecordingToEnd(_ command: any RunningCommand) async {
        if await command.exitCode(within: Self.recordingStopTimeout) == nil {
            command.terminate()
        }
    }
}
```

`Sources/LaunchdotCore/DeviceActions/DeviceActionRunner+Simulator.swift`:

```swift
import Foundation

extension DeviceActionRunner {
    func performOnSimulator(_ action: DeviceAction, _ device: Device) async throws -> DeviceActionResult {
        let udid = device.id
        switch action {
        case .boot:
            try await simctl.boot(udid: udid)
            try? await simctl.openSimulatorApp(udid: udid)
        case .shutdown:
            try await simctl.shutdown(udid: udid)
        case .wipe:
            try await simctl.shutdown(udid: udid)
            try await simctl.erase(udid: udid)
        case .delete:
            try await simctl.shutdown(udid: udid)
            try await simctl.delete(udid: udid)
        case .screenshot:
            let file = try outputFile(.screenshot, for: device)
            try await simctl.screenshot(udid: udid, to: file)
            return .file(file)
        case .startRecording:
            try await beginRecording(on: device) { file in
                ActiveRecording(command: try simctl.startRecording(udid: udid, to: file), localFile: file, remoteFile: nil)
            }
        case .stopRecording:
            return .file(try await finishRecording(on: device))
        case .openDeepLink(let url):
            try await simctl.openURL(udid: udid, url: url)
        case .setLocation(let latitude, let longitude):
            try await simctl.setLocation(udid: udid, latitude: latitude, longitude: longitude)
        case .setAppearance(let dark):
            try await simctl.setAppearance(udid: udid, dark: dark)
        case .install(let url):
            try await simctl.install(udid: udid, appPath: url.path)
        case .coldBoot, .setNetwork:
            throw unsupported(action, device)
        }
        return .done
    }
}
```

`performOnAndroid` and `performOnPhysicalIOS` are added in Tasks 11 and 12; until then add temporary stubs so this task compiles. Append to the same file:

```swift
extension DeviceActionRunner {
    func performOnAndroid(_ action: DeviceAction, _ device: Device) async throws -> DeviceActionResult {
        throw unsupported(action, device)
    }

    func performOnPhysicalIOS(_ action: DeviceAction, _ device: Device) async throws -> DeviceActionResult {
        throw unsupported(action, device)
    }
}
```

Tasks 11 and 12 delete these stubs when they add the real implementations.

- [ ] **Step 5: Run the tests to verify they pass**

Run: `swift test --filter OutputFileNamerTests && swift test --filter DeviceActionRunnerSimulatorTests`
Expected: `Executed 4 tests, with 0 failures` then `Executed 13 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions Tests/LaunchdotCoreTests/DeviceActions
git commit -m "feat(devices): add action runner with simulator actions and recording registry"
```

---

### Task 11: DeviceActionRunner for Android

Android emulators have two identities. A running one is an adb serial (`emulator-5554`); a stopped one is an AVD name (`Pixel_8_API_34`), as produced by `AvdInfo.device`. `Device.hasEmulatorSerial` tells them apart. Cold boot, wipe and delete need the AVD name, so for a running emulator the runner asks `adb emu avd name`, kills the emulator with `adb emu kill`, waits until the serial leaves `adb devices`, and only then calls `emulator`/`avdmanager`. Physical phones use their serial for every supported action.

**Files:**
- Create: `Sources/LaunchdotCore/DeviceActions/DeviceActionRunner+Android.swift`
- Modify: `Sources/LaunchdotCore/DeviceActions/DeviceActionRunner+Simulator.swift` (delete the temporary `performOnAndroid` stub)
- Test: `Tests/LaunchdotCoreTests/DeviceActions/DeviceActionRunnerAndroidTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

private let runningListing = """
List of devices attached
emulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:1


"""

private let emptyListing = "List of devices attached\n\n"

final class DeviceActionRunnerAndroidTests: XCTestCase {
    private let phone = TestDevices.androidPhone
    private let running = TestDevices.runningEmulator
    private let stopped = TestDevices.stoppedEmulator

    private func makeHarness(
        startedEarlyExit: Int32? = nil,
        _ responder: @escaping ScriptedCommandRunner.Responder = { _ in .success() }
    ) -> RunnerHarness {
        let harness = RunnerHarness(startedEarlyExit: startedEarlyExit, responder: responder)
        addTeardownBlock { harness.cleanUp() }
        return harness
    }

    func testScreenshotWritesTheFileThroughExecOut() async throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let harness = makeHarness { _ in .success(data: png) }
        let result = try await harness.actions.perform(.screenshot, on: running)
        let expected = harness.file("Launchdot-Screenshot-Pixel-8-20261201-143005.png")
        XCTAssertEqual(result, .file(expected))
        XCTAssertEqual(harness.runner.commandLines, ["adb -s emulator-5554 exec-out screencap -p"])
        XCTAssertEqual(try Data(contentsOf: expected), png)
    }

    func testPhoneActionsUseTheSerial() async throws {
        let harness = makeHarness { _ in .success("Starting: Intent { }") }
        let actions = harness.actions
        _ = try await actions.perform(.openDeepLink(URL(string: "isaatende://agenda")!), on: phone)
        _ = try await actions.perform(.setAppearance(dark: true), on: phone)
        _ = try await actions.perform(.setNetwork(enabled: false), on: phone)
        XCTAssertEqual(harness.runner.commandLines, [
            "adb -s R5CT20ABCDE shell am start -a android.intent.action.VIEW -d 'isaatende://agenda'",
            "adb -s R5CT20ABCDE shell cmd uimode night yes",
            "adb -s R5CT20ABCDE shell svc wifi disable",
            "adb -s R5CT20ABCDE shell svc data disable"
        ])
    }

    func testLocationOnEmulator() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.setLocation(latitude: 37.7749, longitude: -122.4194), on: running)
        XCTAssertEqual(harness.runner.commandLines, ["adb -s emulator-5554 emu geo fix -122.419400 37.774900"])
    }

    func testLocationOnPhoneIsUnsupported() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.setLocation(latitude: 1, longitude: 2), on: phone)
            XCTFail("Expected failure")
        } catch {
            guard case .unsupported = error as? DeviceActionError else { return XCTFail("Wrong error \(error)") }
        }
    }

    func testBootLaunchesTheStoppedAvd() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.boot, on: stopped)
        XCTAssertEqual(harness.runner.commandLines, ["emulator -avd Pixel_8_API_34"])
    }

    func testBootOfARunningEmulatorIsRejected() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.boot, on: running)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .invalidState("Pixel 8 is already running."))
        }
        XCTAssertTrue(harness.runner.invocations.value.isEmpty)
    }

    func testBootReportsAnEmulatorThatExitsImmediately() async {
        let harness = makeHarness(startedEarlyExit: 1)
        do {
            _ = try await harness.actions.perform(.boot, on: stopped)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .emulatorExited(1))
        }
    }

    func testShutdownKillsTheRunningEmulator() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.shutdown, on: running)
        XCTAssertEqual(harness.runner.commandLines, ["adb -s emulator-5554 emu kill"])
    }

    func testShutdownOfAStoppedAvdIsRejected() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.shutdown, on: stopped)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .invalidState("Pixel 8 API 34 is not running."))
        }
    }

    func testColdBootOfARunningEmulatorKillsWaitsThenRelaunches() async throws {
        let killed = LockedValue(false)
        let harness = makeHarness { invocation in
            switch invocation.commandLine {
            case "adb -s emulator-5554 emu avd name":
                return .success("Pixel_8_API_34\r\nOK\r\n")
            case "adb -s emulator-5554 emu kill":
                killed.mutate { $0 = true }
                return .success("OK: killing emulator, bye bye\r\nOK\r\n")
            case "adb devices -l":
                return .success(killed.value ? emptyListing : runningListing)
            default:
                return .success()
            }
        }
        _ = try await harness.actions.perform(.coldBoot, on: running)
        XCTAssertEqual(harness.runner.commandLines, [
            "adb -s emulator-5554 emu avd name",
            "adb -s emulator-5554 emu kill",
            "adb devices -l",
            "emulator -avd Pixel_8_API_34 -no-snapshot-load"
        ])
    }

    func testColdBootOfAStoppedAvdSkipsTheKill() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.coldBoot, on: stopped)
        XCTAssertEqual(harness.runner.commandLines, ["emulator -avd Pixel_8_API_34 -no-snapshot-load"])
    }

    func testWipeUsesWipeDataFlag() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.wipe, on: stopped)
        XCTAssertEqual(harness.runner.commandLines, ["emulator -avd Pixel_8_API_34 -wipe-data"])
    }

    func testDeleteOfAStoppedAvd() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.delete, on: stopped)
        XCTAssertEqual(harness.runner.commandLines, ["avdmanager delete avd -n Pixel_8_API_34"])
    }

    func testDeleteOfARunningEmulatorStopsItFirst() async throws {
        let killed = LockedValue(false)
        let harness = makeHarness { invocation in
            switch invocation.commandLine {
            case "adb -s emulator-5554 emu avd name":
                return .success("Pixel_8_API_34\r\nOK\r\n")
            case "adb -s emulator-5554 emu kill":
                killed.mutate { $0 = true }
                return .success("OK\r\n")
            case "adb devices -l":
                return .success(killed.value ? emptyListing : runningListing)
            default:
                return .success()
            }
        }
        _ = try await harness.actions.perform(.delete, on: running)
        XCTAssertEqual(harness.runner.commandLines.last, "avdmanager delete avd -n Pixel_8_API_34")
    }

    func testRecordingRecordsOnDevicePullsAndCleansUp() async throws {
        let harness = makeHarness()
        let local = harness.file("Launchdot-Recording-Galaxy-A54-20261201-143005.mp4")
        let remote = "/sdcard/Launchdot-Recording-Galaxy-A54-20261201-143005.mp4"

        let started = try await harness.actions.perform(.startRecording, on: phone)
        XCTAssertEqual(started, .done)
        XCTAssertEqual(harness.runner.commandLines, ["adb -s R5CT20ABCDE shell screenrecord \(remote)"])

        let stopped = try await harness.actions.perform(.stopRecording, on: phone)
        XCTAssertEqual(stopped, .file(local))
        XCTAssertEqual(Array(harness.runner.commandLines.dropFirst()), [
            "adb -s R5CT20ABCDE shell pkill -2 screenrecord",
            "adb -s R5CT20ABCDE pull \(remote) \(local.path)",
            "adb -s R5CT20ABCDE shell rm \(remote)"
        ])
    }

    func testInstallApkUsesAdb() async throws {
        let harness = makeHarness { _ in .success("Performing Streamed Install\nSuccess\n") }
        _ = try await harness.actions.perform(.install(URL(fileURLWithPath: "/tmp/app.apk")), on: phone)
        XCTAssertEqual(harness.runner.commandLines, ["adb -s R5CT20ABCDE install -r /tmp/app.apk"])
    }

    func testInstallAabUsesBundletool() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.install(URL(fileURLWithPath: "/tmp/app.aab")), on: running)
        let lines = harness.runner.commandLines
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasPrefix("bundletool build-apks --bundle=/tmp/app.aab"))
        XCTAssertTrue(lines[0].contains("--device-id=emulator-5554"))
        XCTAssertTrue(lines[1].hasPrefix("bundletool install-apks"))
    }

    func testInstallingAnIosArtifactOnAndroidIsUnsupported() async {
        let harness = makeHarness()
        do {
            _ = try await harness.actions.perform(.install(URL(fileURLWithPath: "/tmp/Runner.app")), on: phone)
            XCTFail("Expected failure")
        } catch {
            guard case .unsupported = error as? DeviceActionError else { return XCTFail("Wrong error \(error)") }
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DeviceActionRunnerAndroidTests`
Expected: failures, since the temporary stub throws `unsupported` for every Android action (for example `testBootLaunchesTheStoppedAvd` fails with `unsupported`).

- [ ] **Step 3: Implement the Android branch**

Delete the temporary `performOnAndroid` stub from `DeviceActionRunner+Simulator.swift` (keep the `performOnPhysicalIOS` stub). Create `Sources/LaunchdotCore/DeviceActions/DeviceActionRunner+Android.swift`:

```swift
import Foundation

extension DeviceActionRunner {
    static let emulatorShutdownTimeout: Duration = .seconds(20)
    static let emulatorPollInterval: Duration = .milliseconds(500)

    func performOnAndroid(_ action: DeviceAction, _ device: Device) async throws -> DeviceActionResult {
        let serial = device.id
        switch action {
        case .boot:
            guard !device.hasEmulatorSerial else {
                throw DeviceActionError.invalidState("\(device.name) is already running.")
            }
            try await avd.launch(name: device.id, coldBoot: false, wipeData: false)
        case .shutdown:
            guard device.hasEmulatorSerial else {
                throw DeviceActionError.invalidState("\(device.name) is not running.")
            }
            try await adb.killEmulator(serial: serial)
        case .coldBoot:
            try await relaunchEmulator(device, coldBoot: true, wipeData: false)
        case .wipe:
            try await relaunchEmulator(device, coldBoot: false, wipeData: true)
        case .delete:
            let name = try await stopEmulatorIfRunning(device)
            try await avd.delete(name: name)
        case .screenshot:
            let file = try outputFile(.screenshot, for: device)
            try await adb.screenshot(serial: serial, to: file)
            return .file(file)
        case .startRecording:
            try await beginRecording(on: device) { file in
                let remoteFile = "/sdcard/\(file.deletingPathExtension().lastPathComponent).mp4"
                return ActiveRecording(
                    command: try adb.startScreenRecording(serial: serial, remotePath: remoteFile),
                    localFile: file,
                    remoteFile: remoteFile
                )
            }
        case .stopRecording:
            return .file(try await finishRecording(on: device))
        case .openDeepLink(let url):
            try await adb.openURL(serial: serial, url: url)
        case .setLocation(let latitude, let longitude):
            try await adb.setLocation(serial: serial, latitude: latitude, longitude: longitude)
        case .setAppearance(let dark):
            try await adb.setNightMode(serial: serial, dark: dark)
        case .setNetwork(let enabled):
            try await adb.setNetwork(serial: serial, enabled: enabled)
        case .install(let url):
            try await installOnAndroid(url, serial: serial)
        }
        return .done
    }

    private func installOnAndroid(_ url: URL, serial: String) async throws {
        guard let artifact = AppArtifact(url: url) else {
            throw DeviceActionError.unsupportedArtifact(url.lastPathComponent)
        }
        switch artifact.kind {
        case .apk:
            try await adb.install(serial: serial, apkPath: url.path)
        case .aab:
            try await bundletool.install(bundle: url, serial: serial)
        case .app, .ipa:
            throw DeviceActionError.unsupportedArtifact(url.lastPathComponent)
        }
    }

    private func relaunchEmulator(_ device: Device, coldBoot: Bool, wipeData: Bool) async throws {
        let name = try await stopEmulatorIfRunning(device)
        try await avd.launch(name: name, coldBoot: coldBoot, wipeData: wipeData)
    }

    private func stopEmulatorIfRunning(_ device: Device) async throws -> String {
        guard device.hasEmulatorSerial else { return device.id }
        guard let name = try await adb.avdName(serial: device.id) else {
            throw DeviceActionError.malformedOutput("adb emu avd name")
        }
        try await adb.killEmulator(serial: device.id)
        try await waitUntilGone(serial: device.id)
        return name
    }

    private func waitUntilGone(serial: String) async throws {
        let deadline = ContinuousClock.now + Self.emulatorShutdownTimeout
        while try await adb.devices().contains(where: { $0.serial == serial }) {
            if ContinuousClock.now >= deadline {
                throw DeviceActionError.invalidState("Emulator \(serial) did not shut down in time.")
            }
            try await Task.sleep(for: Self.emulatorPollInterval)
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter DeviceActionRunnerAndroidTests`
Expected: `Executed 18 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions Tests/LaunchdotCoreTests/DeviceActions/DeviceActionRunnerAndroidTests.swift
git commit -m "feat(devices): add android emulator and phone actions"
```

---

### Task 12: Physical iOS, launch after install, InstallCoordinator and DeviceToolbox

`launchInstalled` is an addition to the contract's `DeviceActionRunner` (the contract has no launch action): it resolves the bundle identifier or package name and launches through `simctl launch`, `devicectl device process launch` or `adb shell monkey`. `InstallCoordinator` installs and, when asked, launches; a launch failure after a successful install is reported as an outcome, not thrown, because the install worked. `DeviceToolbox` builds the three clients over one runner and one locator, and hands out `DeviceActionRunner`s that share one `RecordingRegistry` (so the output folder can change between a recording start and stop).

**Files:**
- Create: `Sources/LaunchdotCore/DeviceActions/DeviceActionRunner+Install.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/Install/InstallCoordinator.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/DeviceToolbox.swift`
- Modify: `Sources/LaunchdotCore/DeviceActions/DeviceActionRunner+Simulator.swift` (delete the remaining `performOnPhysicalIOS` stub and its extension)
- Test: `Tests/LaunchdotCoreTests/DeviceActions/DeviceActionRunnerInstallTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class DeviceActionRunnerInstallTests: XCTestCase {
    private func makeHarness(_ responder: @escaping ScriptedCommandRunner.Responder = { _ in .success() }) -> RunnerHarness {
        let harness = RunnerHarness(responder: responder)
        addTeardownBlock { harness.cleanUp() }
        return harness
    }

    private func makeAppBundle() throws -> AppArtifact {
        let bundle = FileManager.default.temporaryDirectory.appendingPathComponent("Runner-\(UUID().uuidString).app")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        try Fixture.data("Info.plist.xml").write(to: bundle.appendingPathComponent("Info.plist"))
        addTeardownBlock { try? FileManager.default.removeItem(at: bundle) }
        return try XCTUnwrap(AppArtifact(url: bundle))
    }

    func testPhysicalIPhoneInstallsThroughDevicectl() async throws {
        let harness = makeHarness()
        _ = try await harness.actions.perform(.install(URL(fileURLWithPath: "/tmp/App.ipa")), on: TestDevices.iPhone)
        XCTAssertEqual(harness.runner.commandLines, [
            "xcrun devicectl device install app --device 00008110-001A2B3C4D5E6F01 /tmp/App.ipa"
        ])
    }

    func testPhysicalIPhoneSupportsNothingElse() async {
        let harness = makeHarness()
        for action in [DeviceAction.screenshot, .boot, .setAppearance(dark: true)] {
            do {
                _ = try await harness.actions.perform(action, on: TestDevices.iPhone)
                XCTFail("Expected failure for \(action)")
            } catch {
                guard case .unsupported = error as? DeviceActionError else { return XCTFail("Wrong error \(error)") }
            }
        }
        XCTAssertTrue(harness.runner.invocations.value.isEmpty)
    }

    func testLaunchOnSimulatorReadsTheBundleIdentifier() async throws {
        let harness = makeHarness()
        try await harness.actions.launchInstalled(try makeAppBundle(), on: TestDevices.simulator)
        XCTAssertEqual(harness.runner.commandLines, ["xcrun simctl launch \(TestDevices.simulator.id) com.isalab.atende.dev"])
    }

    func testLaunchOnPhysicalIPhoneUsesDevicectl() async throws {
        let harness = makeHarness()
        try await harness.actions.launchInstalled(try makeAppBundle(), on: TestDevices.iPhone)
        XCTAssertEqual(harness.runner.commandLines, [
            "xcrun devicectl device process launch --device 00008110-001A2B3C4D5E6F01 com.isalab.atende.dev"
        ])
    }

    func testLaunchOnAndroidUsesMonkeyWithThePackageName() async throws {
        let harness = makeHarness { invocation in
            invocation.executable.lastPathComponent == "aapt2" ? .success("com.isalab.atende\n") : .success()
        }
        try await harness.actions.launchInstalled(try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/app.apk"))), on: TestDevices.androidPhone)
        XCTAssertEqual(harness.runner.commandLines, [
            "aapt2 dump packagename /tmp/app.apk",
            "adb -s R5CT20ABCDE shell monkey -p com.isalab.atende -c android.intent.category.LAUNCHER 1"
        ])
    }

    func testCoordinatorInstallWithoutLaunch() async throws {
        let harness = makeHarness { _ in .success("Success\n") }
        let artifact = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/app.apk")))
        let outcome = try await InstallCoordinator(runner: harness.actions).install(artifact, on: TestDevices.androidPhone, launchAfter: false)
        XCTAssertEqual(outcome, .installed)
        XCTAssertEqual(harness.runner.commandLines, ["adb -s R5CT20ABCDE install -r /tmp/app.apk"])
    }

    func testCoordinatorInstallThenLaunch() async throws {
        let harness = makeHarness { invocation in
            invocation.executable.lastPathComponent == "aapt2" ? .success("com.isalab.atende\n") : .success("Success\n")
        }
        let artifact = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/app.apk")))
        let outcome = try await InstallCoordinator(runner: harness.actions).install(artifact, on: TestDevices.androidPhone, launchAfter: true)
        XCTAssertEqual(outcome, .launched)
        XCTAssertEqual(harness.runner.commandLines.count, 3)
    }

    func testCoordinatorReportsLaunchFailureWithoutFailingTheInstall() async throws {
        let harness = makeHarness { invocation in
            invocation.executable.lastPathComponent == "aapt2" ? .failure(1, "aapt2: error: not a valid apk") : .success("Success\n")
        }
        let artifact = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/app.apk")))
        let outcome = try await InstallCoordinator(runner: harness.actions).install(artifact, on: TestDevices.androidPhone, launchAfter: true)
        XCTAssertEqual(outcome, .installedLaunchFailed("aapt2 failed: aapt2: error: not a valid apk"))
    }

    func testCoordinatorPropagatesInstallFailure() async throws {
        let harness = makeHarness { _ in .failure(1, "adb: failed to install /tmp/app.apk: Failure [INSTALL_FAILED_NO_MATCHING_ABIS]") }
        let artifact = try XCTUnwrap(AppArtifact(url: URL(fileURLWithPath: "/tmp/app.apk")))
        do {
            _ = try await InstallCoordinator(runner: harness.actions).install(artifact, on: TestDevices.androidPhone, launchAfter: true)
            XCTFail("Expected failure")
        } catch {
            XCTAssertEqual(error as? DeviceActionError, .rejected("INSTALL_FAILED_NO_MATCHING_ABIS"))
        }
    }

    func testToolboxSharesRecordingsAcrossRunners() async throws {
        let runner = ScriptedCommandRunner()
        let toolbox = DeviceToolbox(environment: [:], runner: runner, locator: .fake)
        let first = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-a-\(UUID().uuidString)")
        let second = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-b-\(UUID().uuidString)")
        addTeardownBlock {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        _ = try await toolbox.actionRunner(outputDirectory: first).perform(.startRecording, on: TestDevices.simulator)
        let result = try await toolbox.actionRunner(outputDirectory: second).perform(.stopRecording, on: TestDevices.simulator)
        guard case .file(let url) = result else { return XCTFail("Expected a file") }
        XCTAssertEqual(url.deletingLastPathComponent().path, first.path)
        XCTAssertEqual(runner.started.value[0].interruptCount.value, 1)
    }

    func testToolboxReportsBundletoolAvailability() {
        let present = DeviceToolbox(environment: [:], runner: ScriptedCommandRunner(), locator: .fake)
        XCTAssertTrue(present.isBundletoolAvailable)
        let absent = DeviceToolbox(
            environment: [:],
            runner: ScriptedCommandRunner(),
            locator: ToolLocator(environment: [:], isExecutable: { _ in false }, listDirectory: { _ in [] })
        )
        XCTAssertFalse(absent.isBundletoolAvailable)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DeviceActionRunnerInstallTests`
Expected: build failure, `value of type 'DeviceActionRunner' has no member 'launchInstalled'`.

- [ ] **Step 3: Implement**

Delete the `performOnPhysicalIOS` stub extension from `DeviceActionRunner+Simulator.swift`. Create `Sources/LaunchdotCore/DeviceActions/DeviceActionRunner+Install.swift`:

```swift
import Foundation

extension DeviceActionRunner {
    func performOnPhysicalIOS(_ action: DeviceAction, _ device: Device) async throws -> DeviceActionResult {
        switch action {
        case .install(let url):
            try await devicectl.install(deviceID: device.id, path: url.path)
            return .done
        default:
            throw unsupported(action, device)
        }
    }

    public func launchInstalled(_ artifact: AppArtifact, on device: Device) async throws {
        let identifier = try await inspector.identifier(of: artifact)
        switch DeviceCategory(device) {
        case .simulator:
            try await simctl.launch(udid: device.id, bundleIdentifier: identifier)
        case .physicalIOS:
            try await devicectl.launch(deviceID: device.id, bundleIdentifier: identifier)
        case .emulator, .physicalAndroid:
            try await adb.launch(serial: device.id, package: identifier)
        case .unsupported:
            throw DeviceActionError.unsupported(action: "launch", device: device.name)
        }
    }
}
```

`Sources/LaunchdotCore/DeviceActions/Install/InstallCoordinator.swift`:

```swift
import Foundation

public enum InstallOutcome: Equatable, Sendable {
    case installed
    case launched
    case installedLaunchFailed(String)
}

public struct InstallCoordinator: Sendable {
    private let runner: DeviceActionRunner

    public init(runner: DeviceActionRunner) {
        self.runner = runner
    }

    public func install(_ artifact: AppArtifact, on device: Device, launchAfter: Bool) async throws -> InstallOutcome {
        _ = try await runner.perform(.install(artifact.url), on: device)
        guard launchAfter else { return .installed }
        do {
            try await runner.launchInstalled(artifact, on: device)
            return .launched
        } catch {
            return .installedLaunchFailed(error.localizedDescription)
        }
    }
}
```

`Sources/LaunchdotCore/DeviceActions/DeviceToolbox.swift`:

```swift
import Foundation

public struct DeviceToolbox: Sendable {
    public let simctl: SimctlClient
    public let adb: AdbClient
    public let avd: AvdManagerClient
    public let recordings: RecordingRegistry
    private let locator: ToolLocator

    public init(environment: [String: String], runner: (any CommandRunner)? = nil, locator: ToolLocator? = nil) {
        let sharedRunner = runner ?? ProcessCommandRunner(environment: environment)
        let sharedLocator = locator ?? ToolLocator(environment: environment)
        simctl = SimctlClient(environment: environment, runner: sharedRunner, locator: sharedLocator)
        adb = AdbClient(environment: environment, runner: sharedRunner, locator: sharedLocator)
        avd = AvdManagerClient(environment: environment, runner: sharedRunner, locator: sharedLocator)
        recordings = RecordingRegistry()
        self.locator = sharedLocator
    }

    public var isBundletoolAvailable: Bool {
        locator.locate(.bundletool) != nil
    }

    public func actionRunner(outputDirectory: URL) -> DeviceActionRunner {
        DeviceActionRunner(simctl: simctl, adb: adb, avd: avd, outputDirectory: outputDirectory, recordings: recordings)
    }
}
```

The toolbox captures the environment at construction. The composition root (Task 19) starts with the process environment and hands `DevicesPanelModel.replaceToolbox(_:)` a toolbox built from Plan 02's `EnvironmentStore.current()` once the login-shell environment is captured.

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter DeviceActionRunnerInstallTests`
Expected: `Executed 11 tests, with 0 failures`.

- [ ] **Step 5: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions Tests/LaunchdotCoreTests/DeviceActions
git commit -m "feat(devices): add launch after install, devicectl install and device toolbox"
```

---

### Task 13: Device inventory (merge of every source)

The Devices section shows one list. Sources: the Flutter daemon's devices (Plan 03, `DeviceCatalog.devices`), `simctl` simulators, `adb` devices and `avdmanager` AVDs. Rules:
- Only iOS and Android devices are listed (web and desktop targets have no actions).
- `simctl` is authoritative for simulators (it knows shut-down ones and exact state).
- A device the Flutter daemon also reports keeps the daemon's friendlier name; `adb` decides its state.
- An AVD that is already running (its serial maps to its name) is not listed a second time; a stopped AVD appears as an `available` emulator whose `id` is the AVD name.
- Order: booted, then offline, then available; iOS before Android; then by name.

`DeviceSnapshot.load` runs the three listing commands concurrently, tolerates missing tools (an absent Android SDK must not hide simulators), and asks each running emulator for its AVD name. This is the only place the section talks to the tools, and it runs on demand (spec §11.6), never on a timer.

**Files:**
- Create: `Sources/LaunchdotCore/DeviceActions/DeviceInventory.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/DeviceInventoryTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class DeviceInventoryTests: XCTestCase {
    private let runtimeIdentifier = "com.apple.CoreSimulator.SimRuntime.iOS-18-2"

    private func simulator(_ suffix: String, _ name: String, _ state: SimulatorState) -> Simulator {
        Simulator(udid: "A1B2C3D4-0000-4000-8000-0000000000\(suffix)", name: name, runtimeIdentifier: runtimeIdentifier, runtimeName: "iOS 18.2", state: state)
    }

    func testMergeCombinesSourcesAndOrdersByStateThenPlatform() {
        let flutter = [
            Device(id: "A1B2C3D4-0000-4000-8000-000000000016", name: "iPhone 16", platform: .ios, kind: .simulator, state: .booted),
            TestDevices.chrome,
            Device(id: "macos", name: "macOS", platform: .macos, kind: .physical, state: .booted),
            Device(id: "emulator-5554", name: "Pixel 8", platform: .android, kind: .emulator, state: .booted)
        ]
        let snapshot = DeviceSnapshot(
            simulators: [simulator("16", "iPhone 16", .booted), simulator("17", "iPhone 16 Pro Max", .shutdown)],
            adbDevices: [
                AdbDevice(serial: "emulator-5554", state: .device, model: "sdk_gphone64_arm64"),
                AdbDevice(serial: "R5CT20ABCDE", state: .device, model: "SM_A546E"),
                AdbDevice(serial: "ZY22XXXXXXX", state: .unauthorized)
            ],
            avds: [AvdInfo(name: "Pixel_8_API_34"), AvdInfo(name: "Pixel_Tablet_API_35")],
            runningAvdNames: ["emulator-5554": "Pixel_8_API_34"]
        )
        let merged = DeviceInventory.merge(flutterDevices: flutter, snapshot: snapshot)
        XCTAssertEqual(merged.map(\.id), [
            "A1B2C3D4-0000-4000-8000-000000000016",
            "emulator-5554",
            "R5CT20ABCDE",
            "ZY22XXXXXXX",
            "A1B2C3D4-0000-4000-8000-000000000017",
            "Pixel_Tablet_API_35"
        ])
        XCTAssertEqual(merged.map(\.state), [.booted, .booted, .booted, .offline, .available, .available])
        XCTAssertEqual(merged[1].name, "Pixel 8")
        XCTAssertEqual(merged[2].name, "SM A546E")
    }

    func testAdbStateOverridesTheDaemonState() {
        let flutter = [Device(id: "R5CT20ABCDE", name: "Galaxy A54", platform: .android, kind: .physical, state: .booted)]
        let snapshot = DeviceSnapshot(
            simulators: [],
            adbDevices: [AdbDevice(serial: "R5CT20ABCDE", state: .offline, model: "SM_A546E")],
            avds: [],
            runningAvdNames: [:]
        )
        let merged = DeviceInventory.merge(flutterDevices: flutter, snapshot: snapshot)
        XCTAssertEqual(merged, [Device(id: "R5CT20ABCDE", name: "Galaxy A54", platform: .android, kind: .physical, state: .offline)])
    }

    func testSimctlWinsForSimulators() {
        let flutter = [Device(id: "A1B2C3D4-0000-4000-8000-000000000016", name: "iPhone 16 (stale)", platform: .ios, kind: .simulator, state: .booted)]
        let snapshot = DeviceSnapshot(simulators: [simulator("16", "iPhone 16", .shutdown)], adbDevices: [], avds: [], runningAvdNames: [:])
        let merged = DeviceInventory.merge(flutterDevices: flutter, snapshot: snapshot)
        XCTAssertEqual(merged.map(\.name), ["iPhone 16"])
        XCTAssertEqual(merged.map(\.state), [.available])
    }

    func testPhysicalIPhoneFromTheDaemonIsKept() {
        let merged = DeviceInventory.merge(flutterDevices: [TestDevices.iPhone], snapshot: .empty)
        XCTAssertEqual(merged, [TestDevices.iPhone])
    }

    func testSnapshotLoadReadsEverySourceAndMapsRunningEmulators() async throws {
        let devices = try Fixture.text("simctl-devices.json")
        let adbList = try Fixture.text("adb-devices-l.txt")
        let avdList = try Fixture.text("avdmanager-list-avd.txt")
        let avdName = try Fixture.text("adb-emu-avd-name.txt")
        let runner = ScriptedCommandRunner { invocation in
            switch invocation.commandLine {
            case "xcrun simctl list -j devices available": return .success(devices)
            case "adb devices -l": return .success(adbList)
            case "avdmanager list avd": return .success(avdList)
            case "adb -s emulator-5554 emu avd name": return .success(avdName)
            default: return .failure(1, "unexpected \(invocation.commandLine)")
            }
        }
        let toolbox = DeviceToolbox(environment: [:], runner: runner, locator: .fake)
        let snapshot = await DeviceSnapshot.load(from: toolbox)
        XCTAssertEqual(snapshot.simulators.count, 4)
        XCTAssertEqual(snapshot.adbDevices.count, 4)
        XCTAssertEqual(snapshot.avds.count, 2)
        XCTAssertEqual(snapshot.runningAvdNames, ["emulator-5554": "Pixel_8_API_34"])
        XCTAssertEqual(Set(runner.commandLines), [
            "xcrun simctl list -j devices available",
            "adb devices -l",
            "avdmanager list avd",
            "adb -s emulator-5554 emu avd name"
        ])
    }

    func testSnapshotLoadToleratesMissingTools() async {
        let locator = ToolLocator(environment: [:], isExecutable: { _ in false }, listDirectory: { _ in [] })
        let toolbox = DeviceToolbox(environment: [:], runner: ScriptedCommandRunner(), locator: locator)
        let snapshot = await DeviceSnapshot.load(from: toolbox)
        XCTAssertEqual(snapshot, .empty)
    }

    func testSnapshotLoadSurvivesAFailingTool() async throws {
        let devices = try Fixture.text("simctl-devices.json")
        let runner = ScriptedCommandRunner { invocation in
            invocation.executable.lastPathComponent == "xcrun" ? .success(devices) : .failure(1, "boom")
        }
        let toolbox = DeviceToolbox(environment: [:], runner: runner, locator: .fake)
        let snapshot = await DeviceSnapshot.load(from: toolbox)
        XCTAssertEqual(snapshot.simulators.count, 4)
        XCTAssertTrue(snapshot.adbDevices.isEmpty)
        XCTAssertTrue(snapshot.avds.isEmpty)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DeviceInventoryTests`
Expected: build failure, `cannot find 'DeviceSnapshot' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/DeviceActions/DeviceInventory.swift`:

```swift
import Foundation

public struct DeviceSnapshot: Equatable, Sendable {
    public let simulators: [Simulator]
    public let adbDevices: [AdbDevice]
    public let avds: [AvdInfo]
    public let runningAvdNames: [String: String]

    public init(simulators: [Simulator], adbDevices: [AdbDevice], avds: [AvdInfo], runningAvdNames: [String: String]) {
        self.simulators = simulators
        self.adbDevices = adbDevices
        self.avds = avds
        self.runningAvdNames = runningAvdNames
    }

    public static let empty = DeviceSnapshot(simulators: [], adbDevices: [], avds: [], runningAvdNames: [:])

    public static func load(from toolbox: DeviceToolbox) async -> DeviceSnapshot {
        async let simulators = (try? await toolbox.simctl.simulators()) ?? []
        async let adbDevices = (try? await toolbox.adb.devices()) ?? []
        async let avds = (try? await toolbox.avd.avds()) ?? []
        let (loadedSimulators, loadedAdbDevices, loadedAvds) = await (simulators, adbDevices, avds)
        var runningAvdNames: [String: String] = [:]
        for device in loadedAdbDevices where device.isEmulator && device.state == .device {
            if let name = try? await toolbox.adb.avdName(serial: device.serial) {
                runningAvdNames[device.serial] = name
            }
        }
        return DeviceSnapshot(simulators: loadedSimulators, adbDevices: loadedAdbDevices, avds: loadedAvds, runningAvdNames: runningAvdNames)
    }
}

public enum DeviceInventory {
    public static func merge(flutterDevices: [Device], snapshot: DeviceSnapshot) -> [Device] {
        var devicesByID: [String: Device] = [:]
        for device in flutterDevices where isMobile(device) {
            devicesByID[device.id] = device
        }
        for adbDevice in snapshot.adbDevices {
            let reported = adbDevice.device
            if let known = devicesByID[reported.id] {
                devicesByID[reported.id] = Device(id: known.id, name: known.name, platform: known.platform, kind: known.kind, state: reported.state)
            } else {
                devicesByID[reported.id] = reported
            }
        }
        for simulator in snapshot.simulators {
            devicesByID[simulator.udid] = simulator.device
        }
        let runningNames = Set(snapshot.runningAvdNames.values)
        for avd in snapshot.avds where !runningNames.contains(avd.name) && devicesByID[avd.name] == nil {
            devicesByID[avd.name] = avd.device
        }
        return devicesByID.values.sorted(by: order)
    }

    private static func isMobile(_ device: Device) -> Bool {
        device.platform == .ios || device.platform == .android
    }

    private static func stateRank(_ state: DeviceState) -> Int {
        switch state {
        case .booted: 0
        case .offline: 1
        case .available: 2
        }
    }

    private static func platformRank(_ platform: DevicePlatform) -> Int {
        platform == .ios ? 0 : 1
    }

    private static func order(_ lhs: Device, _ rhs: Device) -> Bool {
        let lhsRank = (stateRank(lhs.state), platformRank(lhs.platform))
        let rhsRank = (stateRank(rhs.state), platformRank(rhs.platform))
        if lhsRank != rhsRank { return lhsRank < rhsRank }
        let comparison = lhs.name.localizedStandardCompare(rhs.name)
        if comparison != .orderedSame { return comparison == .orderedAscending }
        return lhs.id < rhs.id
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter DeviceInventoryTests`
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions/DeviceInventory.swift Tests/LaunchdotCoreTests/DeviceActions/DeviceInventoryTests.swift
git commit -m "feat(devices): merge simulators, adb devices, AVDs and daemon devices"
```

---

### Task 14: Per-project history, output folder preference and input parsing

Spec §6: "Deep links and locations keep a per-project history". Stored through Plan 02's `PreferencesStore` under one key, a dictionary from `Project.id` to `ProjectActionHistory` (most recent first, deduplicated, capped at 20). When no project is active, the bucket `global` is used. `DevicePreferences.outputDirectory` is the configurable save folder (default `~/Desktop`). Input parsing for the prompt sheets lives here so it is testable: coordinates accept a decimal comma and are range-checked; deep links must have a scheme.

**Files:**
- Create: `Sources/LaunchdotCore/DeviceActions/History/ProjectActionHistory.swift`
- Create: `Sources/LaunchdotCore/DeviceActions/History/DeviceHistoryStore.swift`
- Test: `Tests/LaunchdotCoreTests/DeviceActions/HistoryTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class HistoryTests: XCTestCase {
    private func makeStore() -> (DeviceHistoryStore, PreferencesStore) {
        let suite = "launchdot.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let preferences = PreferencesStore(defaults: defaults)
        return (DeviceHistoryStore(preferences: preferences), preferences)
    }

    func testDeepLinksAreMostRecentFirstWithoutDuplicates() {
        var history = ProjectActionHistory.empty
        history.record(deepLink: URL(string: "app://a")!)
        history.record(deepLink: URL(string: "app://b")!)
        history.record(deepLink: URL(string: "app://a")!)
        XCTAssertEqual(history.deepLinks.map(\.absoluteString), ["app://a", "app://b"])
    }

    func testHistoryIsCapped() {
        var history = ProjectActionHistory.empty
        for index in 0..<(ProjectActionHistory.limit + 5) {
            history.record(deepLink: URL(string: "app://item\(index)")!)
        }
        XCTAssertEqual(history.deepLinks.count, ProjectActionHistory.limit)
        XCTAssertEqual(history.deepLinks.first?.absoluteString, "app://item24")
    }

    func testLocationsAreDeduplicatedByCoordinates() throws {
        var history = ProjectActionHistory.empty
        let sampa = try XCTUnwrap(SavedLocation(latitudeText: "-23.5505", longitudeText: "-46.6333"))
        let sf = try XCTUnwrap(SavedLocation(latitudeText: "37.7749", longitudeText: "-122.4194"))
        history.record(location: sampa)
        history.record(location: sf)
        history.record(location: sampa)
        XCTAssertEqual(history.locations, [sampa, sf])
    }

    func testLocationParsing() {
        XCTAssertEqual(SavedLocation(latitudeText: " 37,7749 ", longitudeText: "-122.4194")?.latitude, 37.7749)
        XCTAssertNil(SavedLocation(latitudeText: "91", longitudeText: "0"))
        XCTAssertNil(SavedLocation(latitudeText: "0", longitudeText: "181"))
        XCTAssertNil(SavedLocation(latitudeText: "abc", longitudeText: "0"))
        XCTAssertNil(SavedLocation(latitudeText: "nan", longitudeText: "0"))
        XCTAssertNil(SavedLocation(latitudeText: "", longitudeText: ""))
    }

    func testLocationDisplayText() throws {
        let location = try XCTUnwrap(SavedLocation(latitudeText: "-23.5505", longitudeText: "-46.6333"))
        XCTAssertEqual(location.displayText, "-23.550500, -46.633300")
    }

    func testDeepLinkParsing() {
        XCTAssertEqual(DeepLinkInput.parse("  isaatende://agenda/42 ")?.absoluteString, "isaatende://agenda/42")
        XCTAssertEqual(DeepLinkInput.parse("https://isa.example/a?b=1")?.scheme, "https")
        XCTAssertNil(DeepLinkInput.parse(""))
        XCTAssertNil(DeepLinkInput.parse("agenda"))
    }

    func testStoreKeepsHistoryPerProject() {
        let (store, _) = makeStore()
        store.recordDeepLink(URL(string: "app://one")!, projectID: "/work/a")
        store.recordDeepLink(URL(string: "app://two")!, projectID: "/work/b")
        XCTAssertEqual(store.history(for: "/work/a").deepLinks.map(\.absoluteString), ["app://one"])
        XCTAssertEqual(store.history(for: "/work/b").deepLinks.map(\.absoluteString), ["app://two"])
        XCTAssertEqual(store.history(for: "/work/c"), .empty)
    }

    func testStoreUsesTheGlobalBucketWithoutAProject() {
        let (store, _) = makeStore()
        store.recordDeepLink(URL(string: "app://global")!, projectID: nil)
        XCTAssertEqual(store.history(for: nil).deepLinks.map(\.absoluteString), ["app://global"])
        XCTAssertEqual(store.history(for: DeviceHistoryStore.globalKey).deepLinks.count, 1)
    }

    func testStorePersistsAcrossInstances() throws {
        let (store, preferences) = makeStore()
        let location = try XCTUnwrap(SavedLocation(latitudeText: "10", longitudeText: "20"))
        store.recordLocation(location, projectID: "/work/a")
        let reopened = DeviceHistoryStore(preferences: preferences)
        XCTAssertEqual(reopened.history(for: "/work/a").locations, [location])
    }

    func testOutputDirectoryDefaultsToTheDesktop() {
        let (_, preferences) = makeStore()
        let directory = preferences.value(for: DevicePreferences.outputDirectory)
        XCTAssertEqual(directory.lastPathComponent, "Desktop")
        let chosen = URL(fileURLWithPath: "/Users/dev/Captures", isDirectory: true)
        preferences.set(chosen, for: DevicePreferences.outputDirectory)
        XCTAssertEqual(preferences.value(for: DevicePreferences.outputDirectory), chosen)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter HistoryTests`
Expected: build failure, `cannot find 'ProjectActionHistory' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/DeviceActions/History/ProjectActionHistory.swift`:

```swift
import Foundation

public struct SavedLocation: Codable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public init?(latitudeText: String, longitudeText: String) {
        guard
            let latitude = Self.number(latitudeText),
            let longitude = Self.number(longitudeText),
            (-90.0...90.0).contains(latitude),
            (-180.0...180.0).contains(longitude)
        else { return nil }
        self.init(latitude: latitude, longitude: longitude)
    }

    public var displayText: String {
        "\(CoordinateFormatting.string(latitude)), \(CoordinateFormatting.string(longitude))"
    }

    private static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
    }
}

public enum DeepLinkInput {
    public static func parse(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), let scheme = url.scheme, !scheme.isEmpty else { return nil }
        return url
    }
}

public struct ProjectActionHistory: Codable, Equatable, Sendable {
    public static let limit = 20
    public static let empty = ProjectActionHistory(deepLinks: [], locations: [])

    public private(set) var deepLinks: [URL]
    public private(set) var locations: [SavedLocation]

    public init(deepLinks: [URL], locations: [SavedLocation]) {
        self.deepLinks = deepLinks
        self.locations = locations
    }

    public mutating func record(deepLink url: URL) {
        deepLinks.removeAll { $0 == url }
        deepLinks.insert(url, at: 0)
        deepLinks = Array(deepLinks.prefix(Self.limit))
    }

    public mutating func record(location: SavedLocation) {
        locations.removeAll { $0 == location }
        locations.insert(location, at: 0)
        locations = Array(locations.prefix(Self.limit))
    }
}
```

`Sources/LaunchdotCore/DeviceActions/History/DeviceHistoryStore.swift`:

```swift
import Foundation

public enum DevicePreferences {
    public static let outputDirectory = PreferenceKey<URL>(
        name: "devices.outputDirectory",
        defaultValue: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    )

    public static let history = PreferenceKey<[String: ProjectActionHistory]>(
        name: "devices.history",
        defaultValue: [:]
    )
}

public final class DeviceHistoryStore: @unchecked Sendable {
    public static let globalKey = "global"

    private let preferences: PreferencesStore
    private let lock = NSLock()

    public init(preferences: PreferencesStore) {
        self.preferences = preferences
    }

    public func history(for projectID: String?) -> ProjectActionHistory {
        lock.withLock {
            preferences.value(for: DevicePreferences.history)[Self.key(for: projectID)] ?? .empty
        }
    }

    public func recordDeepLink(_ url: URL, projectID: String?) {
        update(projectID) { $0.record(deepLink: url) }
    }

    public func recordLocation(_ location: SavedLocation, projectID: String?) {
        update(projectID) { $0.record(location: location) }
    }

    private func update(_ projectID: String?, _ change: (inout ProjectActionHistory) -> Void) {
        let key = Self.key(for: projectID)
        lock.withLock {
            var all = preferences.value(for: DevicePreferences.history)
            var entry = all[key] ?? .empty
            change(&entry)
            all[key] = entry
            preferences.set(all, for: DevicePreferences.history)
        }
    }

    private static func key(for projectID: String?) -> String {
        projectID ?? globalKey
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter HistoryTests`
Expected: `Executed 10 tests, with 0 failures`.

- [ ] **Step 5: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/DeviceActions/History Tests/LaunchdotCoreTests/DeviceActions/HistoryTests.swift
git commit -m "feat(devices): keep per-project deep link and location history"
```

---

### Task 15: DevicesPanelModel and clipboard

The view model holds everything the Devices section shows and does, so the SwiftUI views stay thin. It takes the Flutter daemon's devices as a closure (so it needs no `DeviceCatalog` in tests), refreshes only on demand (spec §11.6), performs actions through `DeviceToolbox.actionRunner(outputDirectory:)`, copies returned files to the clipboard, records history for the active project, and owns the drop/install state. It keeps the serial → AVD name map of the last refresh so a running emulator row can show its memory (Plan 07's `EmulatorMemoryLabel` needs the AVD name), and `replaceToolbox(_:)` swaps in a toolbox built from the login-shell environment once Plan 02 has captured it (Task 19). The "second Android emulator" rule (spec §11.8) is Plan 07's `ProcessMonitor.shouldConfirmEmulatorLaunch()`, which counts real `qemu-system-*` processes; this model only decides which actions start an emulator (`launchesAndroidEmulator`), so the confirmation is asked once, by Plan 07's dialog. `ClipboardWriting` is a protocol so tests record instead of touching `NSPasteboard`.

The UI test target cannot import Core's test support, so it carries its own small stub runner.

**Files:**
- Create: `Sources/LaunchdotUI/Devices/ClipboardWriting.swift`
- Create: `Sources/LaunchdotUI/Devices/DevicesPanelModel.swift`
- Create: `Tests/LaunchdotUITests/Devices/Support/StubCommandRunner.swift`
- Test: `Tests/LaunchdotUITests/Devices/DevicesPanelModelTests.swift`

- [ ] **Step 1: Write the test support**

`Tests/LaunchdotUITests/Devices/Support/StubCommandRunner.swift`:

```swift
import Foundation
import LaunchdotCore
@testable import LaunchdotUI

extension CommandOutput {
    static func ok(_ text: String = "") -> CommandOutput {
        CommandOutput(exitCode: 0, standardOutput: Data(text.utf8))
    }

    static func fail(_ message: String) -> CommandOutput {
        CommandOutput(exitCode: 1, standardError: Data(message.utf8))
    }
}

final class StubRunningCommand: RunningCommand, @unchecked Sendable {
    private let lock = NSLock()
    private var interrupted = false

    func interrupt() {
        lock.withLock { interrupted = true }
    }

    func terminate() {}

    func exitCode(within timeout: Duration) async -> Int32? {
        lock.withLock { interrupted } ? 0 : nil
    }
}

final class StubCommandRunner: CommandRunner, @unchecked Sendable {
    typealias Responder = @Sendable (CommandInvocation) -> CommandOutput

    private let lock = NSLock()
    private var recorded: [CommandInvocation] = []
    private let responder: Responder

    init(_ responder: @escaping Responder = { _ in .ok() }) {
        self.responder = responder
    }

    var commandLines: [String] {
        lock.withLock { recorded.map(\.commandLine) }
    }

    func run(_ invocation: CommandInvocation) async throws -> CommandOutput {
        lock.withLock { recorded.append(invocation) }
        let output = responder(invocation)
        if let file = invocation.standardOutputFile {
            try output.standardOutput.write(to: file)
        }
        return output
    }

    func start(_ invocation: CommandInvocation) throws -> any RunningCommand {
        lock.withLock { recorded.append(invocation) }
        return StubRunningCommand()
    }
}

final class RecordingClipboard: ClipboardWriting, @unchecked Sendable {
    private let lock = NSLock()
    private var storedFiles: [URL] = []
    private var storedTexts: [String] = []

    var files: [URL] { lock.withLock { storedFiles } }
    var texts: [String] { lock.withLock { storedTexts } }

    func copyFile(_ url: URL) {
        lock.withLock { storedFiles.append(url) }
    }

    func copyText(_ text: String) {
        lock.withLock { storedTexts.append(text) }
    }
}

extension ToolLocator {
    static var everythingPresent: ToolLocator {
        ToolLocator(environment: ["PATH": "/fake/bin", "HOME": "/Users/test"], isExecutable: { _ in true }, listDirectory: { _ in [] })
    }

    static var nothingPresent: ToolLocator {
        ToolLocator(environment: [:], isExecutable: { _ in false }, listDirectory: { _ in [] })
    }
}
```

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotUITests/Devices/DevicesPanelModelTests.swift`:

```swift
import XCTest
import LaunchdotCore
@testable import LaunchdotUI

@MainActor
final class DevicesPanelModelTests: XCTestCase {
    private let simulator = Device(id: "SIM-1", name: "iPhone 16", platform: .ios, kind: .simulator, state: .booted)
    private let phone = Device(id: "R5CT20ABCDE", name: "Galaxy A54", platform: .android, kind: .physical, state: .booted)
    private let runningEmulator = Device(id: "emulator-5554", name: "Pixel 8", platform: .android, kind: .emulator, state: .booted)
    private let stoppedEmulator = Device(id: "Pixel_8_API_34", name: "Pixel 8 API 34", platform: .android, kind: .emulator, state: .available)

    private struct Harness {
        let model: DevicesPanelModel
        let runner: StubCommandRunner
        let clipboard: RecordingClipboard
        let history: DeviceHistoryStore
        let preferences: PreferencesStore
        let outputDirectory: URL
    }

    private func makeHarness(
        flutterDevices: [Device] = [],
        projectID: String? = "/work/app",
        responder: @escaping StubCommandRunner.Responder = { _ in .ok() }
    ) -> Harness {
        let suite = "launchdot.ui.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let outputDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-ui-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: outputDirectory)
        }
        let preferences = PreferencesStore(defaults: defaults)
        preferences.set(outputDirectory, for: DevicePreferences.outputDirectory)
        let runner = StubCommandRunner(responder)
        let clipboard = RecordingClipboard()
        let history = DeviceHistoryStore(preferences: preferences)
        let model = DevicesPanelModel(
            flutterDevices: { flutterDevices },
            toolbox: DeviceToolbox(environment: [:], runner: runner, locator: .everythingPresent),
            preferences: preferences,
            history: history,
            clipboard: clipboard
        )
        model.projectID = { projectID }
        return Harness(model: model, runner: runner, clipboard: clipboard, history: history, preferences: preferences, outputDirectory: outputDirectory)
    }

    func testRefreshMergesEverySource() async {
        let simulators = #"{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-18-2":[{"udid":"SIM-1","name":"iPhone 16","state":"Shutdown","isAvailable":true}]}}"#
        let harness = makeHarness { invocation in
            switch invocation.commandLine {
            case "xcrun simctl list -j devices available": return .ok(simulators)
            case "adb devices -l": return .ok("List of devices attached\nR5CT20ABCDE device model:SM_A546E\n\n")
            case "avdmanager list avd": return .ok("Available Android Virtual Devices:\n    Name: Pixel_8_API_34\n  Device: pixel_8 (Google)\n---------\n")
            default: return .ok()
            }
        }
        await harness.model.refresh()
        XCTAssertEqual(harness.model.devices.map(\.name), ["SM A546E", "iPhone 16", "Pixel 8 API 34"])
        XCTAssertFalse(harness.model.isRefreshing)
    }

    func testScreenshotIsCopiedToTheClipboardAndReported() async {
        let harness = makeHarness()
        await harness.model.perform(.screenshot, on: simulator)
        let copied = harness.clipboard.files
        XCTAssertEqual(copied.count, 1)
        XCTAssertTrue(copied[0].lastPathComponent.hasPrefix("Launchdot-Screenshot-iPhone-16-"))
        XCTAssertEqual(copied[0].deletingLastPathComponent().path, harness.outputDirectory.path)
        XCTAssertEqual(harness.model.feedback, .saved(copied[0]))
    }

    func testDeepLinkIsRecordedForTheActiveProject() async {
        let harness = makeHarness()
        let link = URL(string: "isaatende://agenda/42")!
        await harness.model.perform(.openDeepLink(link), on: simulator)
        XCTAssertEqual(harness.history.history(for: "/work/app").deepLinks, [link])
        XCTAssertEqual(harness.model.feedback, .done("Opened link on iPhone 16"))
        XCTAssertEqual(harness.model.currentHistory.deepLinks, [link])
    }

    func testLocationIsRecordedInTheGlobalBucketWithoutAProject() async {
        let harness = makeHarness(projectID: nil)
        await harness.model.perform(.setLocation(latitude: -23.5505, longitude: -46.6333), on: simulator)
        XCTAssertEqual(harness.history.history(for: nil).locations, [SavedLocation(latitude: -23.5505, longitude: -46.6333)])
    }

    func testFailureBecomesFeedbackAndRecordsNothing() async {
        let harness = makeHarness { _ in .fail("Invalid device state") }
        await harness.model.perform(.openDeepLink(URL(string: "isaatende://x")!), on: simulator)
        XCTAssertEqual(harness.model.feedback, .failed("xcrun failed: Invalid device state"))
        XCTAssertEqual(harness.history.history(for: "/work/app"), .empty)
    }

    func testRecordingStateFollowsStartAndStop() async {
        let harness = makeHarness()
        await harness.model.perform(.startRecording, on: simulator)
        XCTAssertTrue(harness.model.recordingDeviceIDs.contains("SIM-1"))
        await harness.model.perform(.stopRecording, on: simulator)
        XCTAssertFalse(harness.model.recordingDeviceIDs.contains("SIM-1"))
        XCTAssertEqual(harness.clipboard.files.count, 1)
        XCTAssertTrue(harness.clipboard.files[0].lastPathComponent.hasSuffix(".mp4"))
    }

    func testDestructiveActionsAskForConfirmation() {
        let harness = makeHarness()
        XCTAssertEqual(harness.model.confirmation(for: .wipe, on: simulator)?.isDestructive, true)
        XCTAssertEqual(harness.model.confirmation(for: .delete, on: simulator)?.confirmLabel, "Delete")
        XCTAssertNil(harness.model.confirmation(for: .screenshot, on: simulator))
    }

    func testBootIsNotConfirmedByThePanelModel() {
        let harness = makeHarness()
        XCTAssertNil(harness.model.confirmation(for: .boot, on: stoppedEmulator))
        XCTAssertNil(harness.model.confirmation(for: .coldBoot, on: stoppedEmulator))
    }

    func testOnlyStartingAStoppedAndroidEmulatorLaunchesOne() {
        let harness = makeHarness()
        XCTAssertTrue(harness.model.launchesAndroidEmulator(.boot, on: stoppedEmulator))
        XCTAssertTrue(harness.model.launchesAndroidEmulator(.coldBoot, on: stoppedEmulator))
        XCTAssertFalse(harness.model.launchesAndroidEmulator(.coldBoot, on: runningEmulator))
        XCTAssertFalse(harness.model.launchesAndroidEmulator(.screenshot, on: stoppedEmulator))
        XCTAssertFalse(harness.model.launchesAndroidEmulator(.boot, on: simulator))
    }

    func testAvdNameOfARunningEmulatorComesFromAdb() async {
        let harness = makeHarness(flutterDevices: [runningEmulator]) { invocation in
            switch invocation.commandLine {
            case "adb devices -l":
                return .ok("List of devices attached\nemulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:1\n\n")
            case "adb -s emulator-5554 emu avd name":
                return .ok("Pixel_8_API_34\r\nOK\r\n")
            default:
                return .ok()
            }
        }
        await harness.model.refresh()
        XCTAssertEqual(harness.model.avdName(for: runningEmulator), "Pixel_8_API_34")
    }

    func testAvdNameOfAStoppedEmulatorIsItsIDAndOtherDevicesHaveNone() {
        let harness = makeHarness()
        XCTAssertEqual(harness.model.avdName(for: stoppedEmulator), "Pixel_8_API_34")
        XCTAssertNil(harness.model.avdName(for: phone))
        XCTAssertNil(harness.model.avdName(for: simulator))
    }

    func testReplacingTheToolboxRoutesActionsToTheNewTools() async {
        let harness = makeHarness()
        let replacement = StubCommandRunner()
        harness.model.replaceToolbox(DeviceToolbox(environment: [:], runner: replacement, locator: .everythingPresent))
        await harness.model.perform(.screenshot, on: simulator)
        XCTAssertTrue(harness.runner.commandLines.isEmpty)
        XCTAssertFalse(replacement.commandLines.isEmpty)
    }

    func testDropAcceptsBuildsOnly() {
        let harness = makeHarness()
        XCTAssertFalse(harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/notes.txt")]))
        XCTAssertNil(harness.model.pendingInstall)
        XCTAssertTrue(harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/notes.txt"), URL(fileURLWithPath: "/tmp/app.apk")]))
        XCTAssertEqual(harness.model.pendingInstall?.displayName, "app.apk")
    }

    func testChooserListsOnlyCompatibleBootedDevices() async {
        let harness = makeHarness(flutterDevices: [simulator, phone, runningEmulator, stoppedEmulator])
        await harness.model.refresh()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        XCTAssertEqual(Set(harness.model.eligibleInstallDevices.map(\.id)), ["R5CT20ABCDE", "emulator-5554"])
    }

    func testInstallPendingInstallsAndClosesTheChooser() async {
        let harness = makeHarness(flutterDevices: [phone]) { _ in .ok("Performing Streamed Install\nSuccess\n") }
        await harness.model.refresh()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        await harness.model.installPending(on: phone, launchAfter: false)
        XCTAssertTrue(harness.runner.commandLines.contains("adb -s R5CT20ABCDE install -r /tmp/app.apk"))
        XCTAssertNil(harness.model.pendingInstall)
        XCTAssertEqual(harness.model.installState, .idle)
        XCTAssertEqual(harness.model.feedback, .done("Installed app.apk on Galaxy A54"))
    }

    func testInstallThenLaunchReportsBoth() async {
        let harness = makeHarness(flutterDevices: [phone]) { invocation in
            invocation.executable.lastPathComponent == "aapt2" ? .ok("com.isalab.atende\n") : .ok("Success\n")
        }
        await harness.model.refresh()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        await harness.model.installPending(on: phone, launchAfter: true)
        XCTAssertEqual(harness.model.feedback, .done("Installed and launched app.apk on Galaxy A54"))
    }

    func testInstallFailureKeepsTheChooserOpen() async {
        let harness = makeHarness(flutterDevices: [phone]) { _ in .fail("adb: failed to install /tmp/app.apk: Failure [INSTALL_FAILED_NO_MATCHING_ABIS]") }
        await harness.model.refresh()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        await harness.model.installPending(on: phone, launchAfter: true)
        XCTAssertNotNil(harness.model.pendingInstall)
        XCTAssertEqual(harness.model.installState, .failed("INSTALL_FAILED_NO_MATCHING_ABIS"))
    }

    func testCancelInstallResetsState() {
        let harness = makeHarness()
        _ = harness.model.receiveDrop([URL(fileURLWithPath: "/tmp/app.apk")])
        harness.model.cancelInstall()
        XCTAssertNil(harness.model.pendingInstall)
        XCTAssertEqual(harness.model.installState, .idle)
    }

    func testOutputDirectoryChangePersists() {
        let harness = makeHarness()
        let chosen = URL(fileURLWithPath: "/Users/dev/Captures", isDirectory: true)
        harness.model.setOutputDirectory(chosen)
        XCTAssertEqual(harness.model.outputDirectory, chosen)
        XCTAssertEqual(harness.preferences.value(for: DevicePreferences.outputDirectory), chosen)
    }

    func testCopyIDAndName() {
        let harness = makeHarness()
        harness.model.copyID(simulator)
        harness.model.copyName(simulator)
        XCTAssertEqual(harness.clipboard.texts, ["SIM-1", "iPhone 16"])
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter DevicesPanelModelTests`
Expected: build failure, `cannot find 'DevicesPanelModel' in scope`.

- [ ] **Step 4: Implement**

`Sources/LaunchdotUI/Devices/ClipboardWriting.swift`:

```swift
import AppKit

public protocol ClipboardWriting: Sendable {
    func copyFile(_ url: URL)
    func copyText(_ text: String)
}

public struct PasteboardClipboard: ClipboardWriting {
    public init() {}

    public func copyFile(_ url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
    }

    public func copyText(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}
```

`Sources/LaunchdotUI/Devices/DevicesPanelModel.swift`:

```swift
import Foundation
import Observation
import LaunchdotCore

public enum DeviceFeedback: Equatable, Sendable {
    case done(String)
    case saved(URL)
    case failed(String)
}

public enum InstallState: Equatable, Sendable {
    case idle
    case installing(deviceID: String)
    case failed(String)
}

public struct ActionConfirmation: Equatable, Sendable {
    public let title: String
    public let message: String
    public let confirmLabel: String
    public let isDestructive: Bool
}

@MainActor
@Observable
public final class DevicesPanelModel {
    public private(set) var devices: [Device] = []
    public private(set) var isRefreshing = false
    public private(set) var recordingDeviceIDs: Set<String> = []
    public private(set) var busyDeviceIDs: Set<String> = []
    public private(set) var feedback: DeviceFeedback?
    public private(set) var installState: InstallState = .idle
    public private(set) var outputDirectory: URL
    public private(set) var bundletoolAvailable = false
    public var pendingInstall: AppArtifact?

    public private(set) var runningAvdNames: [String: String] = [:]

    @ObservationIgnored public var projectID: @MainActor () -> String? = { nil }
    public private(set) var toolbox: DeviceToolbox
    private let flutterDevices: @MainActor () -> [Device]
    private let preferences: PreferencesStore
    private let history: DeviceHistoryStore
    private let clipboard: any ClipboardWriting

    public init(
        flutterDevices: @escaping @MainActor () -> [Device],
        toolbox: DeviceToolbox,
        preferences: PreferencesStore,
        history: DeviceHistoryStore,
        clipboard: any ClipboardWriting
    ) {
        self.flutterDevices = flutterDevices
        self.toolbox = toolbox
        self.preferences = preferences
        self.history = history
        self.clipboard = clipboard
        outputDirectory = preferences.value(for: DevicePreferences.outputDirectory)
    }

    public var flutterDeviceIDs: [String] {
        flutterDevices().map(\.id)
    }

    public var currentHistory: ProjectActionHistory {
        history.history(for: projectID())
    }

    public var eligibleInstallDevices: [Device] {
        pendingInstall?.eligibleDevices(among: devices, bundletoolAvailable: bundletoolAvailable) ?? []
    }

    public var isInstalling: Bool {
        if case .installing = installState { return true }
        return false
    }

    public func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let snapshot = await DeviceSnapshot.load(from: toolbox)
        devices = DeviceInventory.merge(flutterDevices: flutterDevices(), snapshot: snapshot)
        runningAvdNames = snapshot.runningAvdNames
        bundletoolAvailable = toolbox.isBundletoolAvailable
    }

    public func replaceToolbox(_ newToolbox: DeviceToolbox) {
        toolbox = newToolbox
        bundletoolAvailable = newToolbox.isBundletoolAvailable
    }

    public func avdName(for device: Device) -> String? {
        guard device.platform == .android, device.kind == .emulator else { return nil }
        if device.state == .available {
            return device.id
        }
        return runningAvdNames[device.id]
    }

    public func launchesAndroidEmulator(_ action: DeviceAction, on device: Device) -> Bool {
        guard action == .boot || action == .coldBoot else { return false }
        return device.platform == .android && device.kind == .emulator && device.state != .booted
    }

    public func perform(_ action: DeviceAction, on device: Device) async {
        guard !busyDeviceIDs.contains(device.id) else { return }
        busyDeviceIDs.insert(device.id)
        defer { busyDeviceIDs.remove(device.id) }
        do {
            let result = try await toolbox.actionRunner(outputDirectory: outputDirectory).perform(action, on: device)
            recordSuccess(of: action, on: device)
            switch result {
            case .file(let url):
                clipboard.copyFile(url)
                feedback = .saved(url)
            case .done:
                feedback = .done(Self.successText(for: action, on: device))
            }
            if Self.changesDeviceList(action) {
                await refresh()
            }
        } catch {
            feedback = .failed(error.localizedDescription)
        }
    }

    public func confirmation(for action: DeviceAction, on device: Device) -> ActionConfirmation? {
        switch action {
        case .wipe:
            return ActionConfirmation(
                title: "Wipe \(device.name)?",
                message: "All apps and data on this device will be erased.",
                confirmLabel: "Wipe",
                isDestructive: true
            )
        case .delete:
            return ActionConfirmation(
                title: "Delete \(device.name)?",
                message: "The device and its data will be removed permanently.",
                confirmLabel: "Delete",
                isDestructive: true
            )
        default:
            return nil
        }
    }

    public func copyID(_ device: Device) {
        clipboard.copyText(device.id)
    }

    public func copyName(_ device: Device) {
        clipboard.copyText(device.name)
    }

    public func setOutputDirectory(_ url: URL) {
        outputDirectory = url
        preferences.set(url, for: DevicePreferences.outputDirectory)
    }

    public func dismissFeedback() {
        feedback = nil
    }

    public func receiveDrop(_ urls: [URL]) -> Bool {
        guard let artifact = urls.lazy.compactMap({ AppArtifact(url: $0) }).first else { return false }
        pendingInstall = artifact
        installState = .idle
        return true
    }

    public func cancelInstall() {
        pendingInstall = nil
        installState = .idle
    }

    public func installPending(on device: Device, launchAfter: Bool) async {
        guard let artifact = pendingInstall, !isInstalling else { return }
        installState = .installing(deviceID: device.id)
        let coordinator = InstallCoordinator(runner: toolbox.actionRunner(outputDirectory: outputDirectory))
        do {
            let outcome = try await coordinator.install(artifact, on: device, launchAfter: launchAfter)
            pendingInstall = nil
            installState = .idle
            feedback = .done(Self.text(for: outcome, artifact: artifact, device: device))
        } catch {
            installState = .failed(error.localizedDescription)
        }
    }

    private func recordSuccess(of action: DeviceAction, on device: Device) {
        switch action {
        case .startRecording:
            recordingDeviceIDs.insert(device.id)
        case .stopRecording:
            recordingDeviceIDs.remove(device.id)
        case .openDeepLink(let url):
            history.recordDeepLink(url, projectID: projectID())
        case .setLocation(let latitude, let longitude):
            history.recordLocation(SavedLocation(latitude: latitude, longitude: longitude), projectID: projectID())
        default:
            break
        }
    }

    private static func changesDeviceList(_ action: DeviceAction) -> Bool {
        switch action {
        case .boot, .shutdown, .coldBoot, .wipe, .delete: true
        default: false
        }
    }

    private static func successText(for action: DeviceAction, on device: Device) -> String {
        switch action {
        case .boot: "Booting \(device.name)"
        case .shutdown: "Shut down \(device.name)"
        case .coldBoot: "Cold booting \(device.name)"
        case .wipe: "Wiped \(device.name)"
        case .delete: "Deleted \(device.name)"
        case .startRecording: "Recording \(device.name)"
        case .openDeepLink: "Opened link on \(device.name)"
        case .setLocation: "Location set on \(device.name)"
        case .setAppearance(let dark): "\(dark ? "Dark" : "Light") mode on \(device.name)"
        case .setNetwork(let enabled): "Network \(enabled ? "on" : "off") on \(device.name)"
        case .install: "Installed on \(device.name)"
        case .screenshot, .stopRecording: "Saved"
        }
    }

    private static func text(for outcome: InstallOutcome, artifact: AppArtifact, device: Device) -> String {
        switch outcome {
        case .installed: "Installed \(artifact.displayName) on \(device.name)"
        case .launched: "Installed and launched \(artifact.displayName) on \(device.name)"
        case .installedLaunchFailed(let reason): "Installed \(artifact.displayName) on \(device.name), but it did not launch: \(reason)"
        }
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter DevicesPanelModelTests`
Expected: `Executed 20 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotUI/Devices Tests/LaunchdotUITests/Devices
git commit -m "feat(devices-ui): add devices panel model with clipboard, history and install state"
```

---

### Task 16: CreateDeviceModel

State for the create dialog: a platform switch, name, the runtime and device type pickers (simulators; the device types offered depend on the chosen runtime), and the system image and device profile pickers (AVDs). Nothing is loaded until the dialog opens; `load()` reads runtimes, installed system images and device profiles concurrently and tolerates a missing SDK.

**Files:**
- Create: `Sources/LaunchdotUI/Devices/CreateDeviceModel.swift`
- Test: `Tests/LaunchdotUITests/Devices/CreateDeviceModelTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import LaunchdotCore
@testable import LaunchdotUI

@MainActor
final class CreateDeviceModelTests: XCTestCase {
    private let runtimesJSON = """
    {"runtimes":[
      {"identifier":"com.apple.CoreSimulator.SimRuntime.iOS-18-2","name":"iOS 18.2","version":"18.2","isAvailable":true,
       "supportedDeviceTypes":[{"identifier":"type.iPhone16","name":"iPhone 16"},{"identifier":"type.iPhone16ProMax","name":"iPhone 16 Pro Max"}]},
      {"identifier":"com.apple.CoreSimulator.SimRuntime.iOS-17-5","name":"iOS 17.5","version":"17.5","isAvailable":true,
       "supportedDeviceTypes":[{"identifier":"type.iPhone15Pro","name":"iPhone 15 Pro"}]}
    ]}
    """

    private let installedImages = """
    Installed packages:
      Path | Version | Description | Location
      ------- | ------- | ------- | -------
      system-images;android-34;google_apis;arm64-v8a | 14 | Google APIs ARM 64 v8a System Image | system-images/android-34/google_apis/arm64-v8a
    """

    private func makeModel(locator: ToolLocator = .everythingPresent, failCreate: Bool = false) -> (CreateDeviceModel, StubCommandRunner) {
        let runtimes = runtimesJSON
        let images = installedImages
        let runner = StubCommandRunner { invocation in
            switch invocation.commandLine {
            case "xcrun simctl list -j runtimes available": return .ok(runtimes)
            case "sdkmanager --list_installed": return .ok(images)
            case "avdmanager list device -c": return .ok("medium_phone\npixel_8\n")
            default: return failCreate ? .fail("create failed") : .ok("C0FFEE00-0000-4000-8000-000000000001\n")
            }
        }
        let toolbox = DeviceToolbox(environment: [:], runner: runner, locator: locator)
        return (CreateDeviceModel(toolbox: toolbox), runner)
    }

    func testLoadSelectsSensibleDefaults() async {
        let (model, _) = makeModel()
        await model.load()
        XCTAssertEqual(model.runtimes.map(\.name), ["iOS 18.2", "iOS 17.5"])
        XCTAssertEqual(model.selectedRuntimeID, "com.apple.CoreSimulator.SimRuntime.iOS-18-2")
        XCTAssertEqual(model.selectedDeviceTypeID, "type.iPhone16")
        XCTAssertEqual(model.selectedSystemImageID, "system-images;android-34;google_apis;arm64-v8a")
        XCTAssertEqual(model.selectedProfile, "pixel_8")
        XCTAssertFalse(model.isLoading)
    }

    func testDeviceTypesFollowTheRuntime() async {
        let (model, _) = makeModel()
        await model.load()
        XCTAssertEqual(model.deviceTypes.map(\.name), ["iPhone 16", "iPhone 16 Pro Max"])
        model.selectDeviceType("type.iPhone16ProMax")
        model.selectRuntime("com.apple.CoreSimulator.SimRuntime.iOS-18-2")
        XCTAssertEqual(model.selectedDeviceTypeID, "type.iPhone16ProMax")
        model.selectRuntime("com.apple.CoreSimulator.SimRuntime.iOS-17-5")
        XCTAssertEqual(model.deviceTypes.map(\.name), ["iPhone 15 Pro"])
        XCTAssertEqual(model.selectedDeviceTypeID, "type.iPhone15Pro")
    }

    func testCreateNeedsAName() async {
        let (model, _) = makeModel()
        await model.load()
        XCTAssertFalse(model.canCreate)
        model.name = "  "
        XCTAssertFalse(model.canCreate)
        model.name = "QA iPhone"
        XCTAssertTrue(model.canCreate)
    }

    func testCreatesASimulator() async {
        let (model, runner) = makeModel()
        await model.load()
        model.name = " QA iPhone "
        let created = await model.create()
        XCTAssertTrue(created)
        XCTAssertTrue(runner.commandLines.contains(
            "xcrun simctl create QA iPhone type.iPhone16 com.apple.CoreSimulator.SimRuntime.iOS-18-2"
        ))
        XCTAssertNil(model.errorMessage)
    }

    func testCreatesAnEmulator() async {
        let (model, runner) = makeModel()
        await model.load()
        model.platform = .androidEmulator
        model.name = "QA_Pixel"
        let created = await model.create()
        XCTAssertTrue(created)
        XCTAssertTrue(runner.commandLines.contains(
            "avdmanager create avd -n QA_Pixel -k system-images;android-34;google_apis;arm64-v8a -d pixel_8"
        ))
    }

    func testFailureIsExposedAndReturnsFalse() async {
        let (model, _) = makeModel(failCreate: true)
        await model.load()
        model.name = "QA"
        let created = await model.create()
        XCTAssertFalse(created)
        XCTAssertEqual(model.errorMessage, "xcrun failed: create failed")
        XCTAssertFalse(model.isCreating)
    }

    func testEmulatorNameWithSpacesIsRejectedByTheClient() async {
        let (model, _) = makeModel()
        await model.load()
        model.platform = .androidEmulator
        model.name = "QA Pixel"
        let created = await model.create()
        XCTAssertFalse(created)
        XCTAssertEqual(model.errorMessage, "\"QA Pixel\" is not a valid name. Use letters, digits, dot, dash and underscore.")
    }

    func testEmptyStatesExplainWhatIsMissing() async {
        let (model, _) = makeModel(locator: .nothingPresent)
        await model.load()
        XCTAssertEqual(model.emptyStateMessage, "No iOS runtimes found. Install one in Xcode under Settings > Components.")
        model.platform = .androidEmulator
        XCTAssertEqual(model.emptyStateMessage, "No Android system images installed. Install one with sdkmanager.")
        XCTAssertFalse(model.canCreate)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter CreateDeviceModelTests`
Expected: build failure, `cannot find 'CreateDeviceModel' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotUI/Devices/CreateDeviceModel.swift`:

```swift
import Foundation
import Observation
import LaunchdotCore

@MainActor
@Observable
public final class CreateDeviceModel {
    public enum Platform: String, CaseIterable, Identifiable, Sendable {
        case iosSimulator = "iOS Simulator"
        case androidEmulator = "Android Emulator"

        public var id: String { rawValue }
    }

    public var platform: Platform = .iosSimulator
    public var name = ""
    public var selectedSystemImageID: String?
    public var selectedProfile: String?
    public private(set) var runtimes: [SimulatorRuntime] = []
    public private(set) var systemImages: [SystemImage] = []
    public private(set) var deviceProfiles: [String] = []
    public private(set) var selectedRuntimeID: String?
    public private(set) var selectedDeviceTypeID: String?
    public private(set) var isLoading = false
    public private(set) var isCreating = false
    public private(set) var errorMessage: String?

    private let toolbox: DeviceToolbox

    public init(toolbox: DeviceToolbox) {
        self.toolbox = toolbox
    }

    public var deviceTypes: [SimulatorDeviceType] {
        runtimes.first { $0.identifier == selectedRuntimeID }?.supportedDeviceTypes ?? []
    }

    public var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var canCreate: Bool {
        guard !trimmedName.isEmpty, !isCreating else { return false }
        switch platform {
        case .iosSimulator: return selectedRuntimeID != nil && selectedDeviceTypeID != nil
        case .androidEmulator: return selectedSystemImageID != nil && selectedProfile != nil
        }
    }

    public var emptyStateMessage: String? {
        switch platform {
        case .iosSimulator:
            return runtimes.isEmpty ? "No iOS runtimes found. Install one in Xcode under Settings > Components." : nil
        case .androidEmulator:
            return systemImages.isEmpty ? "No Android system images installed. Install one with sdkmanager." : nil
        }
    }

    public func load() async {
        isLoading = true
        defer { isLoading = false }
        async let loadedRuntimes = try? await toolbox.simctl.runtimes()
        async let loadedImages = try? await toolbox.avd.systemImages()
        async let loadedProfiles = try? await toolbox.avd.deviceProfiles()
        let (runtimeList, imageList, profileList) = await (loadedRuntimes, loadedImages, loadedProfiles)
        runtimes = runtimeList ?? []
        systemImages = imageList ?? []
        deviceProfiles = profileList ?? []
        selectedRuntimeID = nil
        selectedDeviceTypeID = nil
        selectRuntime(runtimes.first?.identifier)
        selectedSystemImageID = systemImages.first?.packageID
        selectedProfile = deviceProfiles.first { $0.hasPrefix("pixel") } ?? deviceProfiles.first
    }

    public func selectRuntime(_ identifier: String?) {
        selectedRuntimeID = identifier
        let available = deviceTypes
        if let current = selectedDeviceTypeID, available.contains(where: { $0.identifier == current }) { return }
        selectedDeviceTypeID = available.first?.identifier
    }

    public func selectDeviceType(_ identifier: String?) {
        selectedDeviceTypeID = identifier
    }

    public func create() async -> Bool {
        guard canCreate else { return false }
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }
        do {
            switch platform {
            case .iosSimulator:
                guard let deviceType = selectedDeviceTypeID, let runtime = selectedRuntimeID else { return false }
                _ = try await toolbox.simctl.create(name: trimmedName, deviceTypeIdentifier: deviceType, runtimeIdentifier: runtime)
            case .androidEmulator:
                guard let image = selectedSystemImageID, let profile = selectedProfile else { return false }
                try await toolbox.avd.create(name: trimmedName, systemImagePackage: image, deviceProfile: profile)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter CreateDeviceModelTests`
Expected: `Executed 8 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotUI/Devices/CreateDeviceModel.swift Tests/LaunchdotUITests/Devices/CreateDeviceModelTests.swift
git commit -m "feat(devices-ui): add create dialog model with runtime and system image pickers"
```

---

### Task 17: Devices section, rows, prompts, create sheet and panel wiring

Views render `DevicesPanelModel` state and emit intents; they hold no tool logic. The two pure mappings they need (menu item to action, device to subtitle) are tested. The section is inserted into Plan 04's `PanelView` switch and `AppModel` gains the `devicePanel` property through its initializer, as the interface contract prescribes. The parameter is optional with a fallback so Plan 04's `AppModelTests` (which build `AppModel` without it) keep compiling; the composition root passes the real panel model in Task 19.

Design notes: the Devices section refreshes when it appears, when the Flutter daemon's device ids change, and on the refresh button, never on a timer (spec §11.6). Wiping or deleting a device asks for confirmation through `DevicesPanelModel.confirmation`. Starting an Android emulator while another one runs asks through Plan 07 (spec §11.8): when `launchesAndroidEmulator` is true the section awaits `model.processes.shouldConfirmEmulatorLaunch()` and, if it returns true, presents `.emulatorLaunchConfirmation(isPresented:onConfirm:)` before booting. Running emulator rows show Plan 07's `EmulatorMemoryLabel(model:avdName:)` with the AVD name from `DevicesPanelModel.avdName(for:)`. The create sheet creates its model once (`@State` initial value) so its pickers keep their selection across re-renders.

**Files:**
- Create: `Sources/LaunchdotUI/Devices/OpenPanels.swift`
- Create: `Sources/LaunchdotUI/Devices/DeviceRowView.swift`
- Create: `Sources/LaunchdotUI/Devices/DevicePromptSheets.swift`
- Create: `Sources/LaunchdotUI/Devices/CreateDeviceSheet.swift`
- Create: `Sources/LaunchdotUI/Devices/DevicesSectionView.swift`
- Create: `Sources/LaunchdotUI/Devices/InstallChooserSheet.swift`
- Modify: `Sources/LaunchdotUI/AppModel.swift` (Plan 04, as amended by Plan 07)
- Modify: `Sources/LaunchdotUI/PanelView.swift` (Plan 04)
- Test: `Tests/LaunchdotUITests/Devices/DeviceRowTextTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotUITests/Devices/DeviceRowTextTests.swift`:

```swift
import XCTest
import LaunchdotCore
@testable import LaunchdotUI

final class DeviceRowTextTests: XCTestCase {
    func testSubtitleNamesKindAndState() {
        XCTAssertEqual(
            DeviceRowText.subtitle(for: Device(id: "a", name: "iPhone 16", platform: .ios, kind: .simulator, state: .booted)),
            "iOS Simulator · Running"
        )
        XCTAssertEqual(
            DeviceRowText.subtitle(for: Device(id: "b", name: "Pixel", platform: .android, kind: .emulator, state: .available)),
            "Android Emulator · Stopped"
        )
        XCTAssertEqual(
            DeviceRowText.subtitle(for: Device(id: "c", name: "Samuel iPhone", platform: .ios, kind: .physical, state: .offline)),
            "iPhone or iPad · Offline"
        )
        XCTAssertEqual(
            DeviceRowText.subtitle(for: Device(id: "d", name: "Galaxy", platform: .android, kind: .physical, state: .booted)),
            "Android device · Running"
        )
    }

    func testImmediateActionsMapOneToOne() {
        XCTAssertEqual(DeviceMenuItem.boot.immediateAction, .boot)
        XCTAssertEqual(DeviceMenuItem.shutdown.immediateAction, .shutdown)
        XCTAssertEqual(DeviceMenuItem.coldBoot.immediateAction, .coldBoot)
        XCTAssertEqual(DeviceMenuItem.wipe.immediateAction, .wipe)
        XCTAssertEqual(DeviceMenuItem.delete.immediateAction, .delete)
        XCTAssertEqual(DeviceMenuItem.screenshot.immediateAction, .screenshot)
        XCTAssertEqual(DeviceMenuItem.startRecording.immediateAction, .startRecording)
        XCTAssertEqual(DeviceMenuItem.stopRecording.immediateAction, .stopRecording)
        XCTAssertEqual(DeviceMenuItem.lightMode.immediateAction, .setAppearance(dark: false))
        XCTAssertEqual(DeviceMenuItem.darkMode.immediateAction, .setAppearance(dark: true))
        XCTAssertEqual(DeviceMenuItem.networkOn.immediateAction, .setNetwork(enabled: true))
        XCTAssertEqual(DeviceMenuItem.networkOff.immediateAction, .setNetwork(enabled: false))
    }

    func testPromptedAndClipboardItemsHaveNoImmediateAction() {
        for item in [DeviceMenuItem.openDeepLink, .setLocation, .install, .copyID, .copyName] {
            XCTAssertNil(item.immediateAction, "\(item)")
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter DeviceRowTextTests`
Expected: build failure, `cannot find 'DeviceRowText' in scope`.

- [ ] **Step 3: Write the open panels and the row**

`Sources/LaunchdotUI/Devices/OpenPanels.swift`:

```swift
import AppKit
import UniformTypeIdentifiers

@MainActor
enum OpenPanels {
    private static let buildExtensions = ["apk", "aab", "app", "ipa"]

    static func chooseFolder(startingAt directory: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = directory
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseBuild() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = buildExtensions.compactMap { UTType(filenameExtension: $0) }
        return panel.runModal() == .OK ? panel.url : nil
    }
}
```

`Sources/LaunchdotUI/Devices/DeviceRowView.swift`:

```swift
import SwiftUI
import LaunchdotCore

enum DeviceRowText {
    static func subtitle(for device: Device) -> String {
        "\(kind(of: device)) · \(state(of: device.state))"
    }

    private static func kind(of device: Device) -> String {
        switch (device.platform, device.kind) {
        case (.ios, .simulator): "iOS Simulator"
        case (.ios, _): "iPhone or iPad"
        case (.android, .emulator): "Android Emulator"
        case (.android, _): "Android device"
        default: "Device"
        }
    }

    private static func state(of state: DeviceState) -> String {
        switch state {
        case .booted: "Running"
        case .offline: "Offline"
        case .available: "Stopped"
        }
    }
}

extension DeviceMenuItem {
    var immediateAction: DeviceAction? {
        switch self {
        case .boot: .boot
        case .shutdown: .shutdown
        case .coldBoot: .coldBoot
        case .wipe: .wipe
        case .delete: .delete
        case .screenshot: .screenshot
        case .startRecording: .startRecording
        case .stopRecording: .stopRecording
        case .lightMode: .setAppearance(dark: false)
        case .darkMode: .setAppearance(dark: true)
        case .networkOn: .setNetwork(enabled: true)
        case .networkOff: .setNetwork(enabled: false)
        case .openDeepLink, .setLocation, .install, .copyID, .copyName: nil
        }
    }
}

struct DeviceRowView: View {
    let device: Device
    let panel: DevicesPanelModel
    let model: AppModel
    let onChoose: (DeviceMenuItem) -> Void

    var body: some View {
        let isRecording = panel.recordingDeviceIDs.contains(device.id)
        let items = DeviceMenuItem.allCases.filter { $0.isAvailable(on: device, isRecording: isRecording) }
        HStack(spacing: 8) {
            Circle()
                .fill(stateColor)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .lineLimit(1)
                Text(DeviceRowText.subtitle(for: device))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if device.state == .booted, let avdName = panel.avdName(for: device) {
                EmulatorMemoryLabel(model: model, avdName: avdName)
            }
            if isRecording {
                Image(systemName: "record.circle.fill")
                    .foregroundStyle(.red)
            }
            if panel.busyDeviceIDs.contains(device.id) {
                ProgressView()
                    .controlSize(.small)
            }
            Menu {
                ForEach(items, id: \.self) { item in
                    Button(item.title, role: item.isDestructive ? .destructive : nil) {
                        onChoose(item)
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuIndicator(.hidden)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    private var stateColor: Color {
        switch device.state {
        case .booted: .green
        case .offline: .orange
        case .available: .secondary
        }
    }
}
```

- [ ] **Step 4: Write the prompt sheets and the create sheet**

`Sources/LaunchdotUI/Devices/DevicePromptSheets.swift`:

```swift
import SwiftUI
import LaunchdotCore

struct DeepLinkSheet: View {
    private static let visibleHistory = 5

    let device: Device
    let history: [URL]
    let onOpen: (URL) -> Void
    let onCancel: () -> Void
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open deep link on \(device.name)")
                .font(.headline)
            TextField("myapp://path or https://…", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            if !history.isEmpty {
                Text("Recent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(history.prefix(Self.visibleHistory), id: \.self) { url in
                    Button(url.absoluteString) { onOpen(url) }
                        .buttonStyle(.link)
                        .lineLimit(1)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Open", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(DeepLinkInput.parse(text) == nil)
            }
        }
        .padding(16)
        .frame(width: 380)
    }

    private func submit() {
        guard let url = DeepLinkInput.parse(text) else { return }
        onOpen(url)
    }
}

struct LocationSheet: View {
    private static let visibleHistory = 5

    let device: Device
    let history: [SavedLocation]
    let onSet: (SavedLocation) -> Void
    let onCancel: () -> Void
    @State private var latitude = ""
    @State private var longitude = ""

    private var entered: SavedLocation? {
        SavedLocation(latitudeText: latitude, longitudeText: longitude)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Set location on \(device.name)")
                .font(.headline)
            HStack {
                TextField("Latitude", text: $latitude)
                TextField("Longitude", text: $longitude)
            }
            .textFieldStyle(.roundedBorder)
            if !history.isEmpty {
                Text("Recent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(history.prefix(Self.visibleHistory), id: \.self) { location in
                    Button(location.displayText) { onSet(location) }
                        .buttonStyle(.link)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Set") {
                    if let entered { onSet(entered) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(entered == nil)
            }
        }
        .padding(16)
        .frame(width: 380)
    }
}
```

`Sources/LaunchdotUI/Devices/CreateDeviceSheet.swift`:

```swift
import SwiftUI
import LaunchdotCore

struct CreateDeviceSheet: View {
    @State private var model: CreateDeviceModel
    @Environment(\.dismiss) private var dismiss
    private let onCreated: () -> Void

    init(toolbox: DeviceToolbox, onCreated: @escaping () -> Void) {
        _model = State(initialValue: CreateDeviceModel(toolbox: toolbox))
        self.onCreated = onCreated
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New device")
                .font(.headline)
            Picker("Type", selection: $model.platform) {
                ForEach(CreateDeviceModel.Platform.allCases) { platform in
                    Text(platform.rawValue).tag(platform)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            TextField("Name", text: $model.name)
                .textFieldStyle(.roundedBorder)
            switch model.platform {
            case .iosSimulator:
                simulatorPickers
            case .androidEmulator:
                emulatorPickers
            }
            if let message = model.emptyStateMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                if model.isLoading || model.isCreating {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create") {
                    Task {
                        if await model.create() {
                            onCreated()
                            dismiss()
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canCreate)
            }
        }
        .padding(16)
        .frame(width: 400)
        .task { await model.load() }
    }

    private var simulatorPickers: some View {
        Group {
            Picker("Runtime", selection: Binding(get: { model.selectedRuntimeID }, set: { model.selectRuntime($0) })) {
                ForEach(model.runtimes) { runtime in
                    Text(runtime.name).tag(Optional(runtime.identifier))
                }
            }
            Picker("Device type", selection: Binding(get: { model.selectedDeviceTypeID }, set: { model.selectDeviceType($0) })) {
                ForEach(model.deviceTypes) { type in
                    Text(type.name).tag(Optional(type.identifier))
                }
            }
        }
    }

    private var emulatorPickers: some View {
        Group {
            Picker("System image", selection: $model.selectedSystemImageID) {
                ForEach(model.systemImages) { image in
                    Text(image.description).tag(Optional(image.packageID))
                }
            }
            Picker("Device profile", selection: $model.selectedProfile) {
                ForEach(model.deviceProfiles, id: \.self) { profile in
                    Text(profile).tag(Optional(profile))
                }
            }
        }
    }
}
```

- [ ] **Step 5: Write the section view**

`Sources/LaunchdotUI/Devices/DevicesSectionView.swift`:

```swift
import SwiftUI
import AppKit
import LaunchdotCore

enum DevicePrompt: Identifiable {
    case deepLink(Device)
    case location(Device)

    var id: String {
        switch self {
        case .deepLink(let device): "link-\(device.id)"
        case .location(let device): "location-\(device.id)"
        }
    }
}

struct PendingConfirmation: Identifiable {
    let id = UUID()
    let action: DeviceAction
    let device: Device
    let confirmation: ActionConfirmation
}

struct PendingEmulatorLaunch {
    let action: DeviceAction
    let device: Device
}

public struct DevicesSectionView: View {
    private let model: AppModel
    @State private var isCreating = false
    @State private var prompt: DevicePrompt?
    @State private var pendingConfirmation: PendingConfirmation?
    @State private var pendingEmulatorLaunch: PendingEmulatorLaunch?

    public init(model: AppModel) {
        self.model = model
    }

    public var body: some View {
        let panel = model.devicePanel
        let launch = pendingEmulatorLaunch
        VStack(alignment: .leading, spacing: 8) {
            header(panel)
            if panel.devices.isEmpty {
                Text(panel.isRefreshing ? "Looking for devices…" : "No simulators, emulators or devices found.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(panel.devices) { device in
                        DeviceRowView(device: device, panel: panel, model: model) { item in
                            choose(item, on: device, panel: panel)
                        }
                    }
                }
                .emulatorLaunchConfirmation(
                    isPresented: Binding(
                        get: { pendingEmulatorLaunch != nil },
                        set: { if !$0 { pendingEmulatorLaunch = nil } }
                    ),
                    onConfirm: {
                        if let launch {
                            run(launch.action, on: launch.device, panel: panel)
                        }
                    }
                )
            }
            if let feedback = panel.feedback {
                FeedbackLine(feedback: feedback, dismiss: panel.dismissFeedback)
            }
        }
        .task { await panel.refresh() }
        .onChange(of: panel.flutterDeviceIDs) { _, _ in
            Task { await panel.refresh() }
        }
        .sheet(isPresented: $isCreating) {
            CreateDeviceSheet(toolbox: panel.toolbox) {
                Task { await panel.refresh() }
            }
        }
        .sheet(item: $prompt) { current in
            promptSheet(current, panel: panel)
        }
        .sheet(item: Bindable(panel).pendingInstall) { artifact in
            InstallChooserSheet(panel: panel, artifact: artifact)
        }
        .confirmationDialog(
            pendingConfirmation?.confirmation.title ?? "",
            isPresented: Binding(
                get: { pendingConfirmation != nil },
                set: { if !$0 { pendingConfirmation = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingConfirmation
        ) { pending in
            Button(pending.confirmation.confirmLabel, role: pending.confirmation.isDestructive ? .destructive : nil) {
                run(pending.action, on: pending.device, panel: panel)
            }
        } message: { pending in
            Text(pending.confirmation.message)
        }
    }

    private func header(_ panel: DevicesPanelModel) -> some View {
        HStack(spacing: 8) {
            Text("Devices")
                .font(.headline)
            Spacer()
            if panel.isRefreshing {
                ProgressView()
                    .controlSize(.small)
            }
            Button {
                Task { await panel.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh")
            Button {
                isCreating = true
            } label: {
                Image(systemName: "plus")
            }
            .help("Create a simulator or emulator")
            Menu {
                Text("Saved to \(panel.outputDirectory.lastPathComponent)")
                Button("Choose Folder…") {
                    if let folder = OpenPanels.chooseFolder(startingAt: panel.outputDirectory) {
                        panel.setOutputDirectory(folder)
                    }
                }
            } label: {
                Image(systemName: "folder")
            }
            .menuIndicator(.hidden)
            .help("Screenshots and recordings folder")
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder
    private func promptSheet(_ current: DevicePrompt, panel: DevicesPanelModel) -> some View {
        switch current {
        case .deepLink(let device):
            DeepLinkSheet(
                device: device,
                history: panel.currentHistory.deepLinks,
                onOpen: { url in
                    prompt = nil
                    run(.openDeepLink(url), on: device, panel: panel)
                },
                onCancel: { prompt = nil }
            )
        case .location(let device):
            LocationSheet(
                device: device,
                history: panel.currentHistory.locations,
                onSet: { location in
                    prompt = nil
                    run(.setLocation(latitude: location.latitude, longitude: location.longitude), on: device, panel: panel)
                },
                onCancel: { prompt = nil }
            )
        }
    }

    private func choose(_ item: DeviceMenuItem, on device: Device, panel: DevicesPanelModel) {
        switch item {
        case .openDeepLink:
            prompt = .deepLink(device)
        case .setLocation:
            prompt = .location(device)
        case .install:
            if let build = OpenPanels.chooseBuild() {
                _ = panel.receiveDrop([build])
            }
        case .copyID:
            panel.copyID(device)
        case .copyName:
            panel.copyName(device)
        default:
            if let action = item.immediateAction {
                request(action, on: device, panel: panel)
            }
        }
    }

    private func request(_ action: DeviceAction, on device: Device, panel: DevicesPanelModel) {
        if let confirmation = panel.confirmation(for: action, on: device) {
            pendingConfirmation = PendingConfirmation(action: action, device: device, confirmation: confirmation)
        } else if panel.launchesAndroidEmulator(action, on: device) {
            let processes = model.processes
            Task {
                if await processes.shouldConfirmEmulatorLaunch() {
                    pendingEmulatorLaunch = PendingEmulatorLaunch(action: action, device: device)
                } else {
                    run(action, on: device, panel: panel)
                }
            }
        } else {
            run(action, on: device, panel: panel)
        }
    }

    private func run(_ action: DeviceAction, on device: Device, panel: DevicesPanelModel) {
        Task { await panel.perform(action, on: device) }
    }
}

struct FeedbackLine: View {
    let feedback: DeviceFeedback
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(message)
                .font(.caption)
                .foregroundStyle(isFailure ? Color.red : Color.secondary)
                .lineLimit(2)
            Spacer()
            if case .saved(let url) = feedback {
                Button("Reveal") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .buttonStyle(.link)
                .font(.caption)
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
        }
    }

    private var message: String {
        switch feedback {
        case .done(let text): text
        case .saved(let url): "Saved \(url.lastPathComponent), copied to the clipboard"
        case .failed(let text): text
        }
    }

    private var isFailure: Bool {
        if case .failed = feedback { return true }
        return false
    }
}
```

- [ ] **Step 6: Write the install chooser**

`Sources/LaunchdotUI/Devices/InstallChooserSheet.swift`:

```swift
import SwiftUI
import LaunchdotCore

struct InstallChooserSheet: View {
    let panel: DevicesPanelModel
    let artifact: AppArtifact
    @State private var launchAfterInstall = true

    var body: some View {
        let devices = panel.eligibleInstallDevices
        VStack(alignment: .leading, spacing: 12) {
            Text("Install \(artifact.displayName)")
                .font(.headline)
            if devices.isEmpty {
                Text(emptyMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(devices) { device in
                    Button {
                        Task { await panel.installPending(on: device, launchAfter: launchAfterInstall) }
                    } label: {
                        HStack {
                            Text(device.name)
                            Spacer()
                            Text(DeviceRowText.subtitle(for: device))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(panel.isInstalling)
                }
            }
            Toggle("Launch after install", isOn: $launchAfterInstall)
            if case .failed(let message) = panel.installState {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                if panel.isInstalling {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
                Button("Cancel") { panel.cancelInstall() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 380)
        .task { await panel.refresh() }
    }

    private var emptyMessage: String {
        if artifact.kind == .aab && !panel.bundletoolAvailable {
            return "Installing an .aab needs bundletool. Install it with: brew install bundletool"
        }
        return "No booted device can run this build. Boot one from the Devices section."
    }
}
```

- [ ] **Step 7: Give AppModel the devices panel model**

`Sources/LaunchdotUI/AppModel.swift` as Plan 04 wrote it and Plan 07 amended it. Two hunks.

Before:

```swift
    public let processes: ProcessMonitor
    public let activity: SessionActivityObserver
    public var activeSessionID: RunSession.ID?
```

After:

```swift
    public let processes: ProcessMonitor
    public let activity: SessionActivityObserver
    public let devicePanel: DevicesPanelModel
    public var activeSessionID: RunSession.ID?
```

Before:

```swift
        makeProvider: @escaping @MainActor () async -> any Provider,
        processes: ProcessMonitor? = nil
    ) {
        self.sessions = sessions
        self.preferences = preferences
        self.projects = projects
        self.devices = devices
        self.makeProvider = makeProvider
        placement = preferences.value(for: DisplayPreferences.placement)
        knownDisplayNames = preferences.value(for: DisplayPreferences.displayNames)
        let monitor = processes ?? ProcessMonitor(scanner: ProcessScanner(), interval: .seconds(3))
        self.processes = monitor
        activity = SessionActivityObserver(sessions: sessions, assertion: ActivityAssertion())
        monitor.sessionRoots = { [unowned sessions] in sessions.processRoots }
        activity.start()
        reconcileSelection()
        refreshLastRun()
    }
```

After:

```swift
        makeProvider: @escaping @MainActor () async -> any Provider,
        processes: ProcessMonitor? = nil,
        devicePanel: DevicesPanelModel? = nil
    ) {
        self.sessions = sessions
        self.preferences = preferences
        self.projects = projects
        self.devices = devices
        self.makeProvider = makeProvider
        placement = preferences.value(for: DisplayPreferences.placement)
        knownDisplayNames = preferences.value(for: DisplayPreferences.displayNames)
        let monitor = processes ?? ProcessMonitor(scanner: ProcessScanner(), interval: .seconds(3))
        self.processes = monitor
        activity = SessionActivityObserver(sessions: sessions, assertion: ActivityAssertion())
        monitor.sessionRoots = { [unowned sessions] in sessions.processRoots }
        activity.start()
        self.devicePanel = devicePanel ?? DevicesPanelModel(
            flutterDevices: { [] },
            toolbox: DeviceToolbox(environment: ProcessInfo.processInfo.environment),
            preferences: preferences,
            history: DeviceHistoryStore(preferences: preferences),
            clipboard: PasteboardClipboard()
        )
        reconcileSelection()
        refreshLastRun()
        self.devicePanel.projectID = { [weak self] in
            guard let self else { return nil }
            return self.sessions.sessions.first { $0.id == self.activeSessionID }?.project.id
        }
    }
```

The fallback keeps every existing `AppModel(` call compiling (Plan 04's `AppModelTests` factory and the composition root until Task 19 passes the real model).

- [ ] **Step 8: Insert the section into PanelView**

`Sources/LaunchdotUI/PanelView.swift` (Plan 04), inside `sectionView(_:)`.

Before:

```swift
        case .devices:
            EmptyView()
```

After:

```swift
        case .devices:
            DevicesSectionView(model: model)
```

- [ ] **Step 9: Run the tests to verify they pass**

Run: `swift test --filter DeviceRowTextTests`
Expected: `Executed 3 tests, with 0 failures`.

Run: `swift build && swift test --filter LaunchdotUITests`
Expected: `Build complete!`, then all UI tests pass, 0 failures (Plan 04's `AppModelTests` included).

- [ ] **Step 10: Commit**

```bash
git add Sources/LaunchdotUI Tests/LaunchdotUITests/Devices/DeviceRowTextTests.swift
git commit -m "feat(devices-ui): add devices section, action menu, prompts and create dialog"
```

---

### Task 18: Install chooser and drop target on the dot

Dropping a `.apk`, `.aab`, `.app` or `.ipa` on the dot calls `DevicesPanelModel.receiveDrop`, which sets `pendingInstall` (anything else is rejected and the drop is refused), and opens the panel. The chooser sheet (written in Task 17 and presented by `DevicesSectionView`, which exists whenever the panel is open) lists only compatible booted devices, has a "Launch after install" toggle, shows install progress and errors, and closes on success. An `.aab` without `bundletool` explains how to get it.

**Files:**
- Create: `Sources/LaunchdotUI/Devices/InstallDropTarget.swift`
- Modify: `Sources/LaunchdotUI/Views/DotContentView.swift` (Plan 04, the root view `DotPanelController` hosts)

- [ ] **Step 1: Write the drop target**

`Sources/LaunchdotUI/Devices/InstallDropTarget.swift`:

```swift
import SwiftUI

public struct InstallDropTarget: ViewModifier {
    private let model: AppModel
    @State private var isTargeted = false

    public init(model: AppModel) {
        self.model = model
    }

    public func body(content: Content) -> some View {
        content
            .overlay {
                if isTargeted {
                    Capsule()
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard model.devicePanel.receiveDrop(urls) else { return false }
                model.presentation = .panel
                return true
            } isTargeted: { targeted in
                isTargeted = targeted
            }
    }
}

public extension View {
    func installDropTarget(model: AppModel) -> some View {
        modifier(InstallDropTarget(model: model))
    }
}
```

- [ ] **Step 2: Attach the drop target to the dot**

`DotPanelController` hosts `FirstMouseHostingView(rootView: DotContentView(model: model))` (Plan 04 Task 15); that line stays untouched, so the hosting view's generic type does not change. The modifier goes on the root of `DotContentView.body`, which fills the whole window in every presentation (dot, pill and panel).

`Sources/LaunchdotUI/Views/DotContentView.swift` (Plan 04).

Before:

```swift
    var body: some View {
        Color.clear
            .overlay(alignment: alignment) { dot }
            .overlay(alignment: alignment) { panel }
            .animation(.easeOut(duration: DotLayout.contentAnimationDuration), value: model.presentation)
    }
```

After:

```swift
    var body: some View {
        Color.clear
            .overlay(alignment: alignment) { dot }
            .overlay(alignment: alignment) { panel }
            .animation(.easeOut(duration: DotLayout.contentAnimationDuration), value: model.presentation)
            .installDropTarget(model: model)
    }
```

- [ ] **Step 3: Build everything and run the suites**

Run: `swift build`
Expected: `Build complete!`

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 4: Build the app target**

Run: `xcodegen generate && xcodebuild -scheme Launchdot -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotUI
git commit -m "feat(devices-ui): add install chooser and drop target on the dot"
```

---

### Task 19: Wire devices into the composition root

Plan 04's `AppDelegate` is the composition root; Plans 05 and 07 have already changed it (notifier, log pruner, quit coordinator, `processes:` argument). This task replaces the static `placeholderDevices` with Plan 03's `DeviceCatalog`, passes the real `DevicesPanelModel` to `AppModel`, feeds Plan 05's `DeviceDisconnectMonitor` from the catalog (Plan 05 leaves that wiring to this plan), raises Plan 03's `.panelOpen` discovery interest only while the panel is open (spec §11.6), and swaps the device toolbox for one built from the login-shell environment once Plan 02 has captured it. `DevicesPanelModel.replaceToolbox(_:)` and its test were written in Task 15.

**Files:**
- Modify: `Sources/App/AppPaths.swift` (Plan 04)
- Modify: `Sources/App/AppDelegate.swift` (Plan 04, as changed by Plans 05 and 07)

- [ ] **Step 1: Add the device cache path**

`Sources/App/AppPaths.swift`.

Before:

```swift
    case projectCache = "projects.json"
}
```

After:

```swift
    case projectCache = "projects.json"
    case deviceCache = "devices-cache.json"
}
```

Before:

```swift
    static var projectCache: URL {
        supportDirectory.appendingPathComponent(AppPathComponent.projectCache.rawValue)
    }
}
```

After:

```swift
    static var projectCache: URL {
        supportDirectory.appendingPathComponent(AppPathComponent.projectCache.rawValue)
    }

    static var deviceCache: URL {
        supportDirectory.appendingPathComponent(AppPathComponent.deviceCache.rawValue)
    }
}
```

- [ ] **Step 2: Import Observation and drop the placeholder devices**

`Sources/App/AppDelegate.swift`.

Before:

```swift
import AppKit
import LaunchdotCore
import LaunchdotUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let defaultShell = "/bin/zsh"
    private static let placeholderDevices = [
        Device(id: "macos", name: "My Mac", platform: .macos, kind: .physical),
        Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser)
    ]
```

After:

```swift
import AppKit
import LaunchdotCore
import LaunchdotUI
import Observation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let defaultShell = "/bin/zsh"
```

- [ ] **Step 3: Keep the daemon pool, the catalog and the disconnect monitor**

Before:

```swift
    private var quitCoordinator: QuitCoordinator!
```

After:

```swift
    private var quitCoordinator: QuitCoordinator!
    private var daemonPool: DaemonPool!
    private var deviceCatalog: DeviceCatalog!
    private var deviceMonitor: DeviceDisconnectMonitor!
    private var discoverySDK: FlutterSDK?
```

- [ ] **Step 4: Build the catalog and the panel model before AppModel**

Before:

```swift
        let sessions = SessionStore(logDirectory: SessionLogWriter.defaultDirectory, notificationSink: notifier)
        let model = AppModel(
            sessions: sessions,
            preferences: preferences,
            devices: Self.placeholderDevices,
            makeProvider: { FlutterProvider(environment: await environmentStore.current()) },
            processes: ProcessMonitor(scanner: ProcessScanner(), interval: .seconds(3))
        )
```

After:

```swift
        let sessions = SessionStore(logDirectory: SessionLogWriter.defaultDirectory, notificationSink: notifier)
        let daemonPool = DaemonPool(
            environment: { await environmentStore.current() },
            idleTimeout: DaemonPool.defaultIdleTimeout
        )
        let deviceCatalog = DeviceCatalog(pool: daemonPool, cacheURL: AppPaths.deviceCache)
        let devicePanel = DevicesPanelModel(
            flutterDevices: { deviceCatalog.devices },
            toolbox: DeviceToolbox(environment: processEnvironment),
            preferences: preferences,
            history: DeviceHistoryStore(preferences: preferences),
            clipboard: PasteboardClipboard()
        )
        let model = AppModel(
            sessions: sessions,
            preferences: preferences,
            devices: deviceCatalog.devices,
            makeProvider: { FlutterProvider(environment: await environmentStore.current()) },
            processes: ProcessMonitor(scanner: ProcessScanner(), interval: .seconds(3)),
            devicePanel: devicePanel
        )
```

- [ ] **Step 5: Start the monitor, the device feed, discovery and the toolbox refresh**

The line `self.model = model` above this hunk stays verbatim (Plan 12 inserts right after it).

Before:

```swift
        quitCoordinator = QuitCoordinator(sessions: sessions, prompt: AlertQuitPrompt())
        dotPanel = DotPanelController(model: model)
```

After:

```swift
        quitCoordinator = QuitCoordinator(sessions: sessions, prompt: AlertQuitPrompt())
        self.daemonPool = daemonPool
        self.deviceCatalog = deviceCatalog
        deviceMonitor = DeviceDisconnectMonitor(
            readDevices: { deviceCatalog.devices },
            sessions: sessions,
            notifier: notifier
        )
        deviceMonitor.start()
        followDevices()
        followDiscoveryInterest()
        Task {
            let environment = await environmentStore.current()
            devicePanel.replaceToolbox(DeviceToolbox(environment: environment))
        }
        dotPanel = DotPanelController(model: model)
```

- [ ] **Step 6: Add the observation helpers**

Before:

```swift
    private static func scanRoots(preferences: PreferencesStore, processEnvironment: [String: String]) -> [URL] {
```

After:

```swift
    private func followDevices() {
        let devices = withObservationTracking {
            deviceCatalog.devices
        } onChange: { [weak self] in
            Task { @MainActor in self?.followDevices() }
        }
        model.setDevices(devices)
    }

    private func followDiscoveryInterest() {
        let wish = withObservationTracking {
            DiscoveryWish(
                panelOpen: model.presentation == .panel,
                project: model.projects.first { $0.id == model.selection.projectID }?.project
            )
        } onChange: { [weak self] in
            Task { @MainActor in self?.followDiscoveryInterest() }
        }
        applyDiscoveryInterest(wish)
    }

    private func applyDiscoveryInterest(_ wish: DiscoveryWish) {
        let wanted = wish.panelOpen
            ? wish.project.map { FlutterSDK(project: $0, home: FileManager.default.homeDirectoryForCurrentUser) }
            : nil
        guard wanted != discoverySDK else { return }
        if let current = discoverySDK {
            deviceCatalog.setInterest(.panelOpen, active: false, sdk: current)
        }
        if let wanted {
            deviceCatalog.setInterest(.panelOpen, active: true, sdk: wanted)
        }
        discoverySDK = wanted
    }

    private static func scanRoots(preferences: PreferencesStore, processEnvironment: [String: String]) -> [URL] {
```

Before (end of the file):

```swift
        return roots
    }
}
```

After:

```swift
        return roots
    }
}

private struct DiscoveryWish {
    let panelOpen: Bool
    let project: Project?
}
```

`followDevices()` reads the catalog inside the tracking closure and calls `setDevices(_:)` outside it, so only a change of `DeviceCatalog.devices` re-arms the observer. `followDiscoveryInterest()` holds Plan 03's `.panelOpen` interest for the selected project's SDK while `presentation == .panel` and drops it when the panel closes or the selection moves to a project on another SDK; Plan 03's `DaemonPool` then stops the daemon after its idle timeout. The Run picker therefore lists the cached devices (`offline`) immediately and the live ones once the daemon reports them.

- [ ] **Step 7: Build and run the suites**

Run: `swift build && swift test`
Expected: `Build complete!`, then all tests pass, 0 failures.

- [ ] **Step 8: Build the app target**

Run: `xcodegen generate && xcodebuild -scheme Launchdot -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 9: Manual check of the wiring**

Run the built app with a Flutter project in a scan root and check:

| Check | Expected |
|---|---|
| Open the panel with a project selected | `pgrep -fl "flutter.*daemon"` shows one daemon; the Run section's Device picker lists the daemon's devices (simulators, emulators, `macOS`, `Chrome`) |
| Close the panel and wait 5 minutes | the daemon has exited (`pgrep` finds nothing) |
| Relaunch the app | the Device picker shows the cached list immediately, before the daemon reports |
| Run on an Android phone, then unplug it | a "Device disconnected" notification for that session (Plan 05's monitor fed by `DeviceCatalog`) |
| Boot an Android emulator from the Devices section while another emulator runs | Plan 07's "An Android emulator is already running" dialog; "Start another emulator" boots it, Cancel does nothing |
| Running emulator row | shows its resident memory (Plan 07's `EmulatorMemoryLabel`) |
| Take a screenshot on an Android emulator with `adb` only on the login-shell `PATH` | succeeds (the toolbox was rebuilt from the captured environment) |

- [ ] **Step 10: Commit**

```bash
git add Sources/App
git commit -m "feat(app): feed devices from the flutter daemon and wire device notifications"
```

---

### Task 20: Verification against real tools and self-review

Unit tests prove command construction and parsing; this task proves the assumptions about real tool behaviour that the fixtures encode. Run it once with an iOS simulator, an Android emulator and (optionally) a physical Android phone and iPhone available. Real tool output is the source of truth: if any real output differs from a fixture, update the fixture and the parser test first, then the parser.

- [ ] **Step 1: Re-record fixtures from the real tools**

Run each command and compare the shape with the matching fixture in `Tests/LaunchdotCoreTests/Fixtures/DeviceActions/`:

```bash
xcrun simctl list -j devices available | head -40
xcrun simctl list -j runtimes available | head -40
adb devices -l
adb -s emulator-5554 emu avd name | cat -A
avdmanager list avd
sdkmanager --list_installed
avdmanager list device -c
```

Expected: same keys, line prefixes and separators as the fixtures. Differences found here get fixed in the fixture, then the parser, in a commit `fix(devices): match recorded tool output`.

- [ ] **Step 2: Manual check of every action**

Launch the app (`xcodegen generate && xcodebuild -scheme Launchdot -destination 'platform=macOS' -derivedDataPath build/xcode build`, then `open build/xcode/Build/Products/Debug/Launchdot.app`), open the panel, and verify in the Devices section:

| Action | Expected |
|---|---|
| Section opens | Simulators, running emulators/phones and stopped AVDs listed; running ones first |
| Boot a simulator | Simulator window appears; row becomes Running after refresh |
| Screenshot (simulator, emulator, Android phone) | `Launchdot-Screenshot-…png` appears in the output folder; pasting in Finder pastes the file; "Reveal" shows it |
| Start/stop recording | red record icon on the row while recording; `.mp4` plays; on Android the file is gone from `/sdcard` |
| Open deep link with `&` in the URL (Android) | the app opens the exact URL; the link appears under "Recent" for the active project and not for another project |
| Set location | simulator/emulator map shows the point; recent list shows it |
| Light/dark mode, network on/off | device changes; network items absent on simulators |
| Cold boot / wipe an emulator | confirmation for wipe; emulator restarts with the expected flag |
| Boot a second Android emulator | Plan 07's confirmation dialog about memory, asked once |
| `+` create (iOS) | runtime and device type pickers populated; new simulator appears after Create |
| `+` create (Android) | system image and device profile pickers populated; new AVD appears; name with a space shows the validation message |
| Delete a simulator/AVD | confirmation; device disappears after refresh |
| Folder button, Choose Folder… | new captures land in the chosen folder, preference survives relaunch |
| Drop a `.apk` on the dot | panel opens, chooser lists booted Android devices only; install succeeds; "Launch after install" opens the app |
| Drop a `.app` built for the simulator | chooser lists booted simulators; install and launch work |
| Drop an `.ipa` / device `.app` with an iPhone connected | chooser lists the iPhone; `devicectl` installs |
| Drop an `.aab` without bundletool | chooser explains how to install bundletool; with it, install works |
| Drop a `.txt` | drop is refused, nothing opens |

- [ ] **Step 3: Self-review checklist**

Check the plan against the spec and fix anything missing:

- Spec §6 table: every row has a task. Boot/shutdown (Tasks 10, 11), cold boot and wipe (11), create/delete (4, 7, 16, 17), copy ID/name (8, 15), screenshot/record (10, 11), deep link (6, 10, 11), location (4, 6), appearance (4, 6), network (6, 11), install (4, 6, 9, 12), clipboard copy and configurable folder (14, 15, 17), per-project history (14, 15, 17).
- Spec §3.5: drop target and platform-filtered chooser with launch after install (12, 15, 18), `.aab` via bundletool when present (9, 12, 18).
- Spec §11.6 and §11.8: refresh only on demand (13, 17), daemon discovery only while the panel is open (19), second-emulator confirmation through Plan 07 (15, 17), emulator memory on rows (15, 17).
- Spec §3.6 device-disconnected notification fed from `DeviceCatalog` (19). Spec §11.9: screenshots stream to disk (1, 6).
- Every parser has fixtures from real tool output and a test; every command is covered by an exact argument-list assertion; no test spawns a real tool except `ProcessCommandRunnerTests`, which runs `/bin/sh`, `/bin/cat`.

- [ ] **Step 4: Commit any fixture corrections**

```bash
git add Tests/LaunchdotCoreTests/Fixtures Sources/LaunchdotCore
git commit -m "fix(devices): match recorded tool output"
```

- [ ] **Step 5: Mark the plan done in the roadmap**

In `docs/superpowers/plans/2026-12-01-roadmap.md`, change the status of row 06 from `[written](2026-12-01-06-device-actions.md)` to `done`, then:

```bash
git add docs/superpowers/plans/2026-12-01-roadmap.md
git commit -m "docs: mark plan 06 as done"
```

---

## Notes on deviations from the interface contract

- `SimctlClient`, `AdbClient` and `AvdManagerClient` initializers gain two trailing defaulted parameters (`runner:`, `locator:`) for injection; `init(environment:)` still works unchanged.
- `DeviceActionRunner.init` gains trailing defaulted parameters (`recordings:`, `now:`, `timeZone:`); the four contract parameters are unchanged. `DeviceActionRunner` also gains `public func launchInstalled(_:on:)` (launch after install has no `DeviceAction` case in the contract).
- `perform(.install(url), …)` dispatches on the file extension (`.apk`, `.aab`, `.app`, `.ipa`) rather than adding per-format actions.
- Clipboard copying is done by the UI layer (`DevicesPanelModel` + `ClipboardWriting`), not by Core, to keep `LaunchdotCore` free of AppKit; the runner only returns `.file(url)`.
- `AppModel` gains `devicePanel: DevicesPanelModel` through its initializer, which the contract allows for later plans. The parameter is `DevicesPanelModel? = nil` with a fallback model (no Flutter devices, process environment toolbox, `PasteboardClipboard`) so Plan 04's `AppModelTests` keep compiling; the composition root always passes the real one.
- `DevicesPanelModel` additions: `runningAvdNames`, `avdName(for:)`, `launchesAndroidEmulator(_:on:)`, `replaceToolbox(_:)`; `toolbox` is `public private(set) var`. Replacing the toolbox happens once, right after launch, when the login-shell environment arrives; `DeviceToolbox.init` gains a trailing `recordings: RecordingRegistry = RecordingRegistry()` parameter and the composition root passes the current toolbox's registry, so recordings started before the swap survive it and stay stoppable, and `recordingDeviceIDs` is kept.
- The second-emulator rule is Plan 07's (`ProcessMonitor.shouldConfirmEmulatorLaunch()`, counting real `qemu-system-*` processes) and its `.emulatorLaunchConfirmation` dialog; `DevicesPanelModel.confirmation(for:on:)` no longer covers `.boot`/`.coldBoot`.
- Plan 06 owns the composition-root wiring of Plan 03 (`DaemonPool`, `DeviceCatalog`, `.panelOpen` interest, `model.setDevices`) and of Plan 05's `DeviceDisconnectMonitor` (Task 19). `DaemonPool.shutdown()` on quit is not wired here: a `flutter daemon` exits when its stdin reaches EOF, which happens when Launchdot exits.
