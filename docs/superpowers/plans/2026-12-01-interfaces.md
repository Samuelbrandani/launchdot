# Cross-plan interface contract

Plans 02–12 were written in parallel, before the code of earlier plans existed. This file fixes the names and shapes each plan exports so later plans can rely on them, and it is kept as the truth **after all plans**: every signature below is what the plans implement, including the changes and additive members their authors declared. A plan may add private/internal types freely, and may add public members beyond these, but must not rename or change the signatures listed here. If a plan needs something from another plan that is not listed, it defines it itself under its own folder and says so in its header.

Plan 01 exports are in `2026-12-01-01-core-run-engine.md` (`Project`, `Target`, `Device`, `DevicePlatform`, `DeviceKind`, `ProviderKind`, `RunEvent`, `RunStatus`, `Provider`, `RunHandle`, `LineSplitter`, `RingBuffer`, `ChildProcess`, `MachineParser`/`MachineMessage`, `FlutterCommandBuilder`, `FlutterRunHandle`, `FlutterProvider`, `RunSession`, `SessionLog`, `SessionStore`).

## Identifiers fixed for every plan

| What | Value | Owner |
|---|---|---|
| Bundle identifier | `com.samuelbrandani.launchdot` | Plan 04 (`project.yml`), read by Plans 08 and 12 |
| Xcode project / app target / scheme / product | `Launchdot` / `Launchdot` / `Launchdot` / `Launchdot.app` | Plan 04 |
| Generated Info.plist | `Sources/App/Info.plist` (gitignored) | Plan 04 |
| Embedded CLI | `Launchdot.app/Contents/Helpers/launchdot` (not `Contents/MacOS`, which collides with `Launchdot` on case-insensitive APFS), symlinked to `~/.local/bin/launchdot` | Plan 08 |
| Control socket | `~/Library/Application Support/Launchdot/launchdot.sock` | Plan 08 |
| Session logs | `~/Library/Logs/Launchdot/<project>/<session-id>.log` | Plan 05 |
| Settings notification | `Notification.Name.launchdotOpenSettings` (LaunchdotUI) | Plan 04 defines it; Plan 10 observes it and never redefines it |

## Package layout after all plans

```
Package.swift                         products: LaunchdotCore, LaunchdotUI, launchdot (CLI)
Sources/LaunchdotCore/                plans 01, 02, 03, 05 (log files), 06, 07, 08 (protocol), 09, 10 (pure settings types), 11 (signposts), 12 (Sparkle channel mapping)
Sources/LaunchdotUI/                  plans 04, 05, 06, 07, 08 (CLI install section), 10, 12 (UpdateControlling)
Sources/App/                          plan 04 (XcodeGen app target; AppDelegate is the composition root), edited by plans 05–08, 10, 11, 12
Sources/launchdot-cli/                plan 08 (CLI + MCP server, executable target "launchdot")
Tests/LaunchdotCoreTests/             all core tests
Tests/LaunchdotUITests/               view-model tests (no UI automation)
project.yml                           plan 04 (XcodeGen), extended by plans 08 (CLI embed phase) and 12 (signing, Sparkle)
Tools/                                plan 04 (fonts.sha256), plan 11 (profile.sh, perf-budgets.json)
```

Third-party dependencies allowed: `Yams` (plan 02, YAML, in `Package.swift`), `swift-argument-parser` (plan 08, in `Package.swift`), `Sparkle` (plan 12, **app target only**: declared under `packages:` in `project.yml`, never in `Package.swift`). Nothing else. The bundled fonts (plan 04: Space Grotesk, Inter, JetBrains Mono, SIL OFL 1.1) are resources, not code dependencies.

## Changes to Plan 01 types made by later plans

| Type | Change | Plan |
|---|---|---|
| `Project.id` | `runDirectory.path` (was `root.path`); identical when there is no `workingDirectory` | 02 |
| `Device.state` | stored `public let state: DeviceState`; `Device.init(id:name:platform:kind:state:)` with `state: DeviceState = .booted` last, so Plan 01 call sites compile; tolerant `Codable`; `settingState(_:)` helper | 03 |
| `RunSession` tuple match | `matches` compares `device.id`, not full `Device` equality (a state change must not split a session) | 03 |
| `ChildProcess.init` | gains `usePseudoTerminal: Bool = false` as the last parameter; process-group signalling | 09 |
| `FlutterRunHandle` | `nonisolated var processIdentifier: Int32`, conformance to `ProcessBackedHandle` | 07 |
| `SessionLog` | `totalLineCount` (lines appended since the session started; the `read_log` cursor) and batch append | 05 |
| `RunSession` | `id` / `logFileURL` init parameters, `stopRequested`, `applyBatch(_:) -> [NotificationKind]` | 05 |
| `SessionStore` | `init(logDirectory:notificationSink:)` (both optional, `SessionStore()` still works); `reload` / `restart` return `Duration` (`@discardableResult`) | 05, 08 |
| `RunEvent` / `RunStatus` | `logLine`, `isUrgent`, `RunStatus.isLive`, `RunStatus.canReload` | 05 |
| Instrumented methods | signposts added inside the existing methods (begin + `defer`, or `Signposts.interval`), names and signatures unchanged: `ShellEnvironmentCapture.capture`, `ProjectCatalog.scan`, `ProcessScanner.scan(includePorts:sessionRoots:)`, `FlutterRunHandle.consume`/`send`, `SessionStore.reload`/`restart`, `DotPanelController.show` / `presentationDidChange()` | 11 |

`Provider` is **not** extended by any plan. It keeps exactly Plan 01's shape:

```swift
public protocol Provider: Sendable {
    var kind: ProviderKind { get }
    func run(project: Project, target: Target, device: Device) async throws -> any RunHandle
}
```

Detection is the separate `ProjectDetector` protocol (Plan 02), adopted by `FlutterProvider` and `CommandProvider`. Device lists come from `DeviceCatalog` (Plan 03), the device tooling clients (Plan 06) and, for command projects, plain methods on `CommandProvider` (Plan 09).

## Plan 02 — Environment and configuration (LaunchdotCore)

Folders: `Environment/`, `Config/`, `Discovery/`, `Preferences/`, `Flutter/` (detection).

```swift
public actor EnvironmentStore {
    public init(cacheURL: URL, home: URL, shell: String)
    public func current() async -> [String: String]
    public func refresh() async throws
    public func refreshIfStale() async
    public var lastCaptureDuration: Duration? { get }
}

public struct ShellEnvironmentCapture: Sendable {
    public static func capture(shell: String, timeout: Duration) async throws -> [String: String]
}

public struct DetectedProject: Hashable, Sendable, Codable, Identifiable {
    public let project: Project
    public let targets: [Target]
    public let source: ConfigSource
    public init(project: Project, targets: [Target], source: ConfigSource)
}

public enum ConfigSource: String, Codable, Sendable { case detected, file }

public struct LaunchdotConfig: Decodable, Sendable {
    public let blocks: [ProjectBlock]
    public init(blocks: [ProjectBlock])
}
public struct ProjectBlock: Decodable, Equatable, Sendable {
    public let name: String?
    public let provider: ProviderKind?
    public let cwd: String?
    public let fvm: FVMSetting?
    public let web: WebBlock?
    public let targets: [NamedTargetBlock]
    public let command: CommandProviderConfig?
}
public enum ConfigLoader {
    public static let fileName = ".launchdot.yml"
    public static func load(at root: URL) throws -> LaunchdotConfig?
    public static func projects(from config: LaunchdotConfig, root: URL) -> [DetectedProject]
}

public protocol ProjectDetector: Sendable {
    func detect(at root: URL) async -> DetectedProject?
}
extension FlutterProvider: ProjectDetector

public actor ProjectCatalog {
    public init(roots: [URL], extraProjects: [URL], detectors: [any ProjectDetector], cacheURL: URL, scanDepth: Int)
    public var entries: [DetectedProject] { get }
    public var configFailures: [ConfigFailure] { get }
    public func updates() -> AsyncStream<[DetectedProject]>
    public func scan() async
    public func add(folder: URL) async
    public func startWatching()
    public func stopWatching()
}

public struct PreferenceKey<Value: Codable & Sendable>: Sendable {
    public let name: String
    public let defaultValue: Value
    public init(name: String, defaultValue: Value)
    public init(_ name: String, default defaultValue: Value)
}
public final class PreferencesStore: @unchecked Sendable {
    public init(defaults: UserDefaults)
    public func value<Value: Codable & Sendable>(for key: PreferenceKey<Value>) -> Value
    public func set<Value: Codable & Sendable>(_ value: Value, for key: PreferenceKey<Value>)
    public func reset<Value: Codable & Sendable>(_ key: PreferenceKey<Value>)
    public func lastSelection(forProject projectID: String) -> LastSelection?
    public func setLastSelection(_ selection: LastSelection, forProject projectID: String)
}
public enum CorePreferences {
    public static let scanRoots: PreferenceKey<[URL]>
    public static let extraProjects: PreferenceKey<[URL]>
    public static let scanDepth: PreferenceKey<Int>
    public static let lastSelection: PreferenceKey<[String: LastSelection]>
}
public struct LastSelection: Codable, Hashable, Sendable {
    public let targetName: String
    public let deviceId: String
    public init(targetName: String, deviceId: String)
}
```

`CorePreferences.lastSelection` is keyed by `Project.id`. `ProjectBlock.command` is added by Plan 09 (non-nil only for `provider: command`); `ConfigLoader` itself already maps a `provider: command` block to `Project(provider: .command)` with one `default` target.

## Plan 03 — Flutter daemon and devices (LaunchdotCore)

Folders: `Flutter/Daemon/`, `Devices/`.

```swift
public enum DeviceState: String, Codable, Sendable { case booted, offline, available }
public struct Device {
    public let state: DeviceState
    public init(id: String, name: String, platform: DevicePlatform, kind: DeviceKind, state: DeviceState = .booted)
}
public struct Emulator: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let platform: DevicePlatform
    public init(id: String, name: String, platform: DevicePlatform)
}

public struct FlutterSDK: Hashable, Sendable {
    public let invocation: [String]
    public let workingDirectory: URL
    public init(invocation: [String], workingDirectory: URL)
    public init(project: Project, home: URL, fvmHome: URL? = nil)
}

public actor FlutterDaemon {
    public init(sdk: FlutterSDK, environment: [String: String], startTimeout: Duration = .seconds(60), onUnexpectedExit: (@Sendable (UUID) async -> Void)? = nil)
    public func start() async throws
    public func stop() async
    public nonisolated var devices: AsyncStream<[Device]> { get }
    public func enableDiscovery() async throws
    public func disableDiscovery() async throws
    public func emulators() async throws -> [Emulator]
    public func launchEmulator(id: String, coldBoot: Bool) async throws
}

public struct DaemonRestartPolicy: Sendable {
    public var initialDelay: Duration
    public var maxDelay: Duration
    public var healthyUptime: Duration
    public var maxConsecutiveFailures: Int
}

public actor DaemonPool {
    public static let defaultIdleTimeout: Duration
    public init(environment: @escaping @Sendable () async -> [String: String], idleTimeout: Duration, restartPolicy: DaemonRestartPolicy = DaemonRestartPolicy())
    public nonisolated let giveUps: AsyncStream<FlutterSDK>
    public func daemon(for sdk: FlutterSDK) async throws -> FlutterDaemon
    public func release(_ sdk: FlutterSDK) async
    public func warmUp(_ sdk: FlutterSDK) async
    public func shutdown() async
}

public enum DiscoveryInterest: Hashable, Sendable { case panelOpen, picker, controlRequest }

@MainActor @Observable
public final class DeviceCatalog {
    public init(pool: DaemonPool, cacheURL: URL)
    public private(set) var devices: [Device]
    public private(set) var emulators: [Emulator]
    public private(set) var discoveryFailure: String?
    public func setInterest(_ interest: DiscoveryInterest, active: Bool, sdk: FlutterSDK)
    public func refreshEmulators(sdk: FlutterSDK) async
    public func warmUp(sdk: FlutterSDK)
    public func launchEmulator(_ emulator: Emulator, coldBoot: Bool, sdk: FlutterSDK) async throws
}
```

Daemon crash recovery (spec §9): restart with exponential backoff from 1 s, doubling, capped at 30 s, reset after 60 s of healthy uptime; after 5 consecutive failures the pool emits on `giveUps` and `DeviceCatalog.discoveryFailure` is set.

## Plan 04 — App shell and the dot (LaunchdotUI + App)

```swift
public enum MoonPhase: Equatable, Sendable {
    case new
    case waxing(progress: Double?)
    case full
    case blood
    public static func aggregate(_ statuses: [RunStatus]) -> MoonPhase
}

public enum DotPresentation: Equatable, Sendable { case rest, pill, panel }

public enum ScreenEdge: String, Codable, Sendable { case left, right }

public enum DisplayPlacement: Codable, Hashable, Sendable {
    case specific(displayUUID: String)
    case main
    case mouse
    case focusedWindow
}

public enum DisplayPreferences {
    public static let placement: PreferenceKey<DisplayPlacement>
    public static let positions: PreferenceKey<[String: DotPosition]>
}
public struct DotPosition: Codable, Hashable, Sendable {
    public let edge: ScreenEdge
    public let verticalFraction: Double
}

@MainActor public final class DotPanelController {
    public init(model: AppModel)
    public func show()
    public func hide()
    public func setPresentation(_ presentation: DotPresentation)
}

@MainActor @Observable public final class AppModel {
    public let sessions: SessionStore
    public let preferences: PreferencesStore
    public var activeSessionID: RunSession.ID?
    public var presentation: DotPresentation
    public private(set) var devices: [Device]
    public func setDevices(_ devices: [Device])
    public func setProjects(_ projects: [RunProjectOption])
    public func runSelected() async
    public func runLast() async
    public func reloadActive() async
    public func restartActive() async
    public func stopActive() async
}

public enum PanelSection: CaseIterable, Sendable { case run, sessions, devices, processes, log }
public struct PanelView: View { public init(model: AppModel) }
public struct DisplaySettingsView: View { public init(model: AppModel) }

public extension Notification.Name {
    static let launchdotOpenSettings: Notification.Name
}
```

Files later plans edit by path: `Sources/LaunchdotUI/AppModel.swift`, `Sources/LaunchdotUI/PanelView.swift`, `Sources/App/AppDelegate.swift`.

- `PanelView` renders `ForEach(PanelSection.allCases)` over a `switch` with one `case` per section; `.sessions`, `.devices`, `.processes` and `.log` start as `EmptyView()` and are replaced by plans 05 (`.sessions`, `.log`), 06 (`.devices`) and 07 (`.processes`). The footer has "Settings…" (posts `.launchdotOpenSettings`) and "Quit".
- `AppModel.devices` is a plain `[Device]` set through `setDevices(_:)`; it is **not** a `DeviceCatalog`. Later plans add their own stored properties through the initializer: `devicePanel: DevicesPanelModel` (06), `processes: ProcessMonitor` and `activity: SessionActivityObserver` (07).
- `AppDelegate` is the composition root. It keeps `preferences: PreferencesStore`, `environmentStore: EnvironmentStore`, `catalog: ProjectCatalog`, `model: AppModel` and `dotPanel: DotPanelController` as stored properties, and exposes `runLastSelection() async` and `rebuildCatalog()` for plan 10. Plan 06 adds `deviceCatalog: DeviceCatalog` (plan 03) and feeds `model.setDevices(_:)`; plan 08 adds `control`; plan 10 adds `chrome: ChromeAssembly`; plan 12 adds `updateController`. Plan 04 Task 16 lists the exact anchors.

## Plan 05 — Sessions UI, log files, notifications

Core (`Logs/`, `Notifications/`, `Terminal/`):

```swift
public actor SessionLogWriter {
    public init(directory: URL, projectName: String, sessionID: UUID, rotateAtBytes: Int)
    public func append(_ lines: [String]) async
    public func close() async
    public nonisolated var fileURL: URL { get }
}
public struct LogPruner: Sendable {
    public static func prune(directory: URL, olderThan age: Duration, now: Date) throws -> Int
}
public enum TerminalApp: String, Codable, CaseIterable, Sendable { case terminal, iterm, ghostty, xirp }
public struct TerminalLauncher: Sendable {
    public static func tail(_ file: URL, in app: TerminalApp) throws
}
public enum NotificationKind: String, Codable, CaseIterable, Sendable { case buildFinished, buildFailed, sessionExited, deviceDisconnected }
public enum SessionPreferences {
    public static let terminalApp: PreferenceKey<TerminalApp>
    public static let enabledNotifications: PreferenceKey<Set<NotificationKind>>
}
```

Terminal launching uses `open -a` (a generated `.command` script for Terminal and iTerm, `open -na Ghostty --args -e` for Ghostty, the Xirp CLI for Xirp) running `tail -n 200 -F <log>`; no AppleScript, so the app needs no Apple Events entitlement. Additions: `SessionLogWriter.failure` / `defaultDirectory` / `defaultRotationBytes`, `TerminalLauncher.tail(_:in:workingDirectory:)`, `LogPruner.retention`, `LogPruneScheduler`, `EventBatcher`, `SessionNotifier`, `DeviceDisconnectMonitor`.

UI: `SessionsSectionView`, `LogSectionView` in `LaunchdotUI`.

## Plan 06 — Devices and emulator actions (LaunchdotCore + UI)

```swift
public struct SimctlClient: Sendable { public init(environment: [String: String]) }
public struct AdbClient: Sendable { public init(environment: [String: String]) }
public struct AvdManagerClient: Sendable { public init(environment: [String: String]) }
public enum DeviceAction: Hashable, Sendable {
    case boot, shutdown, coldBoot, wipe, delete
    case screenshot, startRecording, stopRecording
    case openDeepLink(URL), setLocation(latitude: Double, longitude: Double)
    case setAppearance(dark: Bool), setNetwork(enabled: Bool)
    case install(URL)
}
public struct DeviceActionRunner: Sendable {
    public init(simctl: SimctlClient, adb: AdbClient, avd: AvdManagerClient, outputDirectory: URL)
    public func supports(_ action: DeviceAction, on device: Device) -> Bool
    public func perform(_ action: DeviceAction, on device: Device) async throws -> DeviceActionResult
    public func launchInstalled(_ artifact: AppArtifact, on device: Device) async throws
}
public enum DeviceActionResult: Equatable, Sendable { case done, file(URL) }
```

The client initializers gain trailing defaulted `runner:` and `locator:` parameters, and `DeviceActionRunner.init` gains trailing defaulted `recordings:`, `now:` and `timeZone:`; the signatures above compile unchanged. UI: `DevicesSectionView`, `DevicesPanelModel` (added to `AppModel` as `devicePanel`), drop target on the dot for builds. Plan 06 also wires plan 03's `DeviceCatalog` into `AppDelegate`, feeds plan 05's `DeviceDisconnectMonitor` from it, and uses plan 07's `ProcessMonitor.shouldConfirmEmulatorLaunch()`, `.emulatorLaunchConfirmation(isPresented:onConfirm:)` and `EmulatorMemoryLabel(model:avdName:)`.

## Plan 07 — Processes (LaunchdotCore + UI)

```swift
public enum ManagedProcessKind: String, Sendable { case flutterRun, flutterTools, dart, androidEmulator, iosSimulator, other }
public struct ManagedProcess: Identifiable, Hashable, Sendable {
    public let id: Int32
    public let command: String
    public let kind: ManagedProcessKind
    public let ownerSessionID: UUID?
    public let residentBytes: UInt64
    public let startedAt: Date
    public let listeningPorts: [UInt16]
}
public struct ProcessScanner: Sendable {
    public init()
    public init(table: any ProcessTable, userID: UInt32 = getuid(), launchdotPID: Int32 = getpid())
    public func scan(includePorts: Bool) -> [ManagedProcess]
    public func scan(includePorts: Bool, sessionRoots: [UUID: Int32]) -> [ManagedProcess]
    public func processListening(on port: UInt16) -> Int32?
}
@MainActor @Observable public final class ProcessMonitor {
    public init(scanner: ProcessScanner, interval: Duration)
    public private(set) var processes: [ManagedProcess]
    public func setVisible(_ visible: Bool)
    public func stop(_ process: ManagedProcess) async
    public func freePort(_ port: UInt16) async throws
    public func memory(forSession sessionID: UUID) -> UInt64
    public func memory(forAvd name: String) -> UInt64?
    public func runningAndroidEmulators() async -> [ManagedProcess]
    public func shouldConfirmEmulatorLaunch() async -> Bool
}
public final class ActivityAssertion: @unchecked Sendable {
    public func update(hasActiveSessions: Bool)
}
public enum ProcessPreferences { public static let memoryWarningFraction: PreferenceKey<Double> }
```

`ManagedProcess` has a public defaulted memberwise init; `ProcessMonitor.init` gains trailing defaulted `signaler:`, `killEscalation:` and `pollInterval:`. Process table through libproc (`PROC_PIDTASKALLINFO`, a superset of `PROC_PIDTASKINFO`). `AppModel` gains `processes: ProcessMonitor` and `activity: SessionActivityObserver`.

## Plan 08 — Control surface

Core (`Control/`): `ControlRequest` and `ControlResponse` (Codable, one JSON object per line over the Unix socket), `ControlServer` (in the app), `ControlClient` and `AppConnector` (used by the CLI), plus `MCPServer`, `LiveControlHandler`, `ControlSources`, `ControlTextFormatter`, `CLIInstaller` and `ControlPaths` (socket URL, `appBundleIdentifier`). Everything testable lives in `LaunchdotCore/Control/`; the executable target `launchdot` holds only argument parsing and stdio, with subcommands `projects`, `devices`, `sessions`, `run`, `reload`, `restart`, `stop`, `log`, `screenshot`, `link`, `boot`, `mcp`. The MCP server is a minimal hand-written JSON-RPC 2.0 over stdio (`initialize`, `tools/list`, `tools/call`), no SDK dependency.

- `read_log` / `launchdot log --since N` is a **line cursor**, not a time: every log response carries `cursor`, the session's `SessionLog.totalLineCount` (lines appended since the session started); passing it back returns only newer lines. At most 2,000 lines per call.
- The CLI binary is embedded at `Contents/Helpers/launchdot` by a `project.yml` post-build script; `CLIInstaller` symlinks it to `~/.local/bin/launchdot`.
- `AppConnector` starts the app with `open -g -b com.samuelbrandani.launchdot`.
- `CLIInstaller` (`Sources/LaunchdotCore/Control/CLIInstaller.swift`) and `CLIInstallSection` (`Sources/LaunchdotUI/Settings/CLIInstallSection.swift`, mounted in the General tab) landed with Plan 10, not Plan 08: Plan 10 ran first and carries Plan 08's Tasks 9 and 14, which Plan 08 only verifies.
- Additions: `ControlServerLifecycle` (app-side start/stop of `ControlServer`), `InterestRefCount` (`Sources/LaunchdotCore/Devices/`, outside the plan's file structure; refcounts control device interest), `LogWindow` and `SessionLog.window(after:limit:)` (cursor paging: with a cursor it returns the oldest lines after it, up to the limit, and the cursor of the last line returned), `ControlLimits`, `ControlCommand`, `ControlError` / `ControlErrorCode`, `ControlResponseKind`, `ControlCodec`, `ControlClientError`, `AppConnectorError`, `AppLaunching` / `OpenCommandLauncher`, `ControlTransport`, `SocketError` / `SocketOperation`, `PathMatching.absolutePathIfPathLike(_:relativeTo:)` (shared by the CLI and the MCP `run` tool), the summary models `ProjectSummary`, `DeviceSummary`, `SessionSummary`, `SessionState`, `LogSummary`, `ReloadSummary`, `ReloadKind`, `FileSummary`, `MessageSummary`, and the parameter models `RunParameters`, `SessionParameters`, `ReadLogParameters`, `DeviceParameters`, `DeepLinkParameters`, `BootParameters`.

## Plan 09 — Command provider (LaunchdotCore)

```swift
public enum DevicesFormat: String, Codable, Sendable { case simctlJSON = "simctl-json", adbDevices = "adb-devices", lines }
public enum CommandPreset: String, Codable, CaseIterable, Sendable { case expo, reactNative = "react-native", vite }
public struct CommandProviderConfig: Codable, Hashable, Sendable {
    public init(preset: CommandPreset? = nil, devices: String? = nil, devicesFormat: DevicesFormat? = nil, devicesPlatform: DevicePlatform? = nil, run: String? = nil, keys: CommandKeys? = nil, ready: String? = nil)
}
public struct CommandProvider: Provider {
    public let config: CommandProviderConfig
    public init(config: CommandProviderConfig, environment: [String: String])
    public func devices() -> AsyncStream<[Device]>
    public func listDevices(in directory: URL) async throws -> [Device]
    public static func provider(forRoot root: URL, block: ProjectBlock?, environment: [String: String]) -> CommandProvider?
}
extension CommandProvider: ProjectDetector
public enum PresetDetector {
    public static func preset(at root: URL) -> CommandPreset?
    public static func detect(at root: URL) -> DetectedProject?
}
```

`devices()` and `listDevices(in:)` are plain methods, not `Provider` requirements. Reload and restart send key bytes to a pseudo-terminal and report `.reloaded(.zero)`; the UI renders `lastReload == .zero` as "sent". Plan 09 adds `ChildProcess.init(…, usePseudoTerminal: Bool = false)` and `ProjectBlock.command`. Other additions: `CommandKeys`, `KeySequence`, `ResolvedCommandConfig`, `CommandRunHandle`, `ChildProcessError`.

## Plan 10 — Shortcuts, menu bar, settings

The pure value types live in **LaunchdotCore** (covered by the Core test target); the AppKit shells live in LaunchdotUI and App:

```swift
public struct Shortcut: Codable, Hashable, Sendable { public let keyCode: UInt32; public let modifiers: UInt32 }
public enum ShortcutAction: String, Codable, CaseIterable, Sendable { case openPanel, reloadActive, restartActive, runLast }
public enum ShortcutPreferences { public static let bindings: PreferenceKey<[ShortcutAction: Shortcut]> }
public enum ChromePreferences { public static let showDot: PreferenceKey<Bool>; public static let showStatusItem: PreferenceKey<Bool> }
public enum UpdateChannel: String, Codable, CaseIterable, Sendable { case stable, beta }
public enum UpdatePreferences { public static let channel: PreferenceKey<UpdateChannel> }
```

LaunchdotUI:

```swift
@MainActor public final class AppCommands { public init(model: AppModel) }
@MainActor public final class HotkeyManager { public init(model: AppModel, commands: AppCommands); public func apply(_ bindings: [ShortcutAction: Shortcut]) }
@MainActor public final class StatusItemController { public init(model: AppModel, commands: AppCommands) }
public struct SettingsDependencies { public var updates: (any UpdateControlling)? }
public final class SettingsWindowController: NSWindowController { public func show() }
```

Plan 10 owns `UpdateChannel` and `UpdatePreferences.channel` (file `Sources/LaunchdotCore/Preferences/UpdatePreferences.swift`, key `updates.channel`, default `.stable`); Plan 12 only consumes them. `SettingsDependencies.updates` is added by Plan 12. `SettingsDependencies.catalog` is a closure `@MainActor () -> ProjectCatalog`, so settings always read the catalog `AppDelegate.rebuildCatalog()` last created. Other additions in Core: `ShortcutModifiers`, `KeyCode`, `ShortcutFormatter`, `HotkeyRegistrar`, `HotkeyRegistry`, `HotkeyIssue`, `ChromeVisibility`, `ScanSettings`, `Tool`, `ToolFeature`, `ToolReport`, `FileChecking`, `FileManagerChecker`, `ToolDiagnostics`, `MemoryWarningSetting`; in UI: `ChromeSettings`, `MoonGlyph`, `PreferenceField`, `AppModel.canRunLast`, `HotkeyManager.issues`, `HotkeyManager.isSuspended`, `HotkeyManager.suspend()`, `HotkeyManager.resume()`, the convenience `HotkeyManager.init(model:)`, `AppCommands.canRunLast`, `AppCommands.canReloadActive`, `AppCommands.perform(_:)`, `AppCommands.openPanel()`, `AppCommands.runLast()`, `AppCommands.reloadActive()`, `AppCommands.restartActive()`, `AppCommands.openSettings()`, the handler properties `AppCommands.openPanelHandler`, `AppCommands.runLastHandler` and `AppCommands.openSettingsHandler`, and the convenience `StatusItemController.init(model:)`; in App: `ChromeAssembly`. The menu bar menu has open panel, run last, reload active, hide/show dot, Settings…, quit.

Settings window tabs: General, Projects, Display (`DisplaySettingsView` from plan 04), Shortcuts, Notifications, Updates (plan 12 adds the Sparkle controls through `SettingsDependencies.updates`), Diagnostics. The window opens on `Notification.Name.launchdotOpenSettings`, which plan 04 defines.

## Plan 11 — Performance instrumentation

`Signposts` (Core, `Performance/`): `public enum Signposts { public static func interval<T>(_ name: SignpostName, _ body: () async throws -> T) async rethrows -> T }`, `public enum SignpostName: String, CaseIterable, Codable, Sendable { case launch, hoverToPill, reloadRequest, reloadRoundTrip, logBatch, processScan, projectScan, environmentCapture }`. Additions: `Signposts.begin/end/intervalSync/statistics/snapshot`, `SignpostToken`, `IntervalStatistics`, `IntervalEntry`, `LaunchTrace`, `ReloadTrace`, `TelemetrySampler`, `TelemetrySnapshot`, `TelemetryReporter`, `TelemetryEnvironment`, `PerformanceBootstrap` (App). Performance tests in `Tests/LaunchdotCoreTests/Performance/`. Budgets file `Tools/perf-budgets.json` read by CI. Profiling uses the built-in `xctrace` templates through `Tools/profile.sh` (no committed `.tracetemplate` files). The idle soak reads its counters from a JSON telemetry snapshot the app writes on `SIGUSR1`, not over the control socket.

## Plan 12 — Distribution

`project.yml` signing settings (hardened runtime, no sandbox, **no entitlements**), `scripts/release.sh`, `.github/workflows/release.yml`, Sparkle via SwiftPM in the app target only (`project.yml`), appcast on GitHub Pages, Homebrew tap repository `Samuelbrandani/homebrew-launchdot`. Additions: `UpdateChannel.sparkleChannels` and `UpdateChannel.betaSparkleChannelName` (Core extension over Plan 10's enum), `UpdateControlling` (LaunchdotUI), `SparkleUpdateController` (App).

## Plan 13 — App wiring for command projects and lifecycle

Core (`Providers/`, `Lifecycle/`, additions to Plan 05's `Sessions/QuitFlow.swift`):

```swift
public enum ProviderRouterError: Error, Equatable, Sendable, LocalizedError, CustomStringConvertible {
    case invalidConfiguration(projectName: String, reason: String)
    case noCommandConfiguration(projectName: String)
}
public struct ProviderRouter: Sendable {
    public static var detectors: [any ProjectDetector] { get }
    public init(environment: @escaping @Sendable () async -> [String: String])
    public func provider(for project: Project) async throws -> any Provider
    public func commandDevices(for project: Project) async throws -> [Device]
}
public enum RunDeviceSource: Equatable, Sendable {
    case daemon, command(projectID: String)
    public init(project: Project?)
}
public enum RunDeviceFetchReason: Equatable, Sendable { case selectionChanged, pickerShown }
public enum RunDeviceList {
    public static func devices(for source: RunDeviceSource, daemon: [Device], command: [String: [Device]]) -> [Device]
    public static func shouldFetch(_ source: RunDeviceSource, previous: RunDeviceSource, reason: RunDeviceFetchReason) -> Bool
    public static func daemonProject(_ project: Project?) -> Project?
}
public enum ShutdownOutcome: Equatable, Sendable { case completed, timedOut }
@MainActor public enum BoundedShutdown {
    public nonisolated static let defaultBudget: Duration
    @discardableResult public static func run(budget: Duration = defaultBudget, steps: [@Sendable () async -> Void]) -> ShutdownOutcome
}
extension QuitPolicy {
    public static func stops(_ provider: ProviderKind, on choice: QuitChoice) -> Bool
    public static func outcome(for choice: QuitChoice, liveProviders: [ProviderKind]) -> QuitOutcome
}
extension SessionStore { public func stop(_ sessionsToStop: [RunSession]) async }
```

- `ProviderRouter` is the only code that maps a `Project` to a provider. `.flutter` maps to `FlutterProvider`. `.command` maps to `CommandProvider.provider(forRoot:block:environment:)` (Plan 09), with two cases. If the folder has a `.launchdot.yml`, the router passes the block whose derived `Project.id` equals the project's id, and throws `.noCommandConfiguration` when no block matches. If there is no file, it passes `nil`, which means preset detection. A file that fails to load throws `.invalidConfiguration`. `detectors` is `[FlutterProvider(environment: [:]), CommandProvider(config: CommandProviderConfig(), environment: [:])]`, and Flutter wins a folder that has both.
- Plan 02's `ProjectScanner` keeps descending below a folder whose projects all come from preset detection (`source == .detected`, `provider == .command`), within the same depth limit and skip list. It lists the Flutter and `.launchdot.yml` projects it finds there, and not further preset-detected folders. Flutter folders and `.launchdot.yml` folders are still not descended (`FolderResult.isDetectedCommand`, internal).
- `AppModel`'s designated initializer takes `resolveProvider: @escaping @MainActor (Project) async throws -> any Provider` in the place of `makeProvider:`, and a trailing `listCommandDevices: @escaping @MainActor (Project) async throws -> [Device] = { _ in [] }`. For a command project, `AppModel.devices` is that project's list; for a Flutter project it is the daemon list passed to `setDevices(_:)`. `refreshRunDevices()` re-lists when the Run section appears or the Device menu opens, and `commandDeviceFailure: String?` holds the last listing error. The app delegate raises Plan 03's `.panelOpen` interest only for Flutter projects (`RunDeviceList.daemonProject`). A `convenience init` with the old `makeProvider: @escaping @MainActor () async -> any Provider` label and the same parameter order is kept for tests. A resolution failure sets `lastErrorMessage` and starts no session.
- `ControlSources.provider` (Plan 08) is now `@Sendable (Project) async throws -> (any Provider)?`, so router errors reach the CLI/MCP caller as `action_failed` with the router's message. `ControlBootstrap.init(model:projects:deviceCatalog:providers:)` takes the router in the place of `environmentStore:`, its private `provider(for:environmentStore:)` is gone, and `stop()` is `async`.
- `AppDelegate` gains `providerRouter: ProviderRouter!`. `rebuildCatalog()` scans with `ProviderRouter.detectors`. `applicationWillTerminate(_:)` runs `BoundedShutdown.run(steps:)` with the control server stop first, then `DaemonPool.shutdown()`, waiting at most `BoundedShutdown.defaultBudget` (3 s). It is reached only after Plan 05's `QuitCoordinator` has replied.
- Quit (spec §9 as amended by Plan 13): with "Keep running", only Flutter sessions are kept. `QuitPolicy.stops(.command, on: .keepRunning)` is `true`, so command sessions are stopped before Launchdot exits. `QuitPolicy.outcome(for:)` from Plan 05 is unchanged; `QuitFlow` uses `outcome(for:liveProviders:)`.

## Plan 14 — Identity and motion

```swift
public enum BuildProgress { public static func fraction(steps: Int) -> Double }
extension RunSession { public var progressSteps: Int { get }; public var buildProgress: Double? { get } }
public struct MoonPhaseSample { public init(status: RunStatus, progress: Double?) }
extension MoonPhase { public static func aggregate(samples: [MoonPhaseSample]) -> MoonPhase }
public struct MoonStyle { public let illumination: Double; public let tone: MoonTone; public let disk: MoonDisk; public let craters: MoonCraters; public let glowsWhileActive: Bool }
public enum MoonGeometry { litPath(illumination:radius:center:on:), craterPath(_:radius:center:on:yAxis:), rimWidth(radius:) }
public enum MotionPolicy { public static func treatment(for: MotionIntent, reduceMotion: Bool) -> MotionTreatment }
public enum MoonAnimationPlanner { public static func plan(from: MoonRender?, to: MoonRender) -> MoonAnimationPlan }
public final class MoonLayer { public func render(_ next: MoonRender) }
public enum DotLayout { contentFrame(presentation:position:visibleFrame:), frame(presentation:position:visibleFrame:) (window with shadow room), contentRect(presentation:edge:windowSize:), insets(for:), shrinkDelay }
@MainActor public protocol ReduceMotionSource { var isReduced: Bool { get }; func observe(_:) }
extension AppModel { public var reduceMotion: Bool; public private(set) var presentationMotion: MotionIntent; public func moonMotion(highlighted: Bool) -> MoonMotionContext }
```

`DotLayout.frame` now returns the window frame including shadow room; callers that need the visible content use `contentFrame`. `MoonStyle.pulses` is gone (`glowsWhileActive`), `MoonLayer.apply(_:facing:animated:)` and `setPulsing(_:)` are replaced by `render(_:)`, and `SessionStatusGlyph`/`SessionPalette` are replaced by `MoonGlyphView` and the Theme palettes.
