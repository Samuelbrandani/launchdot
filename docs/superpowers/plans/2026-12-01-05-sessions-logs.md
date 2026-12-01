# Plan 05 — Sessions UI, Log Files and Notifications Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sessions write bounded, rotated log files; log events are batched (50 ms / 1,000 events) before reaching the ring buffer and the file; the panel gets a Sessions section and a Log section; four kinds of macOS notifications fire with per-kind toggles; "open log" tails the file in Terminal, iTerm, Ghostty or Xirp.

**Architecture:** Everything testable lives in `LaunchdotCore` (`Logs/`, `Notifications/`, `Terminal/`, `Sessions/`): `SessionLogWriter` (actor, 64 KB buffer, one `FileHandle`, rotation), `LogPruner`, `EventBatcher` (actor producing `[RunEvent]` batches), `NotificationTrigger` / `NotificationPolicy` (pure decisions), `SessionNotifier` (delivery through a `NotificationDelivering` protocol so tests never touch `UNUserNotificationCenter`), `TerminalLauncher`. Plan 01's `SessionStore` gains an optional log directory and a notification sink and pumps `handle.events → EventBatcher → (RunSession ring buffer, SessionLogWriter, SessionNotifier)` off the main actor. `LaunchdotUI` gets thin SwiftUI/AppKit views that only render state and emit intents.

**Tech Stack:** Swift 5.10 tools, macOS 14+, Foundation, Observation, UserNotifications, SwiftUI, AppKit (`NSTextView`), XCTest. No new dependencies.

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §3.2 (Sessions, Log), §3.6, §5, §11.5.

**Depends on:** Plan 01 (code shown in `2026-12-01-01-core-run-engine.md`), Plan 02 (`PreferenceKey`, `PreferencesStore`), Plan 04 (`AppModel`, `PanelView`, `PanelSection`, `MoonPhase`, `PillContent`/`DurationFormatter`, the app delegate composition root; code shown in `2026-12-01-04-app-shell-dot.md`). No Plan 03 dependency: `DeviceDisconnectMonitor` takes an injectable observable device list, and Plan 06's final wiring task feeds it from Plan 03's `DeviceCatalog`.

**Assumptions about other plans (verify when executing, adjust only the call sites):**
- `PreferenceKey` has the memberwise initializer `PreferenceKey(name:defaultValue:)` usable inside `LaunchdotCore` (the contract declares `public let name` and `public let defaultValue`).
- Plan 04's `Sources/LaunchdotUI/PanelView.swift` has one `case` per `PanelSection` with an `EmptyView()` body; Task 14 replaces `.sessions` and `.log`.
- Plan 04's `Sources/App/AppDelegate.swift` is the composition root and builds `let sessions = SessionStore()`; Task 14 changes it by the anchors in Plan 04's "Insertion points for later plans" table.
- `AppModel.presentation == .panel` means "the full panel is open".

**Conventions for every task:**
- No comments in code. Names carry the meaning.
- Magic strings live in typed enums or named constants. No `[String: Any]`.
- Commit messages: Conventional Commits, English, no co-author lines.
- Run `swift test --filter <Class>` per task and `swift test` at the end of each task that touches Plan 01 files.

---

## File structure

```
Sources/LaunchdotCore/
  Model/RunEvent+Log.swift            logLine / isUrgent helpers, RunStatus.isLive / canReload      (new)
  Sessions/SessionLog.swift           + totalLineCount, batch append                               (modify)
  Sessions/RunSession.swift           + id/logFileURL init params, stopRequested, applyBatch       (modify)
  Sessions/SessionStore.swift         + logDirectory, notification sink, event pump                (modify)
  Sessions/SessionGrouping.swift      projects that offer "Reload all"                             (new)
  Logs/PathComponent.swift            safe file-system names                                       (new)
  Logs/SessionLogWriter.swift         buffered per-session file + rotation                         (new)
  Logs/LogPruner.swift                7-day pruning + LogPruneScheduler                            (new)
  Logs/EventBatcher.swift             50 ms / 1,000 events batching                                (new)
  Logs/LogLineClassifier.swift        error highlighting rule                                      (new)
  Logs/LogTailCursor.swift            append-only delta + filter over the ring buffer              (new)
  Notifications/NotificationKind.swift      kinds, trigger, policy, SessionNotification            (new)
  Notifications/NotificationDelivering.swift protocol + UNUserNotificationCenter adapter          (new)
  Notifications/SessionNotifier.swift       decides and delivers; device-disconnect detector       (new)
  Terminal/TerminalApp.swift          enum                                                         (new)
  Terminal/TerminalLauncher.swift     tail -F in the chosen terminal                               (new)
  Preferences/SessionPreferences.swift terminalApp, enabledNotifications                          (new)
  Sessions/QuitFlow.swift             QuitChoice, QuitPolicy, QuitPrompting, QuitFlow              (new)
  Sessions/SessionStore+Stop.swift    liveSessions, stopAll                                        (new)
Sources/LaunchdotUI/Run/PillContent.swift  + ReloadText (`.zero` reload renders as "sent")         (modify, Plan 04)
Sources/LaunchdotUI/Sessions/
  SessionStatusGlyph.swift            moon-phase glyph for rows                                    (new)
  AlertQuitPrompt.swift               NSAlert "Stop sessions" / "Keep running"                    (new)
  QuitCoordinator.swift               applicationShouldTerminate reply                             (new)
  SessionActions.swift                intents: reload, restart, stop, open log, open URL           (new)
  SessionsSectionView.swift                                                                        (new)
Sources/LaunchdotUI/Log/
  LogFeed.swift                       throttled, visibility-bound observation loop                 (new)
  LogTextView.swift                   NSTextView wrapper, append-only                              (new)
  LogSectionView.swift                                                                             (new)
Sources/LaunchdotUI/PanelView.swift   replace .sessions and .log cases                             (modify, Plan 04)
Sources/App/AppDelegate.swift         notifier, log store, pruner, quit coordinator                (modify, Plan 04)
Tests/LaunchdotCoreTests/
  NotificationLogicTests.swift  SessionPreferencesTests.swift  SessionApplyBatchTests.swift
  PathComponentTests.swift  SessionLogWriterTests.swift  LogPrunerTests.swift  EventBatcherTests.swift
  SessionStoreLoggingTests.swift  SessionNotifierTests.swift  TerminalLauncherTests.swift
  LogLineClassifierTests.swift  LogTailCursorTests.swift  SessionGroupingTests.swift  QuitFlowTests.swift
Tests/LaunchdotUITests/
  PillContentTests.swift              + "sent" for unknown reload duration                         (modify, Plan 04)
```

---

### Task 1: Notification kinds, trigger rules, policy and preferences

**Files:**
- Create: `Sources/LaunchdotCore/Terminal/TerminalApp.swift`
- Create: `Sources/LaunchdotCore/Notifications/NotificationKind.swift`
- Create: `Sources/LaunchdotCore/Preferences/SessionPreferences.swift`
- Test: `Tests/LaunchdotCoreTests/NotificationLogicTests.swift`
- Test: `Tests/LaunchdotCoreTests/SessionPreferencesTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/NotificationLogicTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class NotificationLogicTests: XCTestCase {
    func testStartedAfterBuildingIsBuildFinished() {
        XCTAssertEqual(NotificationTrigger.kind(for: .started(url: nil), previousStatus: .building, userRequestedStop: false), .buildFinished)
    }

    func testStartedWhileRunningIsIgnored() {
        XCTAssertNil(NotificationTrigger.kind(for: .started(url: nil), previousStatus: .running, userRequestedStop: false))
    }

    func testFailureDuringBuildIsBuildFailed() {
        XCTAssertEqual(NotificationTrigger.kind(for: .failed("x"), previousStatus: .building, userRequestedStop: false), .buildFailed)
        XCTAssertEqual(NotificationTrigger.kind(for: .failed("x"), previousStatus: .starting, userRequestedStop: false), .buildFailed)
    }

    func testFailureWhileRunningIsSessionExited() {
        XCTAssertEqual(NotificationTrigger.kind(for: .failed("x"), previousStatus: .running, userRequestedStop: false), .sessionExited)
    }

    func testSecondFailureIsIgnored() {
        XCTAssertNil(NotificationTrigger.kind(for: .failed("x"), previousStatus: .failed, userRequestedStop: false))
    }

    func testUnexpectedExitIsSessionExited() {
        XCTAssertEqual(NotificationTrigger.kind(for: .exited(0), previousStatus: .running, userRequestedStop: false), .sessionExited)
    }

    func testExitAfterFailureIsIgnored() {
        XCTAssertNil(NotificationTrigger.kind(for: .exited(1), previousStatus: .failed, userRequestedStop: false))
    }

    func testExitAfterUserStopIsIgnored() {
        XCTAssertNil(NotificationTrigger.kind(for: .exited(0), previousStatus: .running, userRequestedStop: true))
    }

    func testLogAndReloadNeverNotify() {
        XCTAssertNil(NotificationTrigger.kind(for: .log("x"), previousStatus: .running, userRequestedStop: false))
        XCTAssertNil(NotificationTrigger.kind(for: .reloaded(.milliseconds(1)), previousStatus: .reloading, userRequestedStop: false))
    }

    func testDisabledKindIsNeverDelivered() {
        XCTAssertFalse(NotificationPolicy.shouldDeliver(.buildFailed, enabled: [.buildFinished], panelOpen: false))
    }

    func testBuildFinishedIsSuppressedWhilePanelIsOpen() {
        XCTAssertFalse(NotificationPolicy.shouldDeliver(.buildFinished, enabled: Set(NotificationKind.allCases), panelOpen: true))
        XCTAssertTrue(NotificationPolicy.shouldDeliver(.buildFinished, enabled: Set(NotificationKind.allCases), panelOpen: false))
    }

    func testOtherKindsIgnorePanelState() {
        for kind in [NotificationKind.buildFailed, .sessionExited, .deviceDisconnected] {
            XCTAssertTrue(NotificationPolicy.shouldDeliver(kind, enabled: Set(NotificationKind.allCases), panelOpen: true))
        }
    }

    func testNotificationTextUsesSessionDescriptionAndDetail() {
        let id = UUID()
        let failed = SessionNotification.make(kind: .buildFailed, sessionID: id, projectName: "demo", targetName: "dev", deviceName: "iPhone 17", detail: "Xcode build failed")
        XCTAssertEqual(failed.title, "Build failed")
        XCTAssertEqual(failed.body, "demo · dev on iPhone 17: Xcode build failed")
        let finished = SessionNotification.make(kind: .buildFinished, sessionID: id, projectName: "demo", targetName: "dev", deviceName: "iPhone 17", detail: nil)
        XCTAssertEqual(finished.title, "Build finished")
        XCTAssertEqual(finished.body, "demo · dev on iPhone 17")
        XCTAssertEqual(finished.identifier, "buildFinished-\(id.uuidString)")
    }
}
```

`Tests/LaunchdotCoreTests/SessionPreferencesTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class SessionPreferencesTests: XCTestCase {
    private func store() -> PreferencesStore {
        PreferencesStore(defaults: UserDefaults(suiteName: "launchdot.tests.\(UUID().uuidString)")!)
    }

    func testDefaults() {
        let preferences = store()
        XCTAssertEqual(preferences.value(for: SessionPreferences.terminalApp), .terminal)
        XCTAssertEqual(preferences.value(for: SessionPreferences.enabledNotifications), Set(NotificationKind.allCases))
    }

    func testRoundTrip() {
        let preferences = store()
        preferences.set(TerminalApp.ghostty, for: SessionPreferences.terminalApp)
        preferences.set([NotificationKind.buildFailed], for: SessionPreferences.enabledNotifications)
        XCTAssertEqual(preferences.value(for: SessionPreferences.terminalApp), .ghostty)
        XCTAssertEqual(preferences.value(for: SessionPreferences.enabledNotifications), [.buildFailed])
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter NotificationLogicTests`
Expected: build failure, `cannot find 'NotificationTrigger' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Terminal/TerminalApp.swift`:

```swift
public enum TerminalApp: String, Codable, CaseIterable, Sendable {
    case terminal
    case iterm
    case ghostty
    case xirp
}
```

`Sources/LaunchdotCore/Notifications/NotificationKind.swift`:

```swift
import Foundation

public enum NotificationKind: String, Codable, CaseIterable, Sendable {
    case buildFinished
    case buildFailed
    case sessionExited
    case deviceDisconnected
}

public enum NotificationTrigger {
    private static let buildStatuses: Set<RunStatus> = [.starting, .building]

    public static func kind(for event: RunEvent, previousStatus: RunStatus, userRequestedStop: Bool) -> NotificationKind? {
        switch event {
        case .started:
            return buildStatuses.contains(previousStatus) ? .buildFinished : nil
        case .failed:
            if previousStatus == .failed { return nil }
            return buildStatuses.contains(previousStatus) ? .buildFailed : .sessionExited
        case .exited:
            if userRequestedStop || previousStatus == .failed || previousStatus == .stopped { return nil }
            return .sessionExited
        case .log, .progress, .reloaded:
            return nil
        }
    }
}

public enum NotificationPolicy {
    public static func shouldDeliver(_ kind: NotificationKind, enabled: Set<NotificationKind>, panelOpen: Bool) -> Bool {
        guard enabled.contains(kind) else { return false }
        if kind == .buildFinished { return !panelOpen }
        return true
    }
}

public struct SessionNotification: Equatable, Sendable {
    public let kind: NotificationKind
    public let sessionID: UUID
    public let title: String
    public let body: String

    public var identifier: String { "\(kind.rawValue)-\(sessionID.uuidString)" }

    public static func make(
        kind: NotificationKind,
        sessionID: UUID,
        projectName: String,
        targetName: String,
        deviceName: String,
        detail: String?
    ) -> SessionNotification {
        let description = "\(projectName) · \(targetName) on \(deviceName)"
        let body = detail.map { "\(description): \($0)" } ?? description
        return SessionNotification(kind: kind, sessionID: sessionID, title: title(for: kind), body: body)
    }

    private static func title(for kind: NotificationKind) -> String {
        switch kind {
        case .buildFinished: return "Build finished"
        case .buildFailed: return "Build failed"
        case .sessionExited: return "Session exited"
        case .deviceDisconnected: return "Device disconnected"
        }
    }
}
```

`Sources/LaunchdotCore/Preferences/SessionPreferences.swift`:

```swift
public enum SessionPreferences {
    public static let terminalApp = PreferenceKey<TerminalApp>(name: "session.terminalApp", defaultValue: .terminal)
    public static let enabledNotifications = PreferenceKey<Set<NotificationKind>>(
        name: "session.enabledNotifications",
        defaultValue: Set(NotificationKind.allCases)
    )
}
```

- [ ] **Step 4: Run to verify pass**

Run: `swift test --filter NotificationLogicTests && swift test --filter SessionPreferencesTests`
Expected: `Executed 13 tests, with 0 failures` then `Executed 2 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Terminal Sources/LaunchdotCore/Notifications Sources/LaunchdotCore/Preferences/SessionPreferences.swift Tests/LaunchdotCoreTests/NotificationLogicTests.swift Tests/LaunchdotCoreTests/SessionPreferencesTests.swift
git commit -m "feat(notifications): add notification kinds, trigger rules, policy and preferences"
```

---

### Task 2: Plan 01 session changes — batch apply, log counters, stop flag

Modifies Plan 01 Task 9 files. Existing `SessionStoreTests` keep compiling unchanged (`SessionStore()` and `session.apply(_:)` stay).

**Files:**
- Create: `Sources/LaunchdotCore/Model/RunEvent+Log.swift`
- Modify (replace whole file): `Sources/LaunchdotCore/Sessions/SessionLog.swift`
- Modify (replace whole file): `Sources/LaunchdotCore/Sessions/RunSession.swift`
- Test: `Tests/LaunchdotCoreTests/SessionApplyBatchTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/SessionApplyBatchTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
final class SessionApplyBatchTests: XCTestCase {
    private func makeSession(id: UUID = UUID(), logFileURL: URL? = nil) -> RunSession {
        RunSession(
            id: id,
            project: Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo")),
            target: Target(name: "dev"),
            device: Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator),
            handle: FakeRunHandle(),
            logFileURL: logFileURL
        )
    }

    func testBatchAppendsLogAndProgressLinesInOrderAndCountsThem() {
        let session = makeSession()
        session.applyBatch([.log("a"), .progress("b"), .log("c")])
        XCTAssertEqual(session.log.lines.elements, ["a", "b", "c"])
        XCTAssertEqual(session.log.totalLineCount, 3)
        XCTAssertEqual(session.status, .building)
    }

    func testTotalLineCountKeepsGrowingPastCapacity() {
        let session = makeSession()
        session.applyBatch((0..<(SessionLog.capacity + 5)).map { .log("l\($0)") })
        XCTAssertEqual(session.log.lines.count, SessionLog.capacity)
        XCTAssertEqual(session.log.totalLineCount, SessionLog.capacity + 5)
    }

    func testBatchReturnsTriggeredNotifications() {
        let session = makeSession()
        let kinds = session.applyBatch([.progress("Building"), .started(url: nil), .failed("boom")])
        XCTAssertEqual(kinds, [.buildFinished, .sessionExited])
    }

    func testBuildFailureThenExitNotifiesOnce() {
        let session = makeSession()
        let kinds = session.applyBatch([.progress("Building"), .failed("Xcode"), .exited(1)])
        XCTAssertEqual(kinds, [.buildFailed])
        XCTAssertEqual(session.status, .failed)
    }

    func testUserStopSuppressesExitNotification() {
        let session = makeSession()
        session.applyBatch([.started(url: nil)])
        session.markStopRequested()
        XCTAssertEqual(session.applyBatch([.exited(0)]), [])
        XCTAssertEqual(session.status, .stopped)
    }

    func testSessionKeepsGivenIdentityAndLogFile() {
        let id = UUID()
        let file = URL(fileURLWithPath: "/tmp/x.log")
        let session = makeSession(id: id, logFileURL: file)
        XCTAssertEqual(session.id, id)
        XCTAssertEqual(session.logFileURL, file)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter SessionApplyBatchTests`
Expected: build failure, `extra argument 'id' in call`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Model/RunEvent+Log.swift`:

```swift
extension RunEvent {
    var logLine: String? {
        switch self {
        case .log(let line): return line
        case .progress(let message): return message
        case .started, .reloaded, .failed, .exited: return nil
        }
    }

    var isUrgent: Bool {
        switch self {
        case .log, .progress: return false
        case .started, .reloaded, .failed, .exited: return true
        }
    }
}

extension RunStatus {
    public var isLive: Bool {
        switch self {
        case .starting, .building, .running, .reloading: return true
        case .stopped, .failed: return false
        }
    }

    public var canReload: Bool { self == .running }
}
```

`Sources/LaunchdotCore/Sessions/SessionLog.swift` (replace):

```swift
import Observation

@MainActor
@Observable
public final class SessionLog {
    public static let capacity = 5_000

    public private(set) var lines = RingBuffer<String>(capacity: SessionLog.capacity)
    public private(set) var totalLineCount = 0

    public init() {}

    func append(_ line: String) {
        append(contentsOf: [line])
    }

    func append(contentsOf newLines: [String]) {
        guard !newLines.isEmpty else { return }
        lines.append(contentsOf: newLines)
        totalLineCount += newLines.count
    }
}
```

`Sources/LaunchdotCore/Sessions/RunSession.swift` (replace). Before: `public let id = UUID()`, init without `id`/`logFileURL`, `apply(_:)` switch. After:

```swift
import Foundation
import Observation

@MainActor
@Observable
public final class RunSession: Identifiable {
    public let id: UUID
    public let project: Project
    public let target: Target
    public let device: Device
    public let startedAt = Date()
    public let logFileURL: URL?
    public private(set) var status: RunStatus = .starting
    public private(set) var webURL: URL?
    public private(set) var lastReload: Duration?
    public private(set) var failureSummary: String?
    public private(set) var stopRequested = false
    @ObservationIgnored public let log = SessionLog()
    @ObservationIgnored let handle: any RunHandle

    init(id: UUID = UUID(), project: Project, target: Target, device: Device, handle: any RunHandle, logFileURL: URL? = nil) {
        self.id = id
        self.project = project
        self.target = target
        self.device = device
        self.handle = handle
        self.logFileURL = logFileURL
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

    func markStopRequested() {
        stopRequested = true
    }

    func apply(_ event: RunEvent) {
        applyBatch([event])
    }

    @discardableResult
    func applyBatch(_ events: [RunEvent]) -> [NotificationKind] {
        var lines: [String] = []
        var triggered: [NotificationKind] = []
        for event in events {
            let previous = status
            if let line = event.logLine {
                lines.append(line)
            }
            applyStatus(of: event)
            if let kind = NotificationTrigger.kind(for: event, previousStatus: previous, userRequestedStop: stopRequested) {
                triggered.append(kind)
            }
        }
        log.append(contentsOf: lines)
        return triggered
    }

    private func applyStatus(of event: RunEvent) {
        switch event {
        case .log:
            break
        case .progress:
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

- [ ] **Step 4: Run the new test and the Plan 01 suite**

Run: `swift test --filter SessionApplyBatchTests`
Expected: `Executed 6 tests, with 0 failures`.
Run: `swift test`
Expected: all tests pass, 0 failures (the Plan 01 `SessionStoreTests` are unchanged and still green).

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Model/RunEvent+Log.swift Sources/LaunchdotCore/Sessions Tests/LaunchdotCoreTests/SessionApplyBatchTests.swift
git commit -m "feat(sessions): apply events in batches, count log lines and track stop requests"
```

---

### Task 3: SessionLogWriter with 64 KB buffering and 50 MB rotation

Spec §5 (path per session) and §11.5 (64 KB buffer, one `FileHandle`, flushed at batch end and on exit, rotation at 50 MB). Design decisions:
- Each `append` call is one batch: lines are encoded into a 64 KB buffer, written whenever the buffer would overflow, and always written at the end of the call. So one batch costs `ceil(bytes / 64 KB)` write syscalls, never one per line.
- Rotation is checked before each buffer write: if the active file is non-empty and the write would push it past `rotateAtBytes`, the active file becomes `<session-id>.1.log` (replacing any previous one) and a fresh `<session-id>.log` starts. This bounds a session to about 2 × `rotateAtBytes`. Granularity is one buffer chunk (at most 64 KB plus one line).
- The writer never throws into the log pipeline: an I/O failure is recorded in `failure` and later appends are dropped, so a full disk cannot stall `flutter run`.

**Files:**
- Create: `Sources/LaunchdotCore/Logs/PathComponent.swift`
- Create: `Sources/LaunchdotCore/Logs/SessionLogWriter.swift`
- Test: `Tests/LaunchdotCoreTests/PathComponentTests.swift`
- Test: `Tests/LaunchdotCoreTests/SessionLogWriterTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/PathComponentTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class PathComponentTests: XCTestCase {
    func testPlainNameIsUnchanged() {
        XCTAssertEqual(PathComponent.sanitized("isa-atende"), "isa-atende")
    }

    func testSeparatorsAreReplaced() {
        XCTAssertEqual(PathComponent.sanitized("a/b:c"), "a_b_c")
    }

    func testLeadingDotIsReplaced() {
        XCTAssertEqual(PathComponent.sanitized(".hidden"), "_hidden")
    }

    func testEmptyNameBecomesPlaceholder() {
        XCTAssertEqual(PathComponent.sanitized("  "), "_")
    }
}
```

`Tests/LaunchdotCoreTests/SessionLogWriterTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class SessionLogWriterTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-logs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    func testWritesLinesUnderProjectFolder() async throws {
        let directory = try makeDirectory()
        let id = UUID()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: id, rotateAtBytes: 1_000_000)
        await writer.append(["one", "two"])
        await writer.close()
        XCTAssertEqual(writer.fileURL, directory.appendingPathComponent("demo/\(id.uuidString).log"))
        XCTAssertEqual(try read(writer.fileURL), "one\ntwo\n")
    }

    func testBatchIsOnDiskBeforeClose() async throws {
        let directory = try makeDirectory()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: UUID(), rotateAtBytes: 1_000_000)
        await writer.append(["visible"])
        XCTAssertEqual(try read(writer.fileURL), "visible\n")
        await writer.close()
    }

    func testBatchesAreAppended() async throws {
        let directory = try makeDirectory()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: UUID(), rotateAtBytes: 1_000_000)
        await writer.append(["a"])
        await writer.append(["b", "c"])
        await writer.close()
        XCTAssertEqual(try read(writer.fileURL), "a\nb\nc\n")
    }

    func testBatchLargerThanBufferIsFullyWritten() async throws {
        let directory = try makeDirectory()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: UUID(), rotateAtBytes: 100_000_000)
        let lines = (0..<5_000).map { "line \($0) " + String(repeating: "x", count: 90) }
        await writer.append(lines)
        await writer.close()
        let written = try read(writer.fileURL).split(separator: "\n", omittingEmptySubsequences: false)
        XCTAssertEqual(written.count, 5_001)
        XCTAssertEqual(String(written[0]).hasPrefix("line 0 "), true)
        XCTAssertEqual(String(written[4_999]).hasPrefix("line 4999 "), true)
    }

    func testRotationMovesFullFileAside() async throws {
        let directory = try makeDirectory()
        let id = UUID()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: id, rotateAtBytes: 20)
        await writer.append(["aaaaaaaaa"])
        await writer.append(["bbbbbbbbb"])
        await writer.append(["ccccccccc"])
        await writer.close()
        let rotated = directory.appendingPathComponent("demo/\(id.uuidString).1.log")
        XCTAssertEqual(try read(rotated), "aaaaaaaaa\nbbbbbbbbb\n")
        XCTAssertEqual(try read(writer.fileURL), "ccccccccc\n")
    }

    func testSecondRotationReplacesPreviousRotatedFile() async throws {
        let directory = try makeDirectory()
        let id = UUID()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: id, rotateAtBytes: 20)
        for line in ["aaaaaaaaa", "bbbbbbbbb", "ccccccccc", "ddddddddd", "eeeeeeeee"] {
            await writer.append([line])
        }
        await writer.close()
        let rotated = directory.appendingPathComponent("demo/\(id.uuidString).1.log")
        XCTAssertEqual(try read(rotated), "ccccccccc\nddddddddd\n")
        XCTAssertEqual(try read(writer.fileURL), "eeeeeeeee\n")
    }

    func testAppendAfterCloseIsIgnored() async throws {
        let directory = try makeDirectory()
        let writer = SessionLogWriter(directory: directory, projectName: "demo", sessionID: UUID(), rotateAtBytes: 1_000_000)
        await writer.append(["kept"])
        await writer.close()
        await writer.append(["dropped"])
        XCTAssertEqual(try read(writer.fileURL), "kept\n")
    }

    func testUnwritableDirectoryRecordsFailureWithoutThrowing() async {
        let writer = SessionLogWriter(directory: URL(fileURLWithPath: "/dev/null/launchdot"), projectName: "demo", sessionID: UUID(), rotateAtBytes: 1_000)
        await writer.append(["lost"])
        let failure = await writer.failure
        XCTAssertNotNil(failure)
    }

    func testProjectNameIsSanitized() async throws {
        let directory = try makeDirectory()
        let writer = SessionLogWriter(directory: directory, projectName: "a/b", sessionID: UUID(), rotateAtBytes: 1_000)
        XCTAssertEqual(writer.fileURL.deletingLastPathComponent().lastPathComponent, "a_b")
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter SessionLogWriterTests`
Expected: build failure, `cannot find 'SessionLogWriter' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Logs/PathComponent.swift`:

```swift
import Foundation

public enum PathComponent {
    private static let forbidden: Set<Character> = ["/", ":", "\\", "\0"]
    private static let placeholder = "_"

    public static func sanitized(_ name: String) -> String {
        var result = String(name.map { forbidden.contains($0) ? Character(placeholder) : $0 })
        result = result.trimmingCharacters(in: .whitespaces)
        if result.hasPrefix(".") {
            result = placeholder + String(result.dropFirst())
        }
        return result.isEmpty ? placeholder : result
    }
}
```

`Sources/LaunchdotCore/Logs/SessionLogWriter.swift`:

```swift
import Foundation

public enum SessionLogWriterError: Error, Equatable, Sendable {
    case cannotCreateFile
    case writeFailed(String)
}

public actor SessionLogWriter {
    public static let bufferLimit = 64 * 1024
    public static let defaultRotationBytes = 50 * 1024 * 1024

    public static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Launchdot", isDirectory: true)
    }

    public nonisolated let fileURL: URL
    private let rotatedURL: URL
    private let rotateAtBytes: Int
    private var handle: FileHandle?
    private var currentSize = 0
    private var buffer = Data()
    private var isClosed = false
    public private(set) var failure: SessionLogWriterError?

    public init(directory: URL, projectName: String, sessionID: UUID, rotateAtBytes: Int) {
        let folder = directory.appendingPathComponent(PathComponent.sanitized(projectName), isDirectory: true)
        fileURL = folder.appendingPathComponent("\(sessionID.uuidString).log")
        rotatedURL = folder.appendingPathComponent("\(sessionID.uuidString).1.log")
        self.rotateAtBytes = rotateAtBytes
        buffer.reserveCapacity(Self.bufferLimit)
    }

    public func append(_ lines: [String]) async {
        guard !isClosed, failure == nil else { return }
        for line in lines {
            let encoded = Data((line + "\n").utf8)
            if !buffer.isEmpty, buffer.count + encoded.count > Self.bufferLimit {
                writeBuffer()
            }
            buffer.append(encoded)
        }
        writeBuffer()
    }

    public func close() async {
        guard !isClosed else { return }
        writeBuffer()
        isClosed = true
        try? handle?.close()
        handle = nil
    }

    private func writeBuffer() {
        guard !buffer.isEmpty else { return }
        defer { buffer.removeAll(keepingCapacity: true) }
        do {
            if currentSize > 0, currentSize + buffer.count > rotateAtBytes {
                try rotate()
            }
            let destination = try openHandle()
            try destination.write(contentsOf: buffer)
            currentSize += buffer.count
        } catch {
            failure = (error as? SessionLogWriterError) ?? .writeFailed(String(describing: error))
        }
    }

    private func openHandle() throws -> FileHandle {
        if let handle { return handle }
        let manager = FileManager.default
        try manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !manager.fileExists(atPath: fileURL.path) {
            guard manager.createFile(atPath: fileURL.path, contents: nil) else {
                throw SessionLogWriterError.cannotCreateFile
            }
        }
        let opened = try FileHandle(forWritingTo: fileURL)
        currentSize = Int(try opened.seekToEnd())
        handle = opened
        return opened
    }

    private func rotate() throws {
        try handle?.close()
        handle = nil
        let manager = FileManager.default
        if manager.fileExists(atPath: rotatedURL.path) {
            try manager.removeItem(at: rotatedURL)
        }
        try manager.moveItem(at: fileURL, to: rotatedURL)
        currentSize = 0
    }
}
```

- [ ] **Step 4: Run to verify pass**

Run: `swift test --filter PathComponentTests && swift test --filter SessionLogWriterTests`
Expected: `Executed 4 tests, with 0 failures` then `Executed 9 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Logs Tests/LaunchdotCoreTests/PathComponentTests.swift Tests/LaunchdotCoreTests/SessionLogWriterTests.swift
git commit -m "feat(logs): add buffered session log writer with rotation"
```

---

### Task 4: LogPruner and its daily scheduler

Spec §5 (7 days) and §11.5 (once a day at `.background` QoS). The daily run uses `NSBackgroundActivityScheduler` (system-coordinated, no Launchdot timer, so the idle-wakeup budget of §11.1 holds) plus one prune shortly after launch on a background-QoS task. Only regular files with the `log` extension are ever removed; project folders left empty are removed, the root never.

**Files:**
- Create: `Sources/LaunchdotCore/Logs/LogPruner.swift`
- Test: `Tests/LaunchdotCoreTests/LogPrunerTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class LogPrunerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 24 * 60 * 60

    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-prune-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    @discardableResult
    private func makeFile(_ path: String, in root: URL, ageDays: Double) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data("x".utf8))
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-ageDays * day)], ofItemAtPath: url.path)
        return url
    }

    private let sevenDays = Duration.seconds(7 * 24 * 60 * 60)

    func testRemovesOnlyFilesOlderThanAge() throws {
        let root = try makeRoot()
        let old = try makeFile("demo/old.log", in: root, ageDays: 8)
        let fresh = try makeFile("demo/fresh.log", in: root, ageDays: 6)
        XCTAssertEqual(try LogPruner.prune(directory: root, olderThan: sevenDays, now: now), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path))
    }

    func testRotatedFilesArePrunedToo() throws {
        let root = try makeRoot()
        let rotated = try makeFile("demo/abc.1.log", in: root, ageDays: 9)
        XCTAssertEqual(try LogPruner.prune(directory: root, olderThan: sevenDays, now: now), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: rotated.path))
    }

    func testIgnoresFilesThatAreNotLogs() throws {
        let root = try makeRoot()
        let notes = try makeFile("demo/notes.txt", in: root, ageDays: 30)
        XCTAssertEqual(try LogPruner.prune(directory: root, olderThan: sevenDays, now: now), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: notes.path))
    }

    func testRemovesEmptiedProjectFolderButKeepsRootAndNonEmptyFolders() throws {
        let root = try makeRoot()
        try makeFile("gone/old.log", in: root, ageDays: 10)
        try makeFile("stays/old.log", in: root, ageDays: 10)
        let fresh = try makeFile("stays/fresh.log", in: root, ageDays: 1)
        XCTAssertEqual(try LogPruner.prune(directory: root, olderThan: sevenDays, now: now), 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("gone").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.path))
    }

    func testMissingDirectoryReturnsZero() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-missing-\(UUID().uuidString)")
        XCTAssertEqual(try LogPruner.prune(directory: missing, olderThan: sevenDays, now: now), 0)
    }

    func testSchedulerPruneNowUsesRetention() throws {
        let root = try makeRoot()
        let old = try makeFile("demo/old.log", in: root, ageDays: 8)
        let scheduler = LogPruneScheduler(directory: root)
        XCTAssertEqual(scheduler.pruneNow(now: now), 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter LogPrunerTests`
Expected: build failure, `cannot find 'LogPruner' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Logs/LogPruner.swift`:

```swift
import Foundation

public struct LogPruner: Sendable {
    public static let retention: Duration = .seconds(7 * 24 * 60 * 60)
    private static let logExtension = "log"

    public static func prune(directory: URL, olderThan age: Duration, now: Date) throws -> Int {
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else { return 0 }
        let cutoff = now.addingTimeInterval(-Double(age.components.seconds))
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let enumerator = manager.enumerator(at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
            return 0
        }
        var expired: [URL] = []
        while let url = enumerator.nextObject() as? URL {
            guard url.pathExtension == logExtension else { continue }
            let values = try url.resourceValues(forKeys: Set(keys))
            guard values.isRegularFile == true, let modified = values.contentModificationDate, modified < cutoff else { continue }
            expired.append(url)
        }
        var folders: Set<URL> = []
        for url in expired {
            try manager.removeItem(at: url)
            folders.insert(url.deletingLastPathComponent())
        }
        for folder in folders where folder.path != directory.path {
            if (try? manager.contentsOfDirectory(atPath: folder.path))?.isEmpty == true {
                try? manager.removeItem(at: folder)
            }
        }
        return expired.count
    }
}

public final class LogPruneScheduler: @unchecked Sendable {
    private static let identifier = "com.launchdot.log-pruning"
    private static let interval: TimeInterval = 24 * 60 * 60
    private static let tolerance: TimeInterval = 60 * 60

    private let directory: URL
    private let scheduler = NSBackgroundActivityScheduler(identifier: LogPruneScheduler.identifier)

    public init(directory: URL) {
        self.directory = directory
    }

    public func start() {
        scheduler.interval = Self.interval
        scheduler.tolerance = Self.tolerance
        scheduler.repeats = true
        scheduler.qualityOfService = .background
        scheduler.schedule { [directory] completion in
            _ = try? LogPruner.prune(directory: directory, olderThan: LogPruner.retention, now: Date())
            completion(.finished)
        }
        Task.detached(priority: .background) { [directory] in
            _ = try? LogPruner.prune(directory: directory, olderThan: LogPruner.retention, now: Date())
        }
    }

    public func stop() {
        scheduler.invalidate()
    }

    @discardableResult
    public func pruneNow(now: Date = Date()) -> Int {
        (try? LogPruner.prune(directory: directory, olderThan: LogPruner.retention, now: now)) ?? 0
    }
}
```

- [ ] **Step 4: Run to verify pass**

Run: `swift test --filter LogPrunerTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Logs/LogPruner.swift Tests/LaunchdotCoreTests/LogPrunerTests.swift
git commit -m "feat(logs): prune session logs older than seven days"
```

---

### Task 5: EventBatcher (50 ms / 1,000 events)

Spec §11.5: events are handed out in batches, every 50 ms or 1,000 events, whichever first. Log and progress lines wait for the batch; urgent events (`started`, `reloaded`, `failed`, `exited`) flush immediately together with everything pending before them, so ordering is preserved and the pill reacts without a 50 ms delay.

**Files:**
- Create: `Sources/LaunchdotCore/Logs/EventBatcher.swift`
- Test: `Tests/LaunchdotCoreTests/EventBatcherTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

final class EventBatcherTests: XCTestCase {
    func testLogsWaitForTheIntervalAndArriveTogether() async {
        let batcher = EventBatcher(interval: .milliseconds(50), maxEvents: 1_000)
        var iterator = batcher.batches.makeAsyncIterator()
        let start = ContinuousClock.now
        await batcher.add(.log("a"))
        await batcher.add(.log("b"))
        await batcher.add(.progress("c"))
        let batch = await iterator.next()
        XCTAssertEqual(batch, [.log("a"), .log("b"), .progress("c")])
        XCTAssertGreaterThanOrEqual(start.duration(to: .now), .milliseconds(40))
        await batcher.finish()
    }

    func testReachingMaxEventsFlushesImmediately() async {
        let batcher = EventBatcher(interval: .seconds(30), maxEvents: 3)
        var iterator = batcher.batches.makeAsyncIterator()
        for index in 0..<7 {
            await batcher.add(.log("l\(index)"))
        }
        let first = await iterator.next()
        let second = await iterator.next()
        XCTAssertEqual(first, [.log("l0"), .log("l1"), .log("l2")])
        XCTAssertEqual(second, [.log("l3"), .log("l4"), .log("l5")])
        await batcher.finish()
        let third = await iterator.next()
        XCTAssertEqual(third, [.log("l6")])
        let end = await iterator.next()
        XCTAssertNil(end)
    }

    func testUrgentEventFlushesPendingLogsWithIt() async {
        let batcher = EventBatcher(interval: .seconds(30), maxEvents: 1_000)
        var iterator = batcher.batches.makeAsyncIterator()
        await batcher.add(.log("a"))
        await batcher.add(.log("b"))
        await batcher.add(.started(url: nil))
        let batch = await iterator.next()
        XCTAssertEqual(batch, [.log("a"), .log("b"), .started(url: nil)])
        await batcher.finish()
    }

    func testFinishFlushesRemainderThenEndsStream() async {
        let batcher = EventBatcher(interval: .seconds(30), maxEvents: 1_000)
        var iterator = batcher.batches.makeAsyncIterator()
        await batcher.add(.log("tail"))
        await batcher.finish()
        let batch = await iterator.next()
        XCTAssertEqual(batch, [.log("tail")])
        let end = await iterator.next()
        XCTAssertNil(end)
    }

    func testFinishWithNothingPendingEmitsNoEmptyBatch() async {
        let batcher = EventBatcher()
        var iterator = batcher.batches.makeAsyncIterator()
        await batcher.finish()
        let end = await iterator.next()
        XCTAssertNil(end)
    }

    func testEventsAfterFinishAreDropped() async {
        let batcher = EventBatcher()
        var iterator = batcher.batches.makeAsyncIterator()
        await batcher.finish()
        await batcher.add(.log("late"))
        let end = await iterator.next()
        XCTAssertNil(end)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter EventBatcherTests`
Expected: build failure, `cannot find 'EventBatcher' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Logs/EventBatcher.swift`:

```swift
public actor EventBatcher {
    public static let defaultInterval: Duration = .milliseconds(50)
    public static let defaultMaxEvents = 1_000

    public nonisolated let batches: AsyncStream<[RunEvent]>
    private let continuation: AsyncStream<[RunEvent]>.Continuation
    private let interval: Duration
    private let maxEvents: Int
    private var pending: [RunEvent] = []
    private var flushTask: Task<Void, Never>?
    private var isFinished = false

    public init(interval: Duration = EventBatcher.defaultInterval, maxEvents: Int = EventBatcher.defaultMaxEvents) {
        let (stream, continuation) = AsyncStream.makeStream(of: [RunEvent].self, bufferingPolicy: .unbounded)
        batches = stream
        self.continuation = continuation
        self.interval = interval
        self.maxEvents = maxEvents
    }

    public func add(_ event: RunEvent) {
        guard !isFinished else { return }
        pending.append(event)
        if event.isUrgent || pending.count >= maxEvents {
            flush()
        } else if flushTask == nil {
            scheduleFlush()
        }
    }

    public func finish() {
        guard !isFinished else { return }
        flush()
        isFinished = true
        continuation.finish()
    }

    private func scheduleFlush() {
        flushTask = Task { [interval] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            self.flush()
        }
    }

    private func flush() {
        flushTask?.cancel()
        flushTask = nil
        guard !pending.isEmpty else { return }
        let batch = pending
        pending = []
        continuation.yield(batch)
    }
}
```

- [ ] **Step 4: Run to verify pass**

Run: `swift test --filter EventBatcherTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Logs/EventBatcher.swift Tests/LaunchdotCoreTests/EventBatcherTests.swift
git commit -m "feat(logs): batch run events every 50 ms or 1,000 events"
```

---

### Task 6: Wire SessionStore — event pump, log file, notification sink

Modifies Plan 01 `SessionStore` (Task 9). `SessionStore()` keeps working (no log directory, no sink), so Plan 01 tests are untouched. The pump:

```
handle.events ─▶ EventBatcher (detached, .utility) ─▶ batch ─▶ main actor: session.applyBatch (ring buffer + status + triggers) ─▶ sink
                                                           └─▶ SessionLogWriter.append(lines of the batch)
```

The main actor is touched once per batch, never per line, and the handle's pipe is drained by Plan 01's `ChildProcess` independently of this pipeline.

**Files:**
- Create: `Sources/LaunchdotCore/Notifications/SessionNotificationSink.swift`
- Modify (replace whole file): `Sources/LaunchdotCore/Sessions/SessionStore.swift`
- Test: `Tests/LaunchdotCoreTests/SessionStoreLoggingTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/SessionStoreLoggingTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
private final class RecordingSink: SessionNotificationSink {
    private(set) var received: [NotificationKind] = []

    func notify(_ kinds: [NotificationKind], for session: RunSession) {
        received.append(contentsOf: kinds)
    }
}

@MainActor
final class SessionStoreLoggingTests: XCTestCase {
    private let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
    private let dev = Target(name: "dev")
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)

    private func makeLogDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func fileText(_ session: RunSession) -> String {
        guard let url = session.logFileURL else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    func testLinesReachRingBufferAndFile() async throws {
        let directory = try makeLogDirectory()
        let handle = FakeRunHandle()
        let store = SessionStore(logDirectory: directory)
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.log("flutter: hello"))
        handle.emit(.progress("Running Xcode build..."))
        try await eventually { await MainActor.run { session.log.lines.count == 2 } }
        try await eventually { await MainActor.run { self.fileText(session) == "flutter: hello\nRunning Xcode build...\n" } }
        XCTAssertEqual(session.logFileURL?.deletingLastPathComponent().lastPathComponent, "demo")
        XCTAssertEqual(session.logFileURL?.lastPathComponent, "\(session.id.uuidString).log")
        await store.stop(session)
    }

    func testNoLogDirectoryMeansNoFile() async throws {
        let store = SessionStore()
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [FakeRunHandle()]))
        XCTAssertNil(session.logFileURL)
        await store.stop(session)
    }

    func testBurstIsFullyDeliveredToBufferAndFile() async throws {
        let directory = try makeLogDirectory()
        let handle = FakeRunHandle()
        let store = SessionStore(logDirectory: directory)
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        for index in 0..<3_000 {
            handle.emit(.log("line \(index)"))
        }
        try await eventually { await MainActor.run { session.log.totalLineCount == 3_000 } }
        XCTAssertEqual(session.log.lines.elements.last, "line 2999")
        try await eventually { await MainActor.run { self.fileText(session).split(separator: "\n").count == 3_000 } }
        await store.stop(session)
    }

    func testBuildFinishedReachesSink() async throws {
        let handle = FakeRunHandle()
        let sink = RecordingSink()
        let store = SessionStore(notificationSink: sink)
        _ = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.progress("Building"))
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { sink.received == [.buildFinished] } }
    }

    func testUserStopDoesNotNotifyExit() async throws {
        let handle = FakeRunHandle()
        let sink = RecordingSink()
        let store = SessionStore(notificationSink: sink)
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.started(url: nil))
        try await eventually { await MainActor.run { session.status == .running } }
        await store.stop(session)
        try await eventually { await MainActor.run { session.status == .stopped } }
        XCTAssertEqual(sink.received, [.buildFinished])
    }

    func testUnexpectedExitNotifiesSessionExited() async throws {
        let handle = FakeRunHandle()
        let sink = RecordingSink()
        let store = SessionStore(notificationSink: sink)
        let session = try await store.start(project: project, target: dev, device: iPhone, provider: FakeProvider(handles: [handle]))
        handle.emit(.started(url: nil))
        handle.emit(.exited(0))
        try await eventually { await MainActor.run { session.status == .stopped } }
        XCTAssertEqual(sink.received, [.buildFinished, .sessionExited])
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter SessionStoreLoggingTests`
Expected: build failure, `cannot find type 'SessionNotificationSink' in scope`.

- [ ] **Step 3: Implement the sink protocol**

`Sources/LaunchdotCore/Notifications/SessionNotificationSink.swift`:

```swift
public protocol SessionNotificationSink: AnyObject, Sendable {
    @MainActor func notify(_ kinds: [NotificationKind], for session: RunSession)
}
```

- [ ] **Step 4: Replace SessionStore**

Before (Plan 01): `public init() {}`, `start` appended the session and ran `Task { [weak session] in for await event in handle.events { session?.apply(event) } }`, `stop` only awaited `handle.stop()`.

After, `Sources/LaunchdotCore/Sessions/SessionStore.swift`:

```swift
import Foundation
import Observation

@MainActor
@Observable
public final class SessionStore {
    public private(set) var sessions: [RunSession] = []
    @ObservationIgnored private let logDirectory: URL?
    @ObservationIgnored private let rotateAtBytes: Int
    @ObservationIgnored private let notificationSink: (any SessionNotificationSink)?

    public init(
        logDirectory: URL? = nil,
        rotateAtBytes: Int = SessionLogWriter.defaultRotationBytes,
        notificationSink: (any SessionNotificationSink)? = nil
    ) {
        self.logDirectory = logDirectory
        self.rotateAtBytes = rotateAtBytes
        self.notificationSink = notificationSink
    }

    @discardableResult
    public func start(project: Project, target: Target, device: Device, provider: any Provider) async throws -> RunSession {
        if let existing = sessions.first(where: { $0.matches(project: project, target: target, device: device) }) {
            existing.markStopRequested()
            await existing.handle.stop()
            sessions.removeAll { $0 === existing }
        }
        let handle = try await provider.run(project: project, target: target, device: device)
        let id = UUID()
        let writer = logDirectory.map {
            SessionLogWriter(directory: $0, projectName: project.name, sessionID: id, rotateAtBytes: rotateAtBytes)
        }
        let session = RunSession(id: id, project: project, target: target, device: device, handle: handle, logFileURL: writer?.fileURL)
        sessions.append(session)
        pump(events: handle.events, into: session, writer: writer)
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
        session.markStopRequested()
        await session.handle.stop()
    }

    public func dismiss(_ session: RunSession) {
        sessions.removeAll { $0 === session }
    }

    private func pump(events: AsyncStream<RunEvent>, into session: RunSession, writer: SessionLogWriter?) {
        let batcher = EventBatcher()
        let sink = notificationSink
        Task.detached(priority: .utility) {
            for await event in events {
                await batcher.add(event)
            }
            await batcher.finish()
        }
        Task.detached(priority: .utility) {
            for await batch in batcher.batches {
                await Self.deliver(batch, to: session, sink: sink)
                let lines = batch.compactMap(\.logLine)
                if let writer, !lines.isEmpty {
                    await writer.append(lines)
                }
            }
            await writer?.close()
        }
    }

    private nonisolated static func deliver(_ batch: [RunEvent], to session: RunSession, sink: (any SessionNotificationSink)?) async {
        await MainActor.run {
            let kinds = session.applyBatch(batch)
            if !kinds.isEmpty {
                sink?.notify(kinds, for: session)
            }
        }
    }
}
```

- [ ] **Step 5: Run the new tests and the whole suite**

Run: `swift test --filter SessionStoreLoggingTests`
Expected: `Executed 6 tests, with 0 failures`.
Run: `swift test`
Expected: all tests pass, 0 failures (Plan 01 `SessionStoreTests` included).

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Notifications/SessionNotificationSink.swift Sources/LaunchdotCore/Sessions/SessionStore.swift Tests/LaunchdotCoreTests/SessionStoreLoggingTests.swift
git commit -m "feat(sessions): batch events into ring buffer, log file and notification sink"
```

---

### Task 7: SessionNotifier, system delivery and device-disconnect detection

Spec §3.6. `UNUserNotificationCenter.current()` raises when the process has no app bundle (as in `swift test`), so delivery sits behind `NotificationDelivering`; only `SystemNotificationCenter` touches UserNotifications and it is constructed by the app (manual checklist). Per-kind toggles are read through a closure on every notification so Settings (Plan 10) takes effect immediately. "Only when the panel is closed" for `buildFinished` comes from the `panelOpen` closure.

`deviceDisconnected` cannot be derived from run events (Plan 01 has no such event). `DeviceDisconnectMonitor` watches a device list supplied as a closure, so it works with Plan 03's `DeviceCatalog.devices` without Plan 05 depending on that type. Plan 05 does not wire it; Plan 06's final wiring task creates it in the app delegate with `readDevices: { deviceCatalog.devices }`.

**Files:**
- Create: `Sources/LaunchdotCore/Notifications/NotificationDelivering.swift`
- Create: `Sources/LaunchdotCore/Notifications/SessionNotifier.swift`
- Create: `Sources/LaunchdotCore/Notifications/DeviceDisconnectMonitor.swift`
- Test: `Tests/LaunchdotCoreTests/SessionNotifierTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import Observation
import XCTest
@testable import LaunchdotCore

private actor RecordingDelivery: NotificationDelivering {
    private(set) var delivered: [SessionNotification] = []

    func deliver(_ notification: SessionNotification) async {
        delivered.append(notification)
    }
}

@MainActor
final class SessionNotifierTests: XCTestCase {
    private func makeSession() -> RunSession {
        RunSession(
            project: Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo")),
            target: Target(name: "dev"),
            device: Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator),
            handle: FakeRunHandle()
        )
    }

    func testDeliversEnabledKindWithFailureSummary() async throws {
        let delivery = RecordingDelivery()
        let notifier = SessionNotifier(delivery: delivery, enabledKinds: { Set(NotificationKind.allCases) })
        let session = makeSession()
        let kinds = session.applyBatch([.progress("Building"), .failed("Xcode build failed")])
        notifier.notify(kinds, for: session)
        try await eventually { await delivery.delivered.count == 1 }
        let notification = await delivery.delivered[0]
        XCTAssertEqual(notification.kind, .buildFailed)
        XCTAssertEqual(notification.body, "demo · dev on iPhone 17: Xcode build failed")
    }

    func testBuildFinishedIsSuppressedWhilePanelIsOpen() async throws {
        let delivery = RecordingDelivery()
        let notifier = SessionNotifier(delivery: delivery, enabledKinds: { Set(NotificationKind.allCases) })
        notifier.panelOpen = { true }
        notifier.notify([.buildFinished], for: makeSession())
        try await Task.sleep(for: .milliseconds(100))
        let count = await delivery.delivered.count
        XCTAssertEqual(count, 0)
    }

    func testDisabledKindIsSkippedAndToggleIsReadLive() async throws {
        let delivery = RecordingDelivery()
        var enabled: Set<NotificationKind> = []
        let notifier = SessionNotifier(delivery: delivery, enabledKinds: { enabled })
        let session = makeSession()
        notifier.notify([.sessionExited], for: session)
        try await Task.sleep(for: .milliseconds(100))
        var count = await delivery.delivered.count
        XCTAssertEqual(count, 0)
        enabled = [.sessionExited]
        notifier.notify([.sessionExited], for: session)
        try await eventually { await delivery.delivered.count == 1 }
        count = await delivery.delivered.count
        XCTAssertEqual(count, 1)
    }

    func testDeviceDisconnectedIsDelivered() async throws {
        let delivery = RecordingDelivery()
        let notifier = SessionNotifier(delivery: delivery, enabledKinds: { Set(NotificationKind.allCases) })
        notifier.deviceDisconnected(for: makeSession())
        try await eventually { await delivery.delivered.count == 1 }
        let notification = await delivery.delivered[0]
        XCTAssertEqual(notification.title, "Device disconnected")
        XCTAssertEqual(notification.body, "demo · dev on iPhone 17")
    }

    func testDetectorFlagsLiveSessionWhoseDeviceVanished() {
        let phone = Device(id: "a", name: "A", platform: .android, kind: .physical)
        let other = Device(id: "b", name: "B", platform: .android, kind: .physical)
        let session = UUID()
        let live = [LiveDeviceUse(sessionID: session, deviceID: "a")]
        XCTAssertEqual(DeviceDisconnectDetector.disconnectedSessions(previous: [phone, other], current: [other], live: live), [session])
    }

    func testDetectorIgnoresDevicesStillPresentOrNeverSeen() {
        let phone = Device(id: "a", name: "A", platform: .android, kind: .physical)
        let session = UUID()
        let live = [LiveDeviceUse(sessionID: session, deviceID: "a")]
        XCTAssertEqual(DeviceDisconnectDetector.disconnectedSessions(previous: [phone], current: [phone], live: live), [])
        XCTAssertEqual(DeviceDisconnectDetector.disconnectedSessions(previous: [], current: [], live: live), [])
    }

    func testMonitorNotifiesWhenDeviceDisappears() async throws {
        let delivery = RecordingDelivery()
        let notifier = SessionNotifier(delivery: delivery, enabledKinds: { Set(NotificationKind.allCases) })
        let store = SessionStore()
        let phone = Device(id: "a", name: "Pixel", platform: .android, kind: .physical)
        let source = DeviceSource(devices: [phone])
        let session = try await store.start(
            project: Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo")),
            target: Target(name: "dev"),
            device: phone,
            provider: FakeProvider(handles: [FakeRunHandle()])
        )
        let monitor = DeviceDisconnectMonitor(readDevices: { source.devices }, sessions: store, notifier: notifier)
        monitor.start()
        source.devices = []
        try await eventually { await delivery.delivered.count == 1 }
        let notification = await delivery.delivered[0]
        XCTAssertEqual(notification.kind, .deviceDisconnected)
        XCTAssertEqual(notification.sessionID, session.id)
        monitor.stop()
    }
}

@MainActor
@Observable
private final class DeviceSource {
    var devices: [Device]

    init(devices: [Device]) {
        self.devices = devices
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter SessionNotifierTests`
Expected: build failure, `cannot find type 'NotificationDelivering' in scope`.

- [ ] **Step 3: Implement delivery**

`Sources/LaunchdotCore/Notifications/NotificationDelivering.swift`:

```swift
import Foundation
import UserNotifications

public protocol NotificationDelivering: Sendable {
    func deliver(_ notification: SessionNotification) async
}

public final class SystemNotificationCenter: NSObject, NotificationDelivering, UNUserNotificationCenterDelegate, @unchecked Sendable {
    private let center = UNUserNotificationCenter.current()

    public override init() {
        super.init()
        center.delegate = self
    }

    public func deliver(_ notification: SessionNotification) async {
        guard await isAuthorized() else { return }
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.threadIdentifier = notification.sessionID.uuidString
        content.sound = notification.kind == .buildFinished ? nil : .default
        let request = UNNotificationRequest(identifier: notification.identifier, content: content, trigger: nil)
        try? await center.add(request)
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    private func isAuthorized() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default:
            return false
        }
    }
}
```

- [ ] **Step 4: Implement notifier and monitor**

`Sources/LaunchdotCore/Notifications/SessionNotifier.swift`:

```swift
import Foundation

@MainActor
public final class SessionNotifier: SessionNotificationSink {
    private let delivery: any NotificationDelivering
    private let enabledKinds: @MainActor () -> Set<NotificationKind>
    public var panelOpen: @MainActor () -> Bool = { false }

    public init(delivery: any NotificationDelivering, enabledKinds: @escaping @MainActor () -> Set<NotificationKind>) {
        self.delivery = delivery
        self.enabledKinds = enabledKinds
    }

    public func notify(_ kinds: [NotificationKind], for session: RunSession) {
        for kind in kinds {
            post(kind, for: session, detail: detail(for: kind, session: session))
        }
    }

    public func deviceDisconnected(for session: RunSession) {
        post(.deviceDisconnected, for: session, detail: nil)
    }

    private func detail(for kind: NotificationKind, session: RunSession) -> String? {
        switch kind {
        case .buildFailed, .sessionExited: return session.failureSummary
        case .buildFinished, .deviceDisconnected: return nil
        }
    }

    private func post(_ kind: NotificationKind, for session: RunSession, detail: String?) {
        guard NotificationPolicy.shouldDeliver(kind, enabled: enabledKinds(), panelOpen: panelOpen()) else { return }
        let notification = SessionNotification.make(
            kind: kind,
            sessionID: session.id,
            projectName: session.project.name,
            targetName: session.target.name,
            deviceName: session.device.name,
            detail: detail
        )
        let delivery = delivery
        Task { await delivery.deliver(notification) }
    }
}
```

`Sources/LaunchdotCore/Notifications/DeviceDisconnectMonitor.swift`:

```swift
import Foundation
import Observation

public struct LiveDeviceUse: Equatable, Sendable {
    public let sessionID: UUID
    public let deviceID: String

    public init(sessionID: UUID, deviceID: String) {
        self.sessionID = sessionID
        self.deviceID = deviceID
    }
}

public enum DeviceDisconnectDetector {
    public static func disconnectedSessions(previous: [Device], current: [Device], live: [LiveDeviceUse]) -> [UUID] {
        let previousIDs = Set(previous.map(\.id))
        let currentIDs = Set(current.map(\.id))
        return live
            .filter { previousIDs.contains($0.deviceID) && !currentIDs.contains($0.deviceID) }
            .map(\.sessionID)
    }
}

@MainActor
public final class DeviceDisconnectMonitor {
    private let readDevices: @MainActor () -> [Device]
    private let sessions: SessionStore
    private let notifier: SessionNotifier
    private var previous: [Device] = []
    private var isRunning = false

    public init(readDevices: @escaping @MainActor () -> [Device], sessions: SessionStore, notifier: SessionNotifier) {
        self.readDevices = readDevices
        self.sessions = sessions
        self.notifier = notifier
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        previous = readDevices()
        observe()
    }

    public func stop() {
        isRunning = false
    }

    private func observe() {
        withObservationTracking {
            _ = readDevices()
        } onChange: { [weak self] in
            Task { @MainActor in self?.devicesChanged() }
        }
    }

    private func devicesChanged() {
        guard isRunning else { return }
        let current = readDevices()
        let live = sessions.sessions
            .filter { $0.status.isLive }
            .map { LiveDeviceUse(sessionID: $0.id, deviceID: $0.device.id) }
        let lost = Set(DeviceDisconnectDetector.disconnectedSessions(previous: previous, current: current, live: live))
        for session in sessions.sessions where lost.contains(session.id) {
            notifier.deviceDisconnected(for: session)
        }
        previous = current
        observe()
    }
}
```

- [ ] **Step 5: Run to verify pass**

Run: `swift test --filter SessionNotifierTests`
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Notifications Tests/LaunchdotCoreTests/SessionNotifierTests.swift
git commit -m "feat(notifications): deliver session and device notifications with per-kind toggles"
```

---

### Task 8: TerminalLauncher

Spec §5: "Open in terminal runs `tail -f <log>` in the configured terminal app." Research and assumptions, per app. All use `tail -n 200 -F` instead of `-f`: `-F` follows the file name, so the tail survives log rotation (Task 3 renames the active file); otherwise it behaves like `-f`.

| App | Mechanism | Why | Assumption to verify manually |
|---|---|---|---|
| Terminal | write an executable `tail-<session-id>.command` script to `$TMPDIR/launchdot/` and run `/usr/bin/open -a Terminal <script>` | Terminal opens a new window and runs `.command` files. AppleScript `do script` would need an Automation (TCC) prompt, `NSAppleEventsUsageDescription` and the `com.apple.security.automation.apple-events` entitlement for the notarized build; `.command` needs none | Terminal's default profile does not close the window on exit (default "Close if the shell exited cleanly" applies only when tail ends) |
| iTerm | same script, `open -a iTerm <script>` | iTerm2 opens `.command`/shell scripts passed through Launch Services in a new window | iTerm2 is installed as "iTerm.app" (bundle name `iTerm`) |
| Ghostty | `open -na Ghostty --args -e tail -n 200 -F <log>` | Ghostty has no CLI launcher for the macOS app bundle; `open --args` forwards `-e <command>` to a new instance (`-n` is required, otherwise the arguments are ignored while Ghostty is running) | Ghostty 1.x honours `-e` forwarded through `open --args`; each call creates a new instance |
| Xirp | `xirp session new-terminal <session-id> --name "Launchdot log" --command "tail -n 200 -F '<log>'"` | Verified against the local CLI (`xirp skill`): a terminal is always attached to an existing Xirp session. `xirp session list --status running --json` returns `id` and `worktreePath` per session; the session whose `worktreePath` contains the project directory wins, otherwise the first running one | `xirp` lives in `~/.local/bin`, `/usr/local/bin` or `/opt/homebrew/bin` (a GUI app does not inherit the shell `PATH`); at least one Xirp session is running |

`tail(_:in:)` matches the interface contract. `tail(_:in:workingDirectory:)` is an additive overload the UI uses so Xirp can pick the session of the project.

**Files:**
- Create: `Sources/LaunchdotCore/Terminal/ShellQuoting.swift`
- Create: `Sources/LaunchdotCore/Terminal/TerminalLauncher.swift`
- Test: `Tests/LaunchdotCoreTests/TerminalLauncherTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

private final class RecordingRunner: TerminalProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [TerminalCommand] = []
    var sessionList = Data("[]".utf8)

    var commands: [TerminalCommand] { lock.withLock { recorded } }

    func run(_ command: TerminalCommand) throws -> Data {
        lock.withLock { recorded.append(command) }
        return command.arguments.contains("list") ? sessionList : Data()
    }
}

final class TerminalLauncherTests: XCTestCase {
    private let open = URL(fileURLWithPath: "/usr/bin/open")

    private func makeScriptDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-terminal-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func makeFakeXirp() throws -> URL {
        let directory = makeScriptDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let executable = directory.appendingPathComponent("xirp")
        FileManager.default.createFile(atPath: executable.path, contents: Data("#!/bin/sh\n".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return executable
    }

    func testQuotingEscapesSingleQuotes() {
        XCTAssertEqual(ShellQuoting.quoted("/tmp/it's here/x.log"), #"'/tmp/it'\''s here/x.log'"#)
    }

    func testTerminalWritesExecutableScriptAndOpensItInTerminal() throws {
        let runner = RecordingRunner()
        let scripts = makeScriptDirectory()
        let log = URL(fileURLWithPath: "/tmp/logs/demo/abc.log")
        try TerminalLauncher.launch(log, in: .terminal, workingDirectory: nil, runner: runner, scriptDirectory: scripts, xirpCandidates: [])
        let script = scripts.appendingPathComponent("tail-abc.command")
        XCTAssertEqual(runner.commands, [TerminalCommand(executable: open, arguments: ["-a", "Terminal", script.path])])
        XCTAssertEqual(try String(contentsOf: script, encoding: .utf8), "#!/bin/zsh\nexec tail -n 200 -F '/tmp/logs/demo/abc.log'\n")
        let permissions = try FileManager.default.attributesOfItem(atPath: script.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o755)
    }

    func testScriptQuotesPathsWithSpacesAndQuotes() throws {
        let runner = RecordingRunner()
        let scripts = makeScriptDirectory()
        try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/it's here/abc.log"), in: .terminal, workingDirectory: nil, runner: runner, scriptDirectory: scripts, xirpCandidates: [])
        let text = try String(contentsOf: scripts.appendingPathComponent("tail-abc.command"), encoding: .utf8)
        XCTAssertTrue(text.contains(#"'/tmp/it'\''s here/abc.log'"#))
    }

    func testITermOpensTheScriptInITerm() throws {
        let runner = RecordingRunner()
        let scripts = makeScriptDirectory()
        try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .iterm, workingDirectory: nil, runner: runner, scriptDirectory: scripts, xirpCandidates: [])
        XCTAssertEqual(runner.commands.first?.arguments.prefix(2), ["-a", "iTerm"])
    }

    func testGhosttyForwardsTailThroughOpenArgs() throws {
        let runner = RecordingRunner()
        try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .ghostty, workingDirectory: nil, runner: runner, scriptDirectory: makeScriptDirectory(), xirpCandidates: [])
        XCTAssertEqual(runner.commands, [
            TerminalCommand(executable: open, arguments: ["-na", "Ghostty", "--args", "-e", "tail", "-n", "200", "-F", "/tmp/abc.log"])
        ])
    }

    func testXirpPicksTheSessionContainingTheProjectDirectory() throws {
        let runner = RecordingRunner()
        runner.sessionList = Data(#"[{"id":"s1","worktreePath":"/w/other"},{"id":"s2","worktreePath":"/w/proj","status":"running"},{"id":"s3","worktreePath":null}]"#.utf8)
        let xirp = try makeFakeXirp()
        try TerminalLauncher.launch(
            URL(fileURLWithPath: "/tmp/abc.log"), in: .xirp,
            workingDirectory: URL(fileURLWithPath: "/w/proj/packages/app"),
            runner: runner, scriptDirectory: makeScriptDirectory(), xirpCandidates: [xirp]
        )
        XCTAssertEqual(runner.commands, [
            TerminalCommand(executable: xirp, arguments: ["session", "list", "--status", "running", "--json"]),
            TerminalCommand(executable: xirp, arguments: ["session", "new-terminal", "s2", "--name", "Launchdot log", "--command", "tail -n 200 -F '/tmp/abc.log'"])
        ])
    }

    func testXirpFallsBackToFirstRunningSession() throws {
        let runner = RecordingRunner()
        runner.sessionList = Data(#"[{"id":"s1","worktreePath":"/w/other"}]"#.utf8)
        let xirp = try makeFakeXirp()
        try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .xirp, workingDirectory: nil, runner: runner, scriptDirectory: makeScriptDirectory(), xirpCandidates: [xirp])
        XCTAssertEqual(runner.commands.last?.arguments[2], "s1")
    }

    func testXirpWithoutRunningSessionThrows() throws {
        let runner = RecordingRunner()
        let xirp = try makeFakeXirp()
        XCTAssertThrowsError(try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .xirp, workingDirectory: nil, runner: runner, scriptDirectory: makeScriptDirectory(), xirpCandidates: [xirp])) {
            XCTAssertEqual($0 as? TerminalLaunchError, .noXirpSession)
        }
    }

    func testXirpInvalidResponseThrows() throws {
        let runner = RecordingRunner()
        runner.sessionList = Data("not json".utf8)
        let xirp = try makeFakeXirp()
        XCTAssertThrowsError(try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .xirp, workingDirectory: nil, runner: runner, scriptDirectory: makeScriptDirectory(), xirpCandidates: [xirp])) {
            XCTAssertEqual($0 as? TerminalLaunchError, .invalidXirpResponse)
        }
    }

    func testXirpMissingExecutableThrows() {
        XCTAssertThrowsError(try TerminalLauncher.launch(URL(fileURLWithPath: "/tmp/abc.log"), in: .xirp, workingDirectory: nil, runner: RecordingRunner(), scriptDirectory: makeScriptDirectory(), xirpCandidates: [URL(fileURLWithPath: "/nonexistent/xirp")])) {
            XCTAssertEqual($0 as? TerminalLaunchError, .executableNotFound("xirp"))
        }
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter TerminalLauncherTests`
Expected: build failure, `cannot find 'ShellQuoting' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Terminal/ShellQuoting.swift`:

```swift
enum ShellQuoting {
    static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
```

`Sources/LaunchdotCore/Terminal/TerminalLauncher.swift`:

```swift
import Foundation

public enum TerminalLaunchError: Error, Equatable, Sendable {
    case executableNotFound(String)
    case launchFailed(String, Int32)
    case noXirpSession
    case invalidXirpResponse
}

struct TerminalCommand: Equatable {
    let executable: URL
    let arguments: [String]
}

protocol TerminalProcessRunning: Sendable {
    func run(_ command: TerminalCommand) throws -> Data
}

struct SystemTerminalRunner: TerminalProcessRunning {
    func run(_ command: TerminalCommand) throws -> Data {
        let process = Process()
        let output = Pipe()
        process.executableURL = command.executable
        process.arguments = command.arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw TerminalLaunchError.launchFailed(command.executable.lastPathComponent, process.terminationStatus)
        }
        return data
    }
}

private struct XirpSessionSummary: Decodable {
    let id: String
    let worktreePath: String?
}

public struct TerminalLauncher: Sendable {
    private static let openExecutable = URL(fileURLWithPath: "/usr/bin/open")
    private static let tailArguments = ["-n", "200", "-F"]
    private static let xirpTerminalName = "Launchdot log"

    private static var defaultScriptDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("launchdot", isDirectory: true)
    }

    private static var defaultXirpCandidates: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appendingPathComponent(".local/bin/xirp"),
            URL(fileURLWithPath: "/usr/local/bin/xirp"),
            URL(fileURLWithPath: "/opt/homebrew/bin/xirp")
        ]
    }

    public static func tail(_ file: URL, in app: TerminalApp) throws {
        try tail(file, in: app, workingDirectory: nil)
    }

    public static func tail(_ file: URL, in app: TerminalApp, workingDirectory: URL?) throws {
        try launch(
            file, in: app, workingDirectory: workingDirectory,
            runner: SystemTerminalRunner(),
            scriptDirectory: defaultScriptDirectory,
            xirpCandidates: defaultXirpCandidates
        )
    }

    static func launch(
        _ file: URL,
        in app: TerminalApp,
        workingDirectory: URL?,
        runner: any TerminalProcessRunning,
        scriptDirectory: URL,
        xirpCandidates: [URL]
    ) throws {
        switch app {
        case .terminal:
            try openScript(for: file, withApplication: "Terminal", runner: runner, scriptDirectory: scriptDirectory)
        case .iterm:
            try openScript(for: file, withApplication: "iTerm", runner: runner, scriptDirectory: scriptDirectory)
        case .ghostty:
            let arguments = ["-na", "Ghostty", "--args", "-e", "tail"] + tailArguments + [file.path]
            _ = try runner.run(TerminalCommand(executable: openExecutable, arguments: arguments))
        case .xirp:
            try openInXirp(file, workingDirectory: workingDirectory, runner: runner, candidates: xirpCandidates)
        }
    }

    private static func openScript(for file: URL, withApplication application: String, runner: any TerminalProcessRunning, scriptDirectory: URL) throws {
        try FileManager.default.createDirectory(at: scriptDirectory, withIntermediateDirectories: true)
        let name = "tail-\(file.deletingPathExtension().lastPathComponent).command"
        let script = scriptDirectory.appendingPathComponent(name)
        let contents = "#!/bin/zsh\nexec tail \(tailArguments.joined(separator: " ")) \(ShellQuoting.quoted(file.path))\n"
        try contents.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        _ = try runner.run(TerminalCommand(executable: openExecutable, arguments: ["-a", application, script.path]))
    }

    private static func openInXirp(_ file: URL, workingDirectory: URL?, runner: any TerminalProcessRunning, candidates: [URL]) throws {
        guard let xirp = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            throw TerminalLaunchError.executableNotFound("xirp")
        }
        let listing = try runner.run(TerminalCommand(executable: xirp, arguments: ["session", "list", "--status", "running", "--json"]))
        guard let sessions = try? JSONDecoder().decode([XirpSessionSummary].self, from: listing) else {
            throw TerminalLaunchError.invalidXirpResponse
        }
        guard let session = pick(from: sessions, workingDirectory: workingDirectory) else {
            throw TerminalLaunchError.noXirpSession
        }
        let command = "tail \(tailArguments.joined(separator: " ")) \(ShellQuoting.quoted(file.path))"
        let arguments = ["session", "new-terminal", session.id, "--name", xirpTerminalName, "--command", command]
        _ = try runner.run(TerminalCommand(executable: xirp, arguments: arguments))
    }

    private static func pick(from sessions: [XirpSessionSummary], workingDirectory: URL?) -> XirpSessionSummary? {
        if let workingDirectory {
            let path = workingDirectory.standardizedFileURL.path
            let match = sessions.first { session in
                guard let worktree = session.worktreePath else { return false }
                return path == worktree || path.hasPrefix(worktree + "/")
            }
            if let match { return match }
        }
        return sessions.first
    }
}
```

- [ ] **Step 4: Run to verify pass**

Run: `swift test --filter TerminalLauncherTests`
Expected: `Executed 10 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Terminal Tests/LaunchdotCoreTests/TerminalLauncherTests.swift
git commit -m "feat(terminal): tail session logs in Terminal, iTerm, Ghostty or Xirp"
```

---

### Task 9: Log view logic — error highlighting and append-only tail cursor

Spec §3.2 / §11.5: the log view shows the last 500 lines, filters, highlights errors, and appends to a text storage instead of rebuilding it. The decisions are pure and live in Core so they are unit tested; the view only applies the result. `LogTailCursor` turns "ring buffer + total line count" into `LogTailUpdate`s: an append (with how many lines to drop from the front to stay at 500) in the normal case, a full replace only on first show, filter change or when the 5,000-line ring overflowed between two reads. Filtering a full ring runs through the static `render`, which the view calls off the main actor.

**Files:**
- Create: `Sources/LaunchdotCore/Logs/LogLineClassifier.swift`
- Create: `Sources/LaunchdotCore/Logs/LogTailCursor.swift`
- Test: `Tests/LaunchdotCoreTests/LogLineClassifierTests.swift`
- Test: `Tests/LaunchdotCoreTests/LogTailCursorTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/LogLineClassifierTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class LogLineClassifierTests: XCTestCase {
    func testErrorLines() {
        for line in ["Error: Unable to find bundle", "E/flutter ( 1234): boom", "BUILD FAILED in 4s", "Unhandled Exception: x", "FATAL EXCEPTION: main"] {
            XCTAssertEqual(LogLineClassifier.severity(of: line), .error, line)
        }
    }

    func testNormalLines() {
        for line in ["Performing hot reload...", "Syncing files to device iPhone 17...", "Running Gradle task 'assembleDebug'...", ""] {
            XCTAssertEqual(LogLineClassifier.severity(of: line), .normal, line)
        }
    }
}
```

`Tests/LaunchdotCoreTests/LogTailCursorTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class LogTailCursorTests: XCTestCase {
    private func buffer(_ range: Range<Int>, capacity: Int = 5_000) -> RingBuffer<String> {
        var ring = RingBuffer<String>(capacity: capacity)
        ring.append(contentsOf: range.map { "l\($0)" })
        return ring
    }

    private func texts(_ update: LogTailUpdate?) -> [String] {
        update?.lines.map(\.text) ?? []
    }

    func testFirstUpdateReplacesWithTheLastLimitLines() {
        var cursor = LogTailCursor()
        let update = cursor.update(buffer: buffer(0..<700), total: 700)
        XCTAssertEqual(update?.replace, true)
        XCTAssertEqual(update?.lines.count, 500)
        XCTAssertEqual(update?.lines.last?.text, "l699")
        XCTAssertEqual(update?.lines.first?.text, "l200")
    }

    func testNoChangeProducesNoUpdate() {
        var cursor = LogTailCursor()
        _ = cursor.update(buffer: buffer(0..<3), total: 3)
        XCTAssertNil(cursor.update(buffer: buffer(0..<3), total: 3))
    }

    func testAppendReturnsOnlyNewLines() {
        var cursor = LogTailCursor()
        _ = cursor.update(buffer: buffer(0..<3), total: 3)
        let update = cursor.update(buffer: buffer(0..<5), total: 5)
        XCTAssertEqual(update?.replace, false)
        XCTAssertEqual(update?.dropFromFront, 0)
        XCTAssertEqual(texts(update), ["l3", "l4"])
    }

    func testAppendBeyondLimitAsksToDropFromFront() {
        var cursor = LogTailCursor(visibleLimit: 5)
        _ = cursor.update(buffer: buffer(0..<5), total: 5)
        let update = cursor.update(buffer: buffer(0..<8), total: 8)
        XCTAssertEqual(update?.dropFromFront, 3)
        XCTAssertEqual(texts(update), ["l5", "l6", "l7"])
    }

    func testRingOverflowBetweenReadsForcesReplace() {
        var cursor = LogTailCursor(visibleLimit: 5)
        _ = cursor.update(buffer: buffer(0..<3, capacity: 5), total: 3)
        let update = cursor.update(buffer: buffer(0..<13, capacity: 5), total: 13)
        XCTAssertEqual(update?.replace, true)
        XCTAssertEqual(texts(update), ["l8", "l9", "l10", "l11", "l12"])
    }

    func testAdoptFilterReplacesAndFiltersCaseInsensitively() {
        var cursor = LogTailCursor()
        _ = cursor.update(buffer: buffer(0..<3), total: 3)
        var ring = RingBuffer<String>(capacity: 100)
        ring.append(contentsOf: ["Error one", "fine", "another ERROR"])
        let rendered = LogTailCursor.render(ring.elements, filter: "error", limit: 500)
        let update = cursor.adopt(filter: "error", rendered: rendered, total: 3)
        XCTAssertEqual(update.replace, true)
        XCTAssertEqual(texts(update), ["Error one", "another ERROR"])
    }

    func testFilterAppliesToAppendedLinesAfterAdopt() {
        var cursor = LogTailCursor()
        var ring = RingBuffer<String>(capacity: 100)
        ring.append(contentsOf: ["a error", "b"])
        _ = cursor.adopt(filter: "error", rendered: LogTailCursor.render(ring.elements, filter: "error", limit: 500), total: 2)
        ring.append(contentsOf: ["c", "d error"])
        XCTAssertEqual(texts(cursor.update(buffer: ring, total: 4)), ["d error"])
    }

    func testAppendWithNoMatchingLinesProducesNoUpdateButAdvances() {
        var cursor = LogTailCursor()
        var ring = RingBuffer<String>(capacity: 100)
        ring.append(contentsOf: ["x error"])
        _ = cursor.adopt(filter: "error", rendered: LogTailCursor.render(ring.elements, filter: "error", limit: 500), total: 1)
        ring.append(contentsOf: ["plain"])
        XCTAssertNil(cursor.update(buffer: ring, total: 2))
        XCTAssertNil(cursor.update(buffer: ring, total: 2))
    }

    func testLinesCarrySeverity() {
        var cursor = LogTailCursor()
        var ring = RingBuffer<String>(capacity: 10)
        ring.append(contentsOf: ["ok", "Error: bad"])
        let update = cursor.update(buffer: ring, total: 2)
        XCTAssertEqual(update?.lines.map(\.severity), [.normal, .error])
    }

    func testSetFilterForcesReplaceWithFilteredLines() {
        var cursor = LogTailCursor()
        cursor.setFilter("error")
        var ring = RingBuffer<String>(capacity: 10)
        ring.append(contentsOf: ["a error", "b"])
        XCTAssertEqual(texts(cursor.update(buffer: ring, total: 2)), ["a error"])
    }

    func testResetKeepsTheFilter() {
        var cursor = LogTailCursor()
        cursor.setFilter("error")
        var ring = RingBuffer<String>(capacity: 10)
        ring.append(contentsOf: ["a error", "b"])
        _ = cursor.update(buffer: ring, total: 2)
        cursor.reset()
        XCTAssertEqual(texts(cursor.update(buffer: ring, total: 2)), ["a error"])
    }

    func testResetForcesReplace() {
        var cursor = LogTailCursor()
        _ = cursor.update(buffer: buffer(0..<3), total: 3)
        cursor.reset()
        XCTAssertEqual(cursor.update(buffer: buffer(0..<3), total: 3)?.replace, true)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter LogLineClassifierTests`
Expected: build failure, `cannot find 'LogLineClassifier' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Logs/LogLineClassifier.swift`:

```swift
public enum LogLineSeverity: Equatable, Sendable {
    case normal
    case error
}

public enum LogLineClassifier {
    private enum ErrorMarker: String, CaseIterable {
        case error
        case exception
        case failed
        case fatal
        case androidFlutterError = "e/flutter"
    }

    public static func severity(of line: String) -> LogLineSeverity {
        let lowered = line.lowercased()
        return ErrorMarker.allCases.contains { lowered.contains($0.rawValue) } ? .error : .normal
    }
}
```

`Sources/LaunchdotCore/Logs/LogTailCursor.swift`:

```swift
import Foundation

public struct LogTailLine: Equatable, Sendable {
    public let text: String
    public let severity: LogLineSeverity
}

public struct LogTailUpdate: Equatable, Sendable {
    public let replace: Bool
    public let dropFromFront: Int
    public let lines: [LogTailLine]
}

public struct LogTailCursor: Sendable {
    public static let defaultVisibleLimit = 500

    private let visibleLimit: Int
    private var filter = ""
    private var lastTotal = 0
    private var displayedCount = 0
    private var needsReplace = true

    public init(visibleLimit: Int = LogTailCursor.defaultVisibleLimit) {
        self.visibleLimit = visibleLimit
    }

    public static func render(_ lines: [String], filter: String, limit: Int) -> [LogTailLine] {
        let matching = filter.isEmpty ? lines : lines.filter { $0.range(of: filter, options: .caseInsensitive) != nil }
        return matching.suffix(limit).map { LogTailLine(text: $0, severity: LogLineClassifier.severity(of: $0)) }
    }

    public mutating func setFilter(_ text: String) {
        filter = text
        needsReplace = true
    }

    public mutating func reset() {
        lastTotal = 0
        displayedCount = 0
        needsReplace = true
    }

    public mutating func adopt(filter: String, rendered: [LogTailLine], total: Int) -> LogTailUpdate {
        self.filter = filter
        lastTotal = total
        displayedCount = rendered.count
        needsReplace = false
        return LogTailUpdate(replace: true, dropFromFront: 0, lines: rendered)
    }

    public mutating func update(buffer: RingBuffer<String>, total: Int) -> LogTailUpdate? {
        let missedLines = total - lastTotal > buffer.count
        if needsReplace || missedLines || total < lastTotal {
            let rendered = Self.render(buffer.elements, filter: filter, limit: visibleLimit)
            return adopt(filter: filter, rendered: rendered, total: total)
        }
        let delta = total - lastTotal
        guard delta > 0 else { return nil }
        lastTotal = total
        let fresh = Self.render(buffer.suffix(delta), filter: filter, limit: visibleLimit)
        guard !fresh.isEmpty else { return nil }
        displayedCount += fresh.count
        let drop = max(0, displayedCount - visibleLimit)
        displayedCount -= drop
        return LogTailUpdate(replace: false, dropFromFront: drop, lines: fresh)
    }
}
```

- [ ] **Step 4: Run to verify pass**

Run: `swift test --filter LogLineClassifierTests && swift test --filter LogTailCursorTests`
Expected: `Executed 2 tests, with 0 failures` then `Executed 12 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Logs/LogLineClassifier.swift Sources/LaunchdotCore/Logs/LogTailCursor.swift Tests/LaunchdotCoreTests/LogLineClassifierTests.swift Tests/LaunchdotCoreTests/LogTailCursorTests.swift
git commit -m "feat(logs): add error classification and append-only tail cursor"
```

---

### Task 10: Session grouping and "Reload all"

Spec §3.2: "Reload all" when more than one session belongs to the same project. Only live sessions count toward "more than one"; only sessions in `running` state are reloaded (a session still building cannot hot reload).

**Files:**
- Create: `Sources/LaunchdotCore/Sessions/SessionGrouping.swift`
- Modify: `Sources/LaunchdotCore/Sessions/SessionStore.swift` (add `reloadAll`)
- Test: `Tests/LaunchdotCoreTests/SessionGroupingTests.swift`

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
final class SessionGroupingTests: XCTestCase {
    private let alpha = Project(name: "alpha", root: URL(fileURLWithPath: "/tmp/alpha"))
    private let beta = Project(name: "beta", root: URL(fileURLWithPath: "/tmp/beta"))
    private let dev = Target(name: "dev")
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let chrome = Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser)

    private func makeSession(_ project: Project, _ device: Device, events: [RunEvent] = []) -> RunSession {
        let session = RunSession(project: project, target: dev, device: device, handle: FakeRunHandle())
        session.applyBatch(events)
        return session
    }

    func testProjectWithTwoLiveSessionsOffersReloadAll() {
        let sessions = [makeSession(alpha, iPhone), makeSession(alpha, chrome), makeSession(beta, iPhone)]
        XCTAssertEqual(SessionGrouping.projectsOfferingReloadAll(sessions), [alpha])
    }

    func testSingleSessionPerProjectOffersNothing() {
        let sessions = [makeSession(alpha, iPhone), makeSession(beta, iPhone)]
        XCTAssertEqual(SessionGrouping.projectsOfferingReloadAll(sessions), [])
    }

    func testStoppedSessionsDoNotCount() {
        let stopped = makeSession(alpha, chrome, events: [.started(url: nil), .exited(0)])
        XCTAssertEqual(SessionGrouping.projectsOfferingReloadAll([makeSession(alpha, iPhone), stopped]), [])
    }

    func testReloadableSessionsAreRunningOnesOfTheProject() {
        let running = makeSession(alpha, iPhone, events: [.started(url: nil)])
        let building = makeSession(alpha, chrome, events: [.progress("Building")])
        let other = makeSession(beta, iPhone, events: [.started(url: nil)])
        XCTAssertEqual(SessionGrouping.reloadableSessions(of: alpha, in: [running, building, other]).map(\.id), [running.id])
    }

    func testReloadAllReloadsEveryRunningSessionOfTheProject() async throws {
        let first = FakeRunHandle()
        let second = FakeRunHandle()
        let third = FakeRunHandle()
        let provider = FakeProvider(handles: [first, second, third])
        let store = SessionStore()
        let a = try await store.start(project: alpha, target: dev, device: iPhone, provider: provider)
        let b = try await store.start(project: alpha, target: dev, device: chrome, provider: provider)
        let c = try await store.start(project: beta, target: dev, device: iPhone, provider: provider)
        for handle in [first, second, third] {
            handle.emit(.started(url: nil))
        }
        try await eventually { await MainActor.run { [a, b, c].allSatisfy { $0.status == .running } } }
        await store.reloadAll(in: alpha)
        XCTAssertEqual(first.reloadCount.value, 1)
        XCTAssertEqual(second.reloadCount.value, 1)
        XCTAssertEqual(third.reloadCount.value, 0)
    }
}
```

- [ ] **Step 2: Run to verify failure**

Run: `swift test --filter SessionGroupingTests`
Expected: build failure, `cannot find 'SessionGrouping' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Sessions/SessionGrouping.swift`:

```swift
@MainActor
public enum SessionGrouping {
    public static func projectsOfferingReloadAll(_ sessions: [RunSession]) -> [Project] {
        var order: [Project] = []
        var counts: [Project: Int] = [:]
        for session in sessions where session.status.isLive {
            if counts[session.project] == nil {
                order.append(session.project)
            }
            counts[session.project, default: 0] += 1
        }
        return order.filter { counts[$0, default: 0] > 1 }
    }

    public static func reloadableSessions(of project: Project, in sessions: [RunSession]) -> [RunSession] {
        sessions.filter { $0.project == project && $0.status.canReload }
    }
}
```

In `Sources/LaunchdotCore/Sessions/SessionStore.swift`, insert after the `restart(_:)` method (before `stop(_:)`):

```swift
    public func reloadAll(in project: Project) async {
        let targets = SessionGrouping.reloadableSessions(of: project, in: sessions)
        let tasks = targets.map { session in
            Task { try? await self.reload(session) }
        }
        for task in tasks {
            await task.value
        }
    }
```

- [ ] **Step 4: Run to verify pass, then the whole suite**

Run: `swift test --filter SessionGroupingTests`
Expected: `Executed 5 tests, with 0 failures`.
Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Sessions Tests/LaunchdotCoreTests/SessionGroupingTests.swift
git commit -m "feat(sessions): reload all running sessions of a project"
```

---

### Task 11: SessionsSectionView

The views have no unit tests (spec §12: `DotUI` is validated manually); all decisions live in Core or in tested pure helpers (`RunStatus.isLive/canReload`, `SessionGrouping`, `SessionStore`, `TerminalLauncher`). The view renders state; `SessionActions` holds the intents (rule: no business logic in views). Notes:
- Status is drawn as a moon phase with `MoonPhase.aggregate([session.status])` from Plan 04, rendered by a small static `Canvas` glyph owned by this plan (`SessionStatusGlyph`; no animation, so no redraws at rest).
- Uptime is `Text(date, style: .timer)`, which the system keeps ticking without any Launchdot timer.
- Rows are in a `LazyVStack` with stable `RunSession.id` identity (§11.3).
- Opening a log never blocks the main actor: `TerminalLauncher.tail` runs on a detached task.
- Reload duration text is shared with the pill: Plan 09's command provider cannot measure a reload and reports `.reloaded(.zero)`, so `.zero` renders as `sent` in both the pill and the session row. The rule lives next to Plan 04's `DurationFormatter` as `ReloadText` (Steps 1–4), so `DurationFormatter.short` and its Plan 04 test stay as they are.

**Files:**
- Modify: `Sources/LaunchdotUI/Run/PillContent.swift` (Plan 04, Task 9)
- Modify: `Tests/LaunchdotUITests/PillContentTests.swift` (Plan 04, Task 9)
- Create: `Sources/LaunchdotUI/Sessions/SessionStatusGlyph.swift`
- Create: `Sources/LaunchdotUI/Sessions/SessionActions.swift`
- Create: `Sources/LaunchdotUI/Sessions/SessionsSectionView.swift`

- [ ] **Step 1: Write the failing reload-text tests**

In `Tests/LaunchdotUITests/PillContentTests.swift` (Plan 04):

Before:

```swift
    func testDurationFormatting() {
        XCTAssertEqual(DurationFormatter.short(.zero), "0ms")
        XCTAssertEqual(DurationFormatter.short(.milliseconds(312)), "312ms")
        XCTAssertEqual(DurationFormatter.short(.milliseconds(1500)), "1.5s")
        XCTAssertEqual(DurationFormatter.short(.seconds(2)), "2.0s")
    }
}
```

After:

```swift
    func testDurationFormatting() {
        XCTAssertEqual(DurationFormatter.short(.zero), "0ms")
        XCTAssertEqual(DurationFormatter.short(.milliseconds(312)), "312ms")
        XCTAssertEqual(DurationFormatter.short(.milliseconds(1500)), "1.5s")
        XCTAssertEqual(DurationFormatter.short(.seconds(2)), "2.0s")
    }

    func testReloadWithUnknownDurationShowsSent() {
        let content = PillContent.make(session: session(.running, reload: .zero), lastRun: nil)
        XCTAssertEqual(content.reloadText, "sent")
    }

    func testReloadTextDescribesMeasuredDurations() {
        XCTAssertEqual(ReloadText.describe(.zero), ReloadText.sent)
        XCTAssertEqual(ReloadText.describe(.milliseconds(312)), "312ms")
        XCTAssertEqual(ReloadText.describe(.milliseconds(1500)), "1.5s")
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter PillContentTests`
Expected: build failure, `cannot find 'ReloadText' in scope`.

- [ ] **Step 3: Add `ReloadText` and use it in the pill**

In `Sources/LaunchdotUI/Run/PillContent.swift` (Plan 04):

Before:

```swift
        return String(format: "%.1fs", Double(milliseconds) / 1_000)
    }
}

public struct PillContent: Equatable, Sendable {
```

After:

```swift
        return String(format: "%.1fs", Double(milliseconds) / 1_000)
    }
}

public enum ReloadText {
    public static let sent = "sent"

    public static func describe(_ duration: Duration) -> String {
        duration == .zero ? sent : DurationFormatter.short(duration)
    }
}

public struct PillContent: Equatable, Sendable {
```

Before:

```swift
            reloadText: isFailed ? nil : session.lastReload.map(DurationFormatter.short),
```

After:

```swift
            reloadText: isFailed ? nil : session.lastReload.map(ReloadText.describe),
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter PillContentTests`
Expected: `Executed 11 tests, with 0 failures`.

- [ ] **Step 5: Write the glyph**

`Sources/LaunchdotUI/Sessions/SessionStatusGlyph.swift`:

```swift
import LaunchdotCore
import SwiftUI

enum SessionPalette {
    static let moonlight = color(0xECEAE4)
    static let wax = color(0xF2B544)
    static let eclipse = color(0xB8322F)
    static let muted = color(0x8B8E98)
    static let selection = color(0xECEAE4).opacity(0.08)

    private static func color(_ hex: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

struct SessionStatusGlyph: View {
    private static let waxingBaseThickness = 0.3
    private static let waxingProgressSpan = 0.5

    let phase: MoonPhase
    let label: String
    var size: CGFloat = 14

    var body: some View {
        Canvas { context, canvasSize in
            let rect = CGRect(origin: .zero, size: canvasSize).insetBy(dx: 1, dy: 1)
            let disc = Path(ellipseIn: rect)
            switch phase {
            case .new:
                context.stroke(disc, with: .color(SessionPalette.muted), lineWidth: 1.2)
            case .full:
                context.fill(disc, with: .color(SessionPalette.moonlight))
            case .blood:
                context.fill(disc, with: .color(SessionPalette.eclipse))
            case .waxing(let progress):
                context.stroke(disc, with: .color(SessionPalette.muted), lineWidth: 1)
                let clamped = min(max(progress ?? 0, 0), 1)
                let thickness = Self.waxingBaseThickness + Self.waxingProgressSpan * clamped
                let cutter = Path(ellipseIn: rect.offsetBy(dx: -rect.width * thickness, dy: 0))
                context.fill(disc.subtracting(cutter), with: .color(SessionPalette.wax))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(label)
    }
}
```

- [ ] **Step 6: Write the intents**

`Sources/LaunchdotUI/Sessions/SessionActions.swift`:

```swift
import AppKit
import LaunchdotCore
import Observation

@MainActor
@Observable
final class SessionActions {
    @ObservationIgnored private let model: AppModel
    private(set) var lastError: String?

    init(model: AppModel) {
        self.model = model
    }

    func select(_ session: RunSession) {
        model.activeSessionID = session.id
    }

    func reload(_ session: RunSession) {
        perform { try await self.model.sessions.reload(session) }
    }

    func restart(_ session: RunSession) {
        perform { try await self.model.sessions.restart(session) }
    }

    func stop(_ session: RunSession) {
        Task { await model.sessions.stop(session) }
    }

    func reloadAll(_ project: Project) {
        Task { await model.sessions.reloadAll(in: project) }
    }

    func dismiss(_ session: RunSession) {
        model.sessions.dismiss(session)
        if model.activeSessionID == session.id {
            model.activeSessionID = nil
        }
    }

    func openURL(_ session: RunSession) {
        guard let url = session.webURL else { return }
        NSWorkspace.shared.open(url)
    }

    func openLog(_ session: RunSession) {
        guard let file = session.logFileURL else { return }
        let app = model.preferences.value(for: SessionPreferences.terminalApp)
        let directory = session.project.runDirectory
        Task {
            let failure = await Task.detached(priority: .userInitiated) { () -> String? in
                do {
                    try TerminalLauncher.tail(file, in: app, workingDirectory: directory)
                    return nil
                } catch {
                    return SessionActions.message(for: error)
                }
            }.value
            lastError = failure
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await operation()
                lastError = nil
            } catch {
                lastError = SessionActions.message(for: error)
            }
        }
    }

    private nonisolated static func message(for error: Error) -> String {
        switch error {
        case TerminalLaunchError.executableNotFound(let name):
            return "Could not find \(name)"
        case TerminalLaunchError.launchFailed(let name, let status):
            return "\(name) exited with status \(status)"
        case TerminalLaunchError.noXirpSession:
            return "No running Xirp session to attach the log to"
        case TerminalLaunchError.invalidXirpResponse:
            return "Unexpected answer from the Xirp CLI"
        case FlutterRunError.notRunning:
            return "The session is not running"
        case FlutterRunError.requestFailed(let reason):
            return reason
        case FlutterRunError.processExited:
            return "The session exited"
        default:
            return error.localizedDescription
        }
    }
}
```

- [ ] **Step 7: Write the section**

`Sources/LaunchdotUI/Sessions/SessionsSectionView.swift`:

```swift
import LaunchdotCore
import SwiftUI

private enum RowAction {
    case reload
    case restart
    case stop
    case openLog
    case openURL
    case dismiss

    var symbol: String {
        switch self {
        case .reload: return "bolt.fill"
        case .restart: return "arrow.clockwise"
        case .stop: return "stop.fill"
        case .openLog: return "doc.text"
        case .openURL: return "safari"
        case .dismiss: return "xmark"
        }
    }

    var help: String {
        switch self {
        case .reload: return "Hot reload"
        case .restart: return "Hot restart"
        case .stop: return "Stop"
        case .openLog: return "Open log in terminal"
        case .openURL: return "Open in browser"
        case .dismiss: return "Dismiss"
        }
    }
}

private extension RunStatus {
    var label: String {
        switch self {
        case .starting: return "Starting"
        case .building: return "Building"
        case .running: return "Running"
        case .reloading: return "Reloading"
        case .stopped: return "Stopped"
        case .failed: return "Failed"
        }
    }
}

@MainActor
public struct SessionsSectionView: View {
    private let model: AppModel
    @State private var actions: SessionActions

    public init(model: AppModel) {
        self.model = model
        _actions = State(initialValue: SessionActions(model: model))
    }

    public var body: some View {
        let sessions = model.sessions.sessions
        VStack(alignment: .leading, spacing: 6) {
            if sessions.isEmpty {
                Text("No sessions running")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(SessionGrouping.projectsOfferingReloadAll(sessions)) { project in
                    Button("Reload all in \(project.name)") { actions.reloadAll(project) }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11, weight: .medium))
                }
                LazyVStack(spacing: 2) {
                    ForEach(sessions) { session in
                        SessionRowView(session: session, isActive: model.activeSessionID == session.id, actions: actions)
                    }
                }
            }
            if let error = actions.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(SessionPalette.eclipse)
            }
        }
    }
}

private struct SessionRowView: View {
    let session: RunSession
    let isActive: Bool
    let actions: SessionActions

    var body: some View {
        HStack(spacing: 8) {
            SessionStatusGlyph(phase: MoonPhase.aggregate([session.status]), label: session.status.label)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.project.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text("\(session.target.name) · \(session.device.name)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            trailingStatus
            actionButtons
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(isActive ? SessionPalette.selection : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture { actions.select(session) }
    }

    @ViewBuilder
    private var trailingStatus: some View {
        if session.status.isLive {
            VStack(alignment: .trailing, spacing: 1) {
                Text(session.startedAt, style: .timer)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                if let lastReload = session.lastReload {
                    HStack(spacing: 2) {
                        Image(systemName: RowAction.reload.symbol)
                        Text(ReloadText.describe(lastReload))
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(SessionPalette.wax)
                }
            }
        } else if session.status == .failed, let summary = session.failureSummary {
            Text(summary)
                .font(.system(size: 11))
                .foregroundStyle(SessionPalette.eclipse)
                .lineLimit(1)
        } else {
            Text(session.status.label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 2) {
            button(.reload, enabled: session.status.canReload) { actions.reload(session) }
            button(.restart, enabled: session.status.canReload) { actions.restart(session) }
            button(.stop, enabled: session.status.isLive) { actions.stop(session) }
            button(.openLog, enabled: session.logFileURL != nil) { actions.openLog(session) }
            if session.webURL != nil {
                button(.openURL, enabled: true) { actions.openURL(session) }
            }
            if !session.status.isLive {
                button(.dismiss, enabled: true) { actions.dismiss(session) }
            }
        }
    }

    private func button(_ action: RowAction, enabled: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: action.symbol)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(action.help)
        .accessibilityLabel(action.help)
    }
}
```

- [ ] **Step 8: Build**

Run: `swift build`
Expected: `Build complete!` (the views are not yet reachable from `PanelView`; Task 14 inserts them).

- [ ] **Step 9: Commit**

```bash
git add Sources/LaunchdotUI/Sessions Sources/LaunchdotUI/Run/PillContent.swift Tests/LaunchdotUITests/PillContentTests.swift
git commit -m "feat(ui): add sessions section with moon-phase status and row actions"
```

---

### Task 12: LogSectionView

Spec §3.2 and §11.5. Rules this task enforces:
- the log view runs only while it is on screen: the feed is started by `.task(id:)`, which SwiftUI cancels when the view disappears (panel closed, section scrolled out of the lazy container, session switched);
- updates are driven by Observation of `SessionLog.totalLineCount` and throttled to one per 100 ms (at most 10 per second); with no new lines the feed does nothing and wakes nothing;
- the text storage is append-only: `LogTextSurface` appends attributed lines, trims from the front beyond 500 lines and rebuilds only on first show or filter change;
- filtering runs on a detached task over a snapshot of the ring buffer (off the main actor), and the cursor's total is set to the snapshot's total, so lines arriving meanwhile are neither lost nor duplicated.

**Files:**
- Create: `Sources/LaunchdotUI/Log/LogFeed.swift`
- Create: `Sources/LaunchdotUI/Log/LogTextView.swift`
- Create: `Sources/LaunchdotUI/Log/LogSectionView.swift`

- [ ] **Step 1: Write the feed**

`Sources/LaunchdotUI/Log/LogFeed.swift`:

```swift
import LaunchdotCore
import Observation

@MainActor
final class LogFeed {
    private static let interval: Duration = .milliseconds(100)

    private var cursor = LogTailCursor()
    private weak var log: SessionLog?
    private var filterTask: Task<Void, Never>?
    var onUpdate: (LogTailUpdate) -> Void = { _ in }

    func run(log: SessionLog, filter: String) async {
        self.log = log
        cursor.reset()
        cursor.setFilter(filter)
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        pull(log)
        arm(log, continuation)
        for await _ in changes {
            if Task.isCancelled { break }
            pull(log)
            arm(log, continuation)
            try? await Task.sleep(for: LogFeed.interval)
        }
        continuation.finish()
        filterTask?.cancel()
    }

    func changeFilter(_ text: String) {
        guard let log else { return }
        filterTask?.cancel()
        let snapshot = log.lines.elements
        let total = log.totalLineCount
        filterTask = Task { [weak self] in
            let rendered = await Task.detached(priority: .userInitiated) {
                LogTailCursor.render(snapshot, filter: text, limit: LogTailCursor.defaultVisibleLimit)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.onUpdate(self.cursor.adopt(filter: text, rendered: rendered, total: total))
        }
    }

    private func pull(_ log: SessionLog) {
        if let update = cursor.update(buffer: log.lines, total: log.totalLineCount) {
            onUpdate(update)
        }
    }

    private func arm(_ log: SessionLog, _ continuation: AsyncStream<Void>.Continuation) {
        withObservationTracking {
            _ = log.totalLineCount
        } onChange: {
            continuation.yield()
        }
    }
}
```

- [ ] **Step 2: Write the text surface**

`Sources/LaunchdotUI/Log/LogTextView.swift`:

```swift
import AppKit
import LaunchdotCore
import SwiftUI

@MainActor
final class LogTextSurface {
    private static let fontSize: CGFloat = 11
    private static let followTolerance: CGFloat = 24

    private let font = NSFont(name: "JetBrainsMono-Regular", size: LogTextSurface.fontSize)
        ?? NSFont.monospacedSystemFont(ofSize: LogTextSurface.fontSize, weight: .regular)
    private let errorBackground = NSColor(srgbRed: 0xB8 / 255, green: 0x32 / 255, blue: 0x2F / 255, alpha: 0.28)
    private var lineLengths: [Int] = []
    weak var textView: NSTextView?
    weak var scrollView: NSScrollView?

    func clear() {
        apply(LogTailUpdate(replace: true, dropFromFront: 0, lines: []))
    }

    func copyToPasteboard() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(textView?.string ?? "", forType: .string)
    }

    func apply(_ update: LogTailUpdate) {
        guard let textView, let storage = textView.textStorage else { return }
        let followTail = update.replace || isScrolledToEnd()
        storage.beginEditing()
        if update.replace {
            storage.deleteCharacters(in: NSRange(location: 0, length: storage.length))
            lineLengths.removeAll(keepingCapacity: true)
        } else if update.dropFromFront > 0 {
            let dropped = min(update.dropFromFront, lineLengths.count)
            let length = lineLengths.prefix(dropped).reduce(0, +)
            storage.deleteCharacters(in: NSRange(location: 0, length: length))
            lineLengths.removeFirst(dropped)
        }
        let appended = NSMutableAttributedString()
        for line in update.lines {
            let text = NSAttributedString(string: line.text + "\n", attributes: attributes(for: line.severity))
            appended.append(text)
            lineLengths.append(text.length)
        }
        storage.append(appended)
        storage.endEditing()
        if followTail {
            textView.scrollToEndOfDocument(nil)
        }
    }

    private func attributes(for severity: LogLineSeverity) -> [NSAttributedString.Key: Any] {
        switch severity {
        case .normal:
            return [.font: font, .foregroundColor: NSColor.labelColor]
        case .error:
            return [.font: font, .foregroundColor: NSColor.labelColor, .backgroundColor: errorBackground]
        }
    }

    private func isScrolledToEnd() -> Bool {
        guard let scrollView, let document = scrollView.documentView else { return true }
        return scrollView.contentView.bounds.maxY >= document.frame.maxY - Self.followTolerance
    }
}

struct LogTextView: NSViewRepresentable {
    let surface: LogTextSurface

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.drawsBackground = false
            textView.textContainerInset = NSSize(width: 6, height: 6)
            surface.textView = textView
        }
        surface.scrollView = scrollView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}
}
```

- [ ] **Step 3: Write the section**

`Sources/LaunchdotUI/Log/LogSectionView.swift`:

```swift
import LaunchdotCore
import SwiftUI

private enum LogAction {
    case copy
    case openInTerminal

    var symbol: String {
        switch self {
        case .copy: return "doc.on.doc"
        case .openInTerminal: return "terminal"
        }
    }

    var help: String {
        switch self {
        case .copy: return "Copy log"
        case .openInTerminal: return "Open in terminal"
        }
    }
}

@MainActor
public struct LogSectionView: View {
    private static let minimumHeight: CGFloat = 160
    private static let maximumHeight: CGFloat = 280

    private let model: AppModel
    @State private var actions: SessionActions
    @State private var feed = LogFeed()
    @State private var surface = LogTextSurface()
    @State private var filterText = ""

    public init(model: AppModel) {
        self.model = model
        _actions = State(initialValue: SessionActions(model: model))
    }

    private var session: RunSession? {
        let sessions = model.sessions.sessions
        return sessions.first { $0.id == model.activeSessionID } ?? sessions.last
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            LogTextView(surface: surface)
                .frame(minHeight: Self.minimumHeight, maxHeight: Self.maximumHeight)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    if session == nil {
                        Text("No session selected")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            if let error = actions.lastError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(SessionPalette.eclipse)
            }
        }
        .task(id: session?.id) { await follow() }
        .onChange(of: filterText) { _, newValue in feed.changeFilter(newValue) }
    }

    private var header: some View {
        HStack(spacing: 6) {
            TextField("Filter", text: $filterText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
            iconButton(.copy, enabled: session != nil) { surface.copyToPasteboard() }
            iconButton(.openInTerminal, enabled: session?.logFileURL != nil) {
                if let session { actions.openLog(session) }
            }
        }
    }

    private func follow() async {
        surface.clear()
        guard let session else { return }
        feed.onUpdate = { [surface] update in surface.apply(update) }
        await feed.run(log: session.log, filter: filterText)
    }

    private func iconButton(_ action: LogAction, enabled: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: action.symbol)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(action.help)
        .accessibilityLabel(action.help)
    }
}
```

- [ ] **Step 4: Build**

Run: `swift build`
Expected: `Build complete!`

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotUI/Log
git commit -m "feat(ui): add log section with throttled append-only tail, filter and copy"
```

---

### Task 13: Quit with active sessions

Spec §9: quitting with live sessions asks "Stop sessions" or "Keep running". Stopping uses `SessionStore.stop(_:)` for every live session at once; Plan 01's handle already escalates SIGTERM → SIGKILL, and Task 2's stop flag keeps the "session exited" banner from firing. Keeping them leaves the processes alive after Launchdot exits; Plan 07 later lists them as strays. The decision is pure Core logic; the dialog sits behind `QuitPrompting` so tests use a fake; `QuitCoordinator` is the only piece that touches `NSApplication`. `SessionStore` itself is not edited: the stop-all lives in an extension file.

**Files:**
- Create: `Sources/LaunchdotCore/Sessions/QuitFlow.swift`
- Create: `Sources/LaunchdotCore/Sessions/SessionStore+Stop.swift`
- Create: `Sources/LaunchdotUI/Sessions/AlertQuitPrompt.swift`
- Create: `Sources/LaunchdotUI/Sessions/QuitCoordinator.swift`
- Test: `Tests/LaunchdotCoreTests/QuitFlowTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/QuitFlowTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
private final class FakeQuitPrompt: QuitPrompting {
    private let choice: QuitChoice
    private(set) var askedCounts: [Int] = []

    init(choice: QuitChoice) {
        self.choice = choice
    }

    func choose(liveSessionCount: Int) -> QuitChoice {
        askedCounts.append(liveSessionCount)
        return choice
    }
}

@MainActor
final class QuitFlowTests: XCTestCase {
    private let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
    private let dev = Target(name: "dev")
    private let iPhone = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let pixel = Device(id: "pixel-1", name: "Pixel 9", platform: .android, kind: .physical)

    private func start(_ handle: FakeRunHandle, on device: Device, in store: SessionStore) async throws -> RunSession {
        try await store.start(project: project, target: dev, device: device, provider: FakeProvider(handles: [handle]))
    }

    func testNoLiveSessionsTerminatesNow() {
        XCTAssertEqual(QuitPolicy.decision(liveSessionCount: 0), .terminateNow)
    }

    func testLiveSessionsAsk() {
        XCTAssertEqual(QuitPolicy.decision(liveSessionCount: 2), .ask(liveSessionCount: 2))
    }

    func testChoiceMapsToOutcome() {
        XCTAssertEqual(QuitPolicy.outcome(for: .stopSessions), .stopThenTerminate)
        XCTAssertEqual(QuitPolicy.outcome(for: .keepRunning), .terminateNow)
    }

    func testStopAllStopsOnlyLiveSessions() async throws {
        let store = SessionStore()
        let live = FakeRunHandle()
        let ended = FakeRunHandle()
        let running = try await start(live, on: iPhone, in: store)
        let finished = try await start(ended, on: pixel, in: store)
        ended.emit(.exited(0))
        try await eventually { await MainActor.run { finished.status == .stopped } }
        await store.stopAll()
        XCTAssertEqual(live.stopCount.value, 1)
        XCTAssertEqual(ended.stopCount.value, 0)
        try await eventually { await MainActor.run { running.status == .stopped } }
    }

    func testFlowWithoutLiveSessionsDoesNotAsk() {
        let prompt = FakeQuitPrompt(choice: .stopSessions)
        let flow = QuitFlow(sessions: SessionStore(), prompt: prompt)
        XCTAssertEqual(flow.begin(onStopped: {}), .terminateNow)
        XCTAssertEqual(prompt.askedCounts, [])
    }

    func testKeepRunningTerminatesWithoutStopping() async throws {
        let store = SessionStore()
        let handle = FakeRunHandle()
        _ = try await start(handle, on: iPhone, in: store)
        let prompt = FakeQuitPrompt(choice: .keepRunning)
        let flow = QuitFlow(sessions: store, prompt: prompt)
        XCTAssertEqual(flow.begin(onStopped: {}), .terminateNow)
        XCTAssertEqual(prompt.askedCounts, [1])
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(handle.stopCount.value, 0)
    }

    func testStopSessionsStopsEverySessionThenFinishes() async throws {
        let store = SessionStore()
        let first = FakeRunHandle()
        let second = FakeRunHandle()
        _ = try await start(first, on: iPhone, in: store)
        _ = try await start(second, on: pixel, in: store)
        let prompt = FakeQuitPrompt(choice: .stopSessions)
        let flow = QuitFlow(sessions: store, prompt: prompt)
        let finished = LockedValue(false)
        XCTAssertEqual(flow.begin(onStopped: { finished.mutate { $0 = true } }), .stopThenTerminate)
        XCTAssertEqual(prompt.askedCounts, [2])
        try await eventually { finished.value }
        XCTAssertEqual(first.stopCount.value, 1)
        XCTAssertEqual(second.stopCount.value, 1)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter QuitFlowTests`
Expected: build failure, `cannot find type 'QuitPrompting' in scope`.

- [ ] **Step 3: Implement the decision and the flow**

`Sources/LaunchdotCore/Sessions/QuitFlow.swift`:

```swift
import Foundation

public enum QuitChoice: Equatable, Sendable {
    case stopSessions
    case keepRunning
}

public enum QuitDecision: Equatable, Sendable {
    case terminateNow
    case ask(liveSessionCount: Int)
}

public enum QuitOutcome: Equatable, Sendable {
    case terminateNow
    case stopThenTerminate
}

public enum QuitPolicy {
    public static func decision(liveSessionCount: Int) -> QuitDecision {
        liveSessionCount == 0 ? .terminateNow : .ask(liveSessionCount: liveSessionCount)
    }

    public static func outcome(for choice: QuitChoice) -> QuitOutcome {
        switch choice {
        case .stopSessions: return .stopThenTerminate
        case .keepRunning: return .terminateNow
        }
    }
}

@MainActor
public protocol QuitPrompting {
    func choose(liveSessionCount: Int) -> QuitChoice
}

@MainActor
public final class QuitFlow {
    private let sessions: SessionStore
    private let prompt: any QuitPrompting

    public init(sessions: SessionStore, prompt: any QuitPrompting) {
        self.sessions = sessions
        self.prompt = prompt
    }

    public func begin(onStopped: @escaping @MainActor () -> Void) -> QuitOutcome {
        switch QuitPolicy.decision(liveSessionCount: sessions.liveSessions.count) {
        case .terminateNow:
            return .terminateNow
        case .ask(let count):
            let outcome = QuitPolicy.outcome(for: prompt.choose(liveSessionCount: count))
            if outcome == .stopThenTerminate {
                let sessions = sessions
                Task {
                    await sessions.stopAll()
                    onStopped()
                }
            }
            return outcome
        }
    }
}
```

`Sources/LaunchdotCore/Sessions/SessionStore+Stop.swift`:

```swift
import Foundation

extension SessionStore {
    public var liveSessions: [RunSession] {
        sessions.filter { $0.status.isLive }
    }

    public func stopAll() async {
        let live = liveSessions
        await withTaskGroup(of: Void.self) { group in
            for session in live {
                group.addTask { await self.stop(session) }
            }
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter QuitFlowTests`
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 5: Write the dialog and the coordinator**

`Sources/LaunchdotUI/Sessions/AlertQuitPrompt.swift`:

```swift
import AppKit
import LaunchdotCore

enum QuitPromptButton: String {
    case stopSessions = "Stop sessions"
    case keepRunning = "Keep running"
}

@MainActor
public struct AlertQuitPrompt: QuitPrompting {
    public init() {}

    public func choose(liveSessionCount: Int) -> QuitChoice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = liveSessionCount == 1
            ? "1 session is still running"
            : "\(liveSessionCount) sessions are still running"
        alert.informativeText = "Stop them before quitting, or keep them running without Launchdot."
        alert.addButton(withTitle: QuitPromptButton.stopSessions.rawValue)
        alert.addButton(withTitle: QuitPromptButton.keepRunning.rawValue)
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn ? .stopSessions : .keepRunning
    }
}
```

`Sources/LaunchdotUI/Sessions/QuitCoordinator.swift`:

```swift
import AppKit
import LaunchdotCore

@MainActor
public final class QuitCoordinator {
    private let flow: QuitFlow

    public init(sessions: SessionStore, prompt: any QuitPrompting) {
        flow = QuitFlow(sessions: sessions, prompt: prompt)
    }

    public func reply(for application: NSApplication) -> NSApplication.TerminateReply {
        let outcome = flow.begin {
            application.reply(toApplicationShouldTerminate: true)
        }
        switch outcome {
        case .terminateNow: return .terminateNow
        case .stopThenTerminate: return .terminateLater
        }
    }
}
```

- [ ] **Step 6: Build**

Run: `swift build`
Expected: `Build complete!` (the coordinator is wired into the app delegate in Task 14).

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/Sessions/QuitFlow.swift Sources/LaunchdotCore/Sessions/SessionStore+Stop.swift Sources/LaunchdotUI/Sessions/AlertQuitPrompt.swift Sources/LaunchdotUI/Sessions/QuitCoordinator.swift Tests/LaunchdotCoreTests/QuitFlowTests.swift
git commit -m "feat(sessions): ask to stop or keep live sessions when quitting"
```

---

### Task 14: Insert into PanelView, wire the app delegate and verify manually

Plan 04's app delegate (`Sources/App/AppDelegate.swift`, Plan 04 Task 16) is the composition root; its "Insertion points for later plans" table names the anchors used here. `DeviceDisconnectMonitor` is not wired in this plan: Plan 05 has no Plan 03 dependency, and Plan 06's final wiring task feeds the monitor from Plan 03's `DeviceCatalog.devices`. Until then the `deviceDisconnected` kind is implemented and tested but not fed.

**Files:**
- Modify: `Sources/LaunchdotUI/PanelView.swift` (Plan 04, Task 13)
- Modify: `Sources/App/AppDelegate.swift` (Plan 04, Task 16)

- [ ] **Step 1: Show the Sessions and Log sections**

In `Sources/LaunchdotUI/PanelView.swift`:

Before:

```swift
        case .sessions:
            EmptyView()
```

After:

```swift
        case .sessions:
            SessionsSectionView(model: model)
```

Before:

```swift
        case .log:
            EmptyView()
```

After:

```swift
        case .log:
            LogSectionView(model: model)
```

- [ ] **Step 2: Keep the notifier, pruner and quit coordinator in the app delegate**

In `Sources/App/AppDelegate.swift`:

Before:

```swift
    private var catalogUpdates: Task<Void, Never>?
```

After:

```swift
    private var catalogUpdates: Task<Void, Never>?
    private var notifier: SessionNotifier!
    private var logPruner: LogPruneScheduler!
    private var quitCoordinator: QuitCoordinator!
```

- [ ] **Step 3: Build the store with log files and the notification sink**

Before:

```swift
        let sessions = SessionStore()
```

After:

```swift
        let notifier = SessionNotifier(
            delivery: SystemNotificationCenter(),
            enabledKinds: { preferences.value(for: SessionPreferences.enabledNotifications) }
        )
        let sessions = SessionStore(logDirectory: SessionLogWriter.defaultDirectory, notificationSink: notifier)
```

Before:

```swift
            makeProvider: { FlutterProvider(environment: await environmentStore.current()) }
        )
        self.preferences = preferences
```

After:

```swift
            makeProvider: { FlutterProvider(environment: await environmentStore.current()) }
        )
        notifier.panelOpen = { [unowned model] in model.presentation == .panel }
        self.preferences = preferences
```

- [ ] **Step 4: Start pruning and create the quit coordinator**

Keep the line `self.model = model` verbatim (Plan 12 inserts right after it).

Before:

```swift
        self.model = model
        dotPanel = DotPanelController(model: model)
```

After:

```swift
        self.model = model
        self.notifier = notifier
        logPruner = LogPruneScheduler(directory: SessionLogWriter.defaultDirectory)
        logPruner.start()
        quitCoordinator = QuitCoordinator(sessions: sessions, prompt: AlertQuitPrompt())
        dotPanel = DotPanelController(model: model)
```

- [ ] **Step 5: Ask before quitting with live sessions**

Before:

```swift
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
```

After:

```swift
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        quitCoordinator?.reply(for: sender) ?? .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
```

- [ ] **Step 6: Build everything**

Run: `swift build && swift test`
Expected: `Build complete!`, then all tests pass, 0 failures.
Run: `xcodegen generate && xcodebuild -scheme Launchdot -destination 'platform=macOS' -derivedDataPath build/xcode build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 7: Manual verification checklist**

Run the built app (`open build/xcode/Build/Products/Debug/Launchdot.app`; notifications need a bundle, so not `swift run`) against a real Flutter project and tick each item.

Sessions section
- [ ] A new session shows a waxing crescent while building, a full moon when running, a blood moon when it fails, and the uptime ticks without hovering.
- [ ] Reload and restart are enabled only while `running`, stop while the session is live; after a reload the row shows the bolt with the duration (`312ms`, `1.5s`), and the pill shows the same text.
- [ ] Row click makes it the active session (the pill label follows).
- [ ] Two sessions of the same project show "Reload all in <project>"; clicking it reloads both; a single session per project shows no such button.
- [ ] A web session shows the browser button and it opens the URL.
- [ ] Stopped or failed rows show the dismiss button and disappear when dismissed.
- [ ] 10 sessions render the panel's first frame in under 100 ms (Time Profiler, spec §11.1).

Log section and files
- [ ] `ls ~/Library/Logs/Launchdot/<project>/` shows `<session-id>.log` with the same lines as the view; the file grows while the app runs and is complete after the session ends (`lsof -p <launchdot pid>` shows no leftover handle).
- [ ] The view shows the last 500 lines, new lines appear at most 10 times per second, and it follows the tail only while scrolled to the bottom.
- [ ] Typing in the filter narrows the view case-insensitively without UI hitches; clearing it restores the tail.
- [ ] Lines containing `Error`, `Exception`, `FAILED`, `E/flutter` have the red highlight.
- [ ] Copy puts exactly the visible text on the clipboard.
- [ ] With the panel closed or the section scrolled away, Activity Monitor shows Launchdot at 0.0% CPU while the app logs heavily (feed cancelled).
- [ ] Temporarily change the store line in `AppDelegate.swift` to `SessionStore(logDirectory: SessionLogWriter.defaultDirectory, rotateAtBytes: 20_000, notificationSink: notifier)`: the log rotates to `<id>.1.log` and the terminal tail keeps following the new file (`-F`). Revert afterwards.
- [ ] `touch -t 202001010000 ~/Library/Logs/Launchdot/<project>/old.log`, relaunch the app: the file is gone within seconds (launch-time prune).

Open in terminal (each assumption from Task 8)
- [ ] Terminal: a new window runs `tail -n 200 -F <log>` without any permission prompt.
- [ ] iTerm: same, in iTerm.
- [ ] Ghostty: a new Ghostty window runs the tail (if `open --args -e` is not honoured by the installed version, record the version and adjust the Ghostty branch of `TerminalLauncher.launch` and its test).
- [ ] Xirp: with a running Xirp session for the project, a terminal tab opens and tails the log; with no running session the panel shows "No running Xirp session to attach the log to".

Notifications
- [ ] Build finished: banner while the panel is closed, no banner while it is open.
- [ ] Build failed: break the Dart code, run; banner "Build failed" with the error summary.
- [ ] Session exited: kill the app on the device (not via the stop button); banner "Session exited". Pressing stop shows no banner.
- [ ] Device disconnected: not fed until Plan 06's final wiring task; verify it there (unplug a device with a live session; banner "Device disconnected").
- [ ] Each kind can be switched off: use Settings › Notifications once Plan 10 lands; before that, temporarily return a reduced set from the `enabledKinds` closure in `AppDelegate.swift` and confirm the banner stops. Revert afterwards.

Quit
- [ ] No session: Quit in the panel footer quits immediately, no dialog.
- [ ] Two live sessions, Quit → dialog "2 sessions are still running" with "Stop sessions" and "Keep running".
- [ ] Stop sessions: Launchdot exits once both stopped; `pgrep -fl "flutter_tools|flutter run"` prints nothing; no "Session exited" banner.
- [ ] Keep running: Launchdot exits at once; `pgrep -fl "flutter_tools"` still lists the sessions' processes and the app keeps running on the device. A child writing to the closed stdout pipe may die from SIGPIPE; record what happens after a hot reload is triggered from the device or the app logs, and note it in the roadmap row if the sessions do not survive.

- [ ] **Step 8: Commit**

```bash
git add Sources
git commit -m "feat(panel): show sessions and log sections and wire notifications, log files, pruning and quit"
```

- [ ] **Step 9: Mark the plan done in the roadmap**

In `docs/superpowers/plans/2026-12-01-roadmap.md`, change the status of row 05 from `[written](2026-12-01-05-sessions-logs.md)` to `done`, then:

```bash
git add docs/superpowers/plans/2026-12-01-roadmap.md
git commit -m "docs: mark plan 05 as done"
```

---

## Self-review

**Spec coverage**

| Spec | Where |
|---|---|
| §3.2 Sessions: rows (moon status, project, target, device, uptime, reload/restart/stop/open log/open URL), select active, "Reload all" | Tasks 10, 11 |
| §3.2 Log: last 500 lines, filter, copy, errors highlighted, "Open in terminal" | Tasks 9, 12 |
| §3.6 four notification kinds, per-kind toggles, `buildFinished` only with panel closed | Tasks 1, 6, 7, 14 (`deviceDisconnected` fed by Plan 06's wiring task) |
| §9 quit with active sessions: ask "Stop sessions" / "Keep running", stop with SIGTERM → SIGKILL | Task 13 (`QuitPolicy`, `QuitFlow`, `SessionStore.stopAll`, `AlertQuitPrompt`, `QuitCoordinator`), Task 14 (`applicationShouldTerminate`) |
| Reload of unknown duration (`.zero`, Plan 09) shown as "sent" | Task 11 (`ReloadText`, pill and session row) |
| §5 log path `~/Library/Logs/Launchdot/<project>/<session-id>.log` | Task 3 (`SessionLogWriter`), Task 6 |
| §5 7-day pruning, §11.5 daily at `.background` | Task 4 |
| §5 `tail -f` in the configured terminal | Task 8 |
| §11.5 batching every 50 ms / 1,000, fan-out to ring buffer and file | Tasks 5, 6 |
| §11.5 64 KB buffered writes, flush per batch and on exit, 50 MB rotation | Task 3 |
| §11.5 log view only while visible, at most 10 updates per second, append-only storage, search off the main actor | Task 12 (`.task(id:)`, throttled observation, `LogTextSurface`, detached `render`) |
| §11.3 lazy lists with stable identity | Task 11 (`LazyVStack`, `RunSession.id`) |

**Placeholder scan:** no TBD/TODO; every code step has complete code. Tasks 11 and 14 edit Plan 04 files (`PillContent.swift`, `PillContentTests.swift`, `PanelView.swift`, `AppDelegate.swift`) with exact before/after blocks quoted from Plan 04's text.

**Type consistency:** `NotificationKind`, `NotificationTrigger.kind(for:previousStatus:userRequestedStop:)`, `RunSession.applyBatch(_:) -> [NotificationKind]`, `SessionNotificationSink.notify(_:for:)`, `SessionNotifier(delivery:enabledKinds:)`, `SessionLogWriter(directory:projectName:sessionID:rotateAtBytes:)`, `SessionStore(logDirectory:rotateAtBytes:notificationSink:)`, `LogTailCursor.update(buffer:total:)`/`adopt(filter:rendered:total:)`/`setFilter`/`reset`, `TerminalLauncher.tail(_:in:workingDirectory:)`, `ReloadText.describe(_:)`/`ReloadText.sent`, `QuitPolicy.decision(liveSessionCount:)`/`outcome(for:)`, `QuitPrompting.choose(liveSessionCount:)`, `QuitFlow(sessions:prompt:).begin(onStopped:)`, `SessionStore.liveSessions`/`stopAll()`, `QuitCoordinator(sessions:prompt:).reply(for:)`, `AlertQuitPrompt()`, `DeviceDisconnectMonitor(readDevices:sessions:notifier:)` are used with the same names and labels in every task that references them, and match the composition stage Plans 06, 07, 08, 10 and 11 diff against (`notifier`, `logPruner`, `quitCoordinator` stored properties on the app delegate).

**Contract deviations:** none to the declared signatures. Additive only: `SessionLogWriter.failure`, `SessionLogWriter.defaultDirectory/defaultRotationBytes`, `TerminalLauncher.tail(_:in:workingDirectory:)`, `LogPruner.retention`, `LogPruneScheduler`, `ReloadText` (Plan 04 file), the quit types, and new public Core types listed in the file structure. Behavioural choices: `tail -n 200 -F` instead of `tail -f` (follows rotation); Terminal/iTerm launched through a `.command` script instead of AppleScript (no Automation permission).
