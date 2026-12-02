# Plan 11 — Performance Instrumentation and Budgets Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every performance budget of spec §11.1 measurable and enforced: `os_signpost` intervals at the eight hot spots, performance tests that judge themselves against `Tools/perf-budgets.json`, an idle soak test that runs on CI runners, an `xctrace` profiling wrapper, and a CI `perf` job in release configuration.

**Architecture:** `Signposts` (LaunchdotCore, `Performance/`) wraps `OSSignposter` and also records per-name interval statistics in a lock-protected recorder, so the same instrumentation feeds Instruments and the tests. Existing code from Plans 01–08 is instrumented in place: the real method keeps its name, signature and body, and gains a `Signposts.begin` plus `defer { Signposts.end(…) }` pair (or a `Signposts.interval` wrap) as exact before/after diffs against the code those plans write. Performance tests compute throughput and latency themselves (median of N runs) and compare against typed `Decodable` budgets with a 20% tolerance; XCTest baselines are not used. A `TelemetryReporter` answers `SIGUSR1` by writing a JSON snapshot (footprint, CPU, kernel wakeup counters, signpost statistics) so `Tools/idle-soak.sh` can judge an idle app without `powermetrics` or root.

**Tech Stack:** Swift 5.10 tools, `os` (`OSSignposter`, `OSAllocatedUnfairLock`), Darwin `task_info`/`getrusage`, XCTest, bash, `ps`, `xctrace`, GitHub Actions on `macos-15`. No third-party dependencies.

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §11.1 (budgets), §11.10 (measuring), §12 (CI). Contract: `2026-12-01-interfaces.md` section "Plan 11".

**Prerequisites:** Plans 01–08 and 10 are merged (execution order 01 → 02 → (03, 04, 09) → 05 → 07 → 06 → 10 → 08 → 11 → 12). The edits below are anchored on that code:
- Task 3: Plan 01's `FlutterRunHandle.send(_:)`, Plan 05's `SessionStore` event pump, Plan 08's `SessionStore.reload/restart` (returning `@discardableResult Duration`).
- Task 4: Plan 02's `ShellEnvironmentCapture.capture(shell:timeout:)` and `ProjectCatalog.scan()`, Plan 07's `ProcessScanner.scan(includePorts:sessionRoots:)`.
- Task 5: Plan 04's `DotPanelController` and the `AppDelegate` composition root as Plans 05, 07, 06, 08 and 10 leave it.
- Task 9: Plan 02's `ProjectCatalog`/`ProjectDetector`/`DetectedProject`, Plan 07's `ProcessScanner()`.
- Task 12: the CI workflow of Plan 01 plus Plan 04's `app` job.

**Conventions for every task:**
- No comments in code (Swift, bash, YAML). Names carry the meaning.
- Signpost names, metric ids, directions and environment keys are typed enums or constants, never bare literals in `switch` or call sites.
- JSON (budgets, soak report, telemetry) is decoded into typed `Decodable` structs, never `[String: Any]`.
- Commit messages: Conventional Commits, English, no co-author lines.

**Deviations from the spec and contract (decided here, with reasons):**
1. **Instruments templates.** The spec (§11.10) asks for committed templates under `Tools/Instruments/`. `.tracetemplate` files are binary, can only be authored in the Instruments GUI, cannot be reviewed in a diff and drift with each Xcode version. `Tools/profile.sh` uses the **built-in** `xctrace` templates (`Time Profiler`, `Allocations`, `Animation Hitches`, `Power Profiler`, falling back to `Energy Log` on older Xcode) by name, so the measurement is repeatable without binary blobs.
2. **Idle soak counters do not travel over the control socket.** The contract fixes no diagnostics request in Plan 08's `ControlRequest`, and answering over the socket would couple the idle test to the accept path it is supposed to observe. The soak uses `SIGUSR1` (a `DispatchSource` signal source: event-driven, zero idle cost, no dependency on Plan 08) and a JSON file. See "Decision record: idle soak method" below.
3. **"Zero timer wakeups" gate** is two-level: signpost-counted background work must be exactly zero during idle (deterministic), and kernel interrupt wakeups must stay under a noise floor of 6 per minute, which sits below the slowest periodic timer any plan introduces (3 s = 20 per minute).
4. **Idle memory** is gated on `phys_footprint` (what the spec's `footprint` tool reports), not RSS. RSS includes shared AppKit frameworks and would exceed 60 MB for a healthy app; RSS is used only to check stability (growth).
5. **Public API beyond the contract** (allowed by the contract): `Signposts.begin/end/intervalSync/statistics/snapshot`, `SignpostToken`, `IntervalStatistics`, `IntervalEntry`, `LaunchTrace`, `ReloadTrace`, `TelemetrySampler`, `TelemetrySnapshot`, `TelemetryReporter`, `TelemetryEnvironment`. The contract's `Signposts.interval` and `SignpostName` are unchanged (extra conformances only).
6. **Not CI-gated** (needs a GPU, a display or `powermetrics`): hover to pill animation hitches, CPU with two running sessions, panel-open first frame. They are covered by `Tools/profile.sh` plus the signpost intervals and checked by hand before a release; the coverage matrix is in the README section of Task 12.
7. **Release-configuration tests** need `-Xswiftc -enable-testing`, otherwise `@testable import` fails in `-c release`.
8. **Instrumentation is in place.** No method is renamed or wrapped by a second method: each instrumented method keeps its name and signature, and the edit adds a begin/`defer` end pair (or a `Signposts.interval` wrap) to its existing body. Every insertion is an exact before/after diff against the code of Plans 01, 02, 04, 05, 07, 08 and 10.
9. **`hoverToPill` is measured in `DotPanelController.presentationDidChange()`**, not in `setPresentation(_:)`: hover reaches the pill through `model.handle(.pointerEntered)` and the observation of `model.presentation`, so `setPresentation(_:)` (used only by external callers such as Plan 10's "open panel") never sees a hover. `setPresentation(_:)` stays untouched.
10. **`logBatch` is one Plan 05 batch** (50 ms / 1,000 events) delivered by `SessionStore`'s event pump: the main-actor apply plus the log-file append. The per-chunk read in `FlutterRunHandle.consume` is not signposted; at 50,000 lines/s it would add thousands of intervals per second.
11. **Subsystem** is the app's bundle identifier `com.samuelbrandani.launchdot` (Plan 04's `PRODUCT_BUNDLE_IDENTIFIER`, Plan 08's `ControlPaths.appBundleIdentifier`), category `Performance`.

---

## Decision record: idle soak method

Requirement: launch the built app with no sessions for 10 minutes, assert stable memory and no timer wakeups, on a GitHub-hosted `macos-15` runner.

| Option | Verdict |
|---|---|
| `powermetrics --samplers tasks` | Needs root; on the virtualized runners the task energy counters are unreliable; the spec already marks it as a manual measurement. Rejected for CI. |
| `top -l N -stats idlew` | Per-process wakeups without root, but the column is cumulative or delta depending on the sample index and the output is a text table to scrape. Fragile. Rejected. |
| `spindump`, `sample`, `dtrace` | Need root or SIP changes. Rejected. |
| `log stream` | Cannot count timer firings. Rejected. |
| Control socket (Plan 08) | The contract fixes no diagnostics request, and a request on the socket wakes the very accept loop under test. Rejected. |
| **`SIGUSR1` + JSON snapshot, plus external `ps`** | Chosen. |

Chosen method, in three layers:
1. **Kernel counters of the app's own task** (`task_info(TASK_POWER_INFO_V2)` gives `task_interrupt_wakeups`, `TASK_VM_INFO` gives `phys_footprint`), read by the app on `SIGUSR1`. No root, works on VMs, and the signal source is event-driven so it costs nothing while idle.
2. **Signpost statistics** in the same snapshot. During the idle window the counts of `logBatch`, `processScan`, `projectScan` and `environmentCapture` must not move: that is the exact, flake-free check for "no periodic work from Launchdot code".
3. **External `ps -o rss= -o cputime=`** sampled by the script every 10 s. It does not trust the app's self-report and gives CPU and RSS growth.

The snapshot request itself wakes the process, so the script takes two snapshots back to back (calibration) and subtracts the cost of one request from the idle delta.

---

## File structure

```
Sources/LaunchdotCore/Performance/
  SignpostName.swift          SignpostName + static names + subsystem constants
  IntervalStatistics.swift    IntervalStatistics, IntervalEntry
  IntervalRecorder.swift      lock-protected per-name statistics
  Signposts.swift             Signposts, SignpostToken
  ReloadTrace.swift           task-local token: click → request written
  LaunchTrace.swift           launch → dot visible token
  TelemetrySnapshot.swift     Codable snapshot
  TelemetrySampler.swift      task_info / getrusage readers
  TelemetryReporter.swift     SIGUSR1 → JSON file
Sources/LaunchdotCore/Flutter/FlutterRunHandle.swift     modified (Plan 01: send)
Sources/LaunchdotCore/Sessions/SessionStore.swift        modified (Plans 05/08: pump, reload, restart)
Sources/LaunchdotCore/Environment/ShellEnvironmentCapture.swift   modified (Plan 02)
Sources/LaunchdotCore/Discovery/ProjectCatalog.swift     modified (Plan 02)
Sources/LaunchdotCore/Processes/ProcessScanner.swift     modified (Plan 07)
Sources/LaunchdotUI/DotPanelController.swift             modified (Plan 04)
Sources/App/PerformanceBootstrap.swift                   new (app target)
Sources/App/AppDelegate.swift                            modified (Plan 04 composition root)
Tools/perf-budgets.json
Tools/idle-soak.sh
Tools/profile.sh
Tests/LaunchdotCoreTests/
  SignpostsTests.swift
  TelemetryTests.swift
  LaunchTraceTests.swift
  SignpostInstrumentationTests.swift
  ScanInstrumentationTests.swift
  Fixtures/fake-flutter-flood.sh
  Performance/
    Support/PerfBudgets.swift
    Support/PerfGate.swift
    Support/PerfMeasure.swift
    Support/PerfWorkload.swift
    Support/SyntheticOutput.swift
    Support/GeneratedProjectTree.swift
    Support/IdleSoakReport.swift
    PerfBudgetsTests.swift
    SyntheticOutputTests.swift
    IdleSoakEvaluatorTests.swift
    IdleSoakReportTests.swift
    LogIngestionPerformanceTests.swift
    MachineParsePerformanceTests.swift
    RingBufferPerformanceTests.swift
    SignpostOverheadPerformanceTests.swift
    ReloadLatencyPerformanceTests.swift
    ProcessScanPerformanceTests.swift
    ProjectScanPerformanceTests.swift
.github/workflows/ci.yml
README.md                      modified
```

Naming rule that the CI filters rely on: every class that measures against the budgets ends in `PerformanceTests`; the class that judges a soak report is `IdleSoakReportTests`; pure logic tests have neither suffix and run in the normal debug `swift test`.

---

### Task 1: Signposts and the interval recorder

**Files:**
- Create: `Sources/LaunchdotCore/Performance/SignpostName.swift`
- Create: `Sources/LaunchdotCore/Performance/IntervalStatistics.swift`
- Create: `Sources/LaunchdotCore/Performance/IntervalRecorder.swift`
- Create: `Sources/LaunchdotCore/Performance/Signposts.swift`
- Test: `Tests/LaunchdotCoreTests/SignpostsTests.swift`

Intervals are recorded in-process in addition to being emitted to the unified log, so tests and the soak snapshot can read them without Instruments. Tests use deltas of the global statistics (XCTest runs serially in one process, and other tests also record intervals).

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/SignpostsTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class SignpostsTests: XCTestCase {
    private struct Failure: Error {}

    func testStaticNamesMatchRawValues() {
        for name in SignpostName.allCases {
            XCTAssertEqual("\(name.staticName)", name.rawValue)
        }
    }

    func testIntervalRecordsCountAndDuration() async {
        let before = Signposts.statistics(.hoverToPill)
        let value = await Signposts.interval(.hoverToPill) {
            try? await Task.sleep(for: .milliseconds(20))
            return 42
        }
        let delta = Signposts.statistics(.hoverToPill).subtracting(before)
        XCTAssertEqual(value, 42)
        XCTAssertEqual(delta.count, 1)
        XCTAssertGreaterThanOrEqual(delta.totalNanoseconds, 19_000_000)
    }

    func testIntervalRecordsEvenWhenBodyThrows() async {
        let before = Signposts.statistics(.reloadRoundTrip)
        do {
            try await Signposts.interval(.reloadRoundTrip) { () async throws -> Void in throw Failure() }
            XCTFail("Expected the body error to propagate")
        } catch {
            XCTAssertTrue(error is Failure)
        }
        XCTAssertEqual(Signposts.statistics(.reloadRoundTrip).subtracting(before).count, 1)
    }

    func testIntervalSyncReturnsValueAndRecords() {
        let before = Signposts.statistics(.processScan)
        let value = Signposts.intervalSync(.processScan) { 7 }
        XCTAssertEqual(value, 7)
        XCTAssertEqual(Signposts.statistics(.processScan).subtracting(before).count, 1)
    }

    func testBeginAndEndSpanSeparateCalls() async throws {
        let before = Signposts.statistics(.launch)
        let token = Signposts.begin(.launch)
        try await Task.sleep(for: .milliseconds(10))
        Signposts.end(token)
        let delta = Signposts.statistics(.launch).subtracting(before)
        XCTAssertEqual(delta.count, 1)
        XCTAssertGreaterThanOrEqual(delta.totalNanoseconds, 9_000_000)
    }

    func testConcurrentIntervalsAreAllCounted() async {
        let before = Signposts.statistics(.projectScan)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<100 {
                group.addTask { Signposts.intervalSync(.projectScan) {} }
            }
        }
        XCTAssertEqual(Signposts.statistics(.projectScan).subtracting(before).count, 100)
    }

    func testSnapshotListsEveryNameOnceInDeclarationOrder() {
        XCTAssertEqual(Signposts.snapshot().map(\.name), SignpostName.allCases)
    }

    func testMeanNanoseconds() {
        let statistics = IntervalStatistics(count: 2, totalNanoseconds: 30, maxNanoseconds: 20)
        XCTAssertEqual(statistics.meanNanoseconds, 15)
        XCTAssertEqual(IntervalStatistics.empty.meanNanoseconds, 0)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter SignpostsTests`
Expected: build failure, `cannot find 'SignpostName' in scope`.

- [ ] **Step 3: Implement the names**

`Sources/LaunchdotCore/Performance/SignpostName.swift`:

```swift
public enum SignpostName: String, CaseIterable, Codable, Sendable {
    case launch
    case hoverToPill
    case reloadRequest
    case reloadRoundTrip
    case logBatch
    case processScan
    case projectScan
    case environmentCapture
}

public enum SignpostSubsystem {
    public static let identifier = "com.samuelbrandani.launchdot"
    public static let category = "Performance"
}

extension SignpostName {
    var staticName: StaticString {
        switch self {
        case .launch: return "launch"
        case .hoverToPill: return "hoverToPill"
        case .reloadRequest: return "reloadRequest"
        case .reloadRoundTrip: return "reloadRoundTrip"
        case .logBatch: return "logBatch"
        case .processScan: return "processScan"
        case .projectScan: return "projectScan"
        case .environmentCapture: return "environmentCapture"
        }
    }
}
```

- [ ] **Step 4: Implement the statistics types**

`Sources/LaunchdotCore/Performance/IntervalStatistics.swift`:

```swift
public struct IntervalStatistics: Codable, Equatable, Sendable {
    public static let empty = IntervalStatistics(count: 0, totalNanoseconds: 0, maxNanoseconds: 0)

    public var count: Int
    public var totalNanoseconds: UInt64
    public var maxNanoseconds: UInt64

    public init(count: Int, totalNanoseconds: UInt64, maxNanoseconds: UInt64) {
        self.count = count
        self.totalNanoseconds = totalNanoseconds
        self.maxNanoseconds = maxNanoseconds
    }

    public var meanNanoseconds: Double {
        count == 0 ? 0 : Double(totalNanoseconds) / Double(count)
    }

    public func subtracting(_ earlier: IntervalStatistics) -> IntervalStatistics {
        IntervalStatistics(
            count: count - earlier.count,
            totalNanoseconds: totalNanoseconds &- earlier.totalNanoseconds,
            maxNanoseconds: maxNanoseconds
        )
    }
}

public struct IntervalEntry: Codable, Equatable, Sendable {
    public let name: SignpostName
    public let statistics: IntervalStatistics

    public init(name: SignpostName, statistics: IntervalStatistics) {
        self.name = name
        self.statistics = statistics
    }
}
```

`Sources/LaunchdotCore/Performance/IntervalRecorder.swift`:

```swift
import os

final class IntervalRecorder: Sendable {
    private let storage = OSAllocatedUnfairLock(initialState: [SignpostName: IntervalStatistics]())

    func record(_ name: SignpostName, nanoseconds: UInt64) {
        storage.withLock { state in
            var entry = state[name] ?? .empty
            entry.count += 1
            entry.totalNanoseconds &+= nanoseconds
            entry.maxNanoseconds = max(entry.maxNanoseconds, nanoseconds)
            state[name] = entry
        }
    }

    func statistics(_ name: SignpostName) -> IntervalStatistics {
        storage.withLock { $0[name] ?? .empty }
    }

    func entries() -> [IntervalEntry] {
        storage.withLock { state in
            SignpostName.allCases.map { IntervalEntry(name: $0, statistics: state[$0] ?? .empty) }
        }
    }
}
```

- [ ] **Step 5: Implement Signposts**

`Sources/LaunchdotCore/Performance/Signposts.swift`:

```swift
import Foundation
import os

public struct SignpostToken: @unchecked Sendable {
    let name: SignpostName
    let state: OSSignpostIntervalState
    let startedAtNanoseconds: UInt64
}

public enum Signposts {
    private static let signposter = OSSignposter(
        subsystem: SignpostSubsystem.identifier,
        category: SignpostSubsystem.category
    )
    private static let recorder = IntervalRecorder()

    public static func begin(_ name: SignpostName) -> SignpostToken {
        let state = signposter.beginInterval(name.staticName, id: signposter.makeSignpostID())
        return SignpostToken(name: name, state: state, startedAtNanoseconds: DispatchTime.now().uptimeNanoseconds)
    }

    public static func end(_ token: SignpostToken) {
        signposter.endInterval(token.name.staticName, token.state)
        recorder.record(token.name, nanoseconds: DispatchTime.now().uptimeNanoseconds &- token.startedAtNanoseconds)
    }

    public static func interval<T>(_ name: SignpostName, _ body: () async throws -> T) async rethrows -> T {
        let token = begin(name)
        defer { end(token) }
        return try await body()
    }

    public static func intervalSync<T>(_ name: SignpostName, _ body: () throws -> T) rethrows -> T {
        let token = begin(name)
        defer { end(token) }
        return try body()
    }

    public static func statistics(_ name: SignpostName) -> IntervalStatistics {
        recorder.statistics(name)
    }

    public static func snapshot() -> [IntervalEntry] {
        recorder.entries()
    }
}
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter SignpostsTests`
Expected: `Executed 8 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/Performance Tests/LaunchdotCoreTests/SignpostsTests.swift
git commit -m "feat(perf): add signpost intervals with in-process statistics"
```

---

### Task 2: Telemetry snapshot, sampler and SIGUSR1 reporter

**Files:**
- Create: `Sources/LaunchdotCore/Performance/TelemetrySnapshot.swift`
- Create: `Sources/LaunchdotCore/Performance/TelemetrySampler.swift`
- Create: `Sources/LaunchdotCore/Performance/TelemetryReporter.swift`
- Test: `Tests/LaunchdotCoreTests/TelemetryTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/TelemetryTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class TelemetryTests: XCTestCase {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("launchdot-telemetry-\(UUID().uuidString).json")
    }

    func testSamplerReadsPlausibleValues() {
        let first = TelemetrySampler.sample()
        let second = TelemetrySampler.sample()
        XCTAssertGreaterThan(first.footprintBytes, 1_000_000)
        XCTAssertGreaterThan(first.cpuMicroseconds, 0)
        XCTAssertGreaterThanOrEqual(second.cpuMicroseconds, first.cpuMicroseconds)
        XCTAssertGreaterThanOrEqual(second.interruptWakeups, first.interruptWakeups)
        XCTAssertEqual(first.intervals.map(\.name), SignpostName.allCases)
    }

    func testSnapshotRoundTripsThroughJSON() throws {
        let original = TelemetrySampler.sample()
        let decoded = try JSONDecoder().decode(TelemetrySnapshot.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded, original)
    }

    func testSnapshotLooksUpStatisticsByName() {
        let entry = IntervalEntry(name: .launch, statistics: IntervalStatistics(count: 1, totalNanoseconds: 5, maxNanoseconds: 5))
        let snapshot = TelemetrySnapshot(footprintBytes: 1, cpuMicroseconds: 2, interruptWakeups: 3, platformIdleWakeups: 4, intervals: [entry])
        XCTAssertEqual(snapshot.statistics(for: .launch).count, 1)
        XCTAssertEqual(snapshot.statistics(for: .logBatch), .empty)
    }

    func testReporterIsAbsentWithoutEnvironmentKey() {
        XCTAssertNil(TelemetryReporter.fromEnvironment([:]))
        XCTAssertNil(TelemetryReporter.fromEnvironment([TelemetryEnvironment.fileKey: ""]))
    }

    func testReporterIsCreatedFromEnvironmentKey() {
        let reporter = TelemetryReporter.fromEnvironment([TelemetryEnvironment.fileKey: "/tmp/launchdot-telemetry.json"])
        XCTAssertEqual(reporter?.fileURL.path, "/tmp/launchdot-telemetry.json")
    }

    func testSignalWritesSnapshotFile() async throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let reporter = TelemetryReporter(fileURL: file)
        reporter.start()
        defer { reporter.stop() }

        XCTAssertEqual(kill(getpid(), SIGUSR1), 0)
        try await eventually { FileManager.default.fileExists(atPath: file.path) }

        let snapshot = try JSONDecoder().decode(TelemetrySnapshot.self, from: Data(contentsOf: file))
        XCTAssertGreaterThan(snapshot.footprintBytes, 1_000_000)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter TelemetryTests`
Expected: build failure, `cannot find 'TelemetrySampler' in scope`.

- [ ] **Step 3: Implement the snapshot**

`Sources/LaunchdotCore/Performance/TelemetrySnapshot.swift`:

```swift
public struct TelemetrySnapshot: Codable, Equatable, Sendable {
    public let footprintBytes: UInt64
    public let cpuMicroseconds: UInt64
    public let interruptWakeups: UInt64
    public let platformIdleWakeups: UInt64
    public let intervals: [IntervalEntry]

    public init(
        footprintBytes: UInt64,
        cpuMicroseconds: UInt64,
        interruptWakeups: UInt64,
        platformIdleWakeups: UInt64,
        intervals: [IntervalEntry]
    ) {
        self.footprintBytes = footprintBytes
        self.cpuMicroseconds = cpuMicroseconds
        self.interruptWakeups = interruptWakeups
        self.platformIdleWakeups = platformIdleWakeups
        self.intervals = intervals
    }

    public func statistics(for name: SignpostName) -> IntervalStatistics {
        intervals.first { $0.name == name }?.statistics ?? .empty
    }
}
```

- [ ] **Step 4: Implement the sampler**

`Sources/LaunchdotCore/Performance/TelemetrySampler.swift`:

```swift
import Darwin
import Foundation

public enum TelemetrySampler {
    public static func sample() -> TelemetrySnapshot {
        let power = powerInfo()
        return TelemetrySnapshot(
            footprintBytes: footprintBytes(),
            cpuMicroseconds: cpuMicroseconds(),
            interruptWakeups: power.cpu_energy.task_interrupt_wakeups,
            platformIdleWakeups: power.cpu_energy.task_platform_idle_wakeups,
            intervals: Signposts.snapshot()
        )
    }

    private static func footprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { raw in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), raw, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }

    private static func powerInfo() -> task_power_info_v2_data_t {
        var info = task_power_info_v2_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_power_info_v2_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { raw in
                task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO_V2), raw, &count)
            }
        }
        return info
    }

    private static func cpuMicroseconds() -> UInt64 {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
        return microseconds(usage.ru_utime) + microseconds(usage.ru_stime)
    }

    private static func microseconds(_ value: timeval) -> UInt64 {
        UInt64(value.tv_sec) * 1_000_000 + UInt64(value.tv_usec)
    }
}
```

- [ ] **Step 5: Implement the reporter**

`Sources/LaunchdotCore/Performance/TelemetryReporter.swift`:

```swift
import Foundation

public enum TelemetryEnvironment {
    public static let fileKey = "LAUNCHDOT_TELEMETRY_FILE"
}

public final class TelemetryReporter: @unchecked Sendable {
    public let fileURL: URL
    private let queue = DispatchQueue(label: "com.samuelbrandani.launchdot.telemetry", qos: .utility)
    private var source: DispatchSourceSignal?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func fromEnvironment(
        _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> TelemetryReporter? {
        guard let path = environment[TelemetryEnvironment.fileKey], !path.isEmpty else { return nil }
        return TelemetryReporter(fileURL: URL(fileURLWithPath: path))
    }

    public func start() {
        guard source == nil else { return }
        signal(SIGUSR1, SIG_IGN)
        let signalSource = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: queue)
        let destination = fileURL
        signalSource.setEventHandler {
            Self.write(to: destination)
        }
        signalSource.resume()
        source = signalSource
    }

    public func stop() {
        source?.cancel()
        source = nil
        signal(SIGUSR1, SIG_DFL)
    }

    private static func write(to url: URL) {
        guard let data = try? JSONEncoder().encode(TelemetrySampler.sample()) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter TelemetryTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/Performance Tests/LaunchdotCoreTests/TelemetryTests.swift
git commit -m "feat(perf): add telemetry snapshot written on SIGUSR1"
```

---

### Task 3: Instrument the session hot paths (log batch, reload request, reload round trip)

Insertion points, against the code Plans 01, 05 and 08 ship:

| Interval | Begins | Ends |
|---|---|---|
| `logBatch` | `SessionStore` event pump (Plan 05 Task 6), when a batch arrives from `EventBatcher` | after the batch is applied on the main actor and appended to the log file |
| `reloadRequest` | `SessionStore.reload` / `restart` (Plan 08 Task 7 version), around the `handle` call | `FlutterRunHandle.send` (Plan 01), right after `process.write` returns |
| `reloadRoundTrip` | `FlutterRunHandle.send`, before the write | when the `app.restart` response resumes the continuation |

`RunHandle` is fixed by the contract, so the begin/end of `reloadRequest` cannot pass a token through `hotReload()`. A task-local (`ReloadTrace`) carries it across the actor hop within the same task.

**Files:**
- Create: `Sources/LaunchdotCore/Performance/ReloadTrace.swift`
- Modify: `Sources/LaunchdotCore/Flutter/FlutterRunHandle.swift`
- Modify: `Sources/LaunchdotCore/Sessions/SessionStore.swift`
- Test: `Tests/LaunchdotCoreTests/SignpostInstrumentationTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/SignpostInstrumentationTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
final class SignpostInstrumentationTests: XCTestCase {
    private let device = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
    private let project = Project(name: "demo", root: FileManager.default.temporaryDirectory)

    func testReloadRecordsRequestRoundTripAndLogBatchIntervals() async throws {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter", withExtension: "sh", subdirectory: "Fixtures"))
        let provider = FlutterProvider(environment: ProcessInfo.processInfo.environment, invocation: ["/bin/bash", script.path])
        let store = SessionStore()
        let session = try await store.start(project: project, target: Target(name: "default"), device: device, provider: provider)
        try await eventually { await MainActor.run { session.status == .running } }

        let requestBefore = Signposts.statistics(.reloadRequest)
        let roundTripBefore = Signposts.statistics(.reloadRoundTrip)
        let batchBefore = Signposts.statistics(.logBatch)

        try await store.reload(session)

        XCTAssertEqual(Signposts.statistics(.reloadRequest).subtracting(requestBefore).count, 1)
        XCTAssertEqual(Signposts.statistics(.reloadRoundTrip).subtracting(roundTripBefore).count, 1)
        XCTAssertLessThan(Signposts.statistics(.reloadRequest).subtracting(requestBefore).meanNanoseconds, 5_000_000)
        try await eventually { Signposts.statistics(.logBatch).subtracting(batchBefore).count > 0 }

        await store.stop(session)
    }

    func testRestartRecordsRequestInterval() async throws {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter", withExtension: "sh", subdirectory: "Fixtures"))
        let provider = FlutterProvider(environment: ProcessInfo.processInfo.environment, invocation: ["/bin/bash", script.path])
        let store = SessionStore()
        let session = try await store.start(project: project, target: Target(name: "default"), device: device, provider: provider)
        try await eventually { await MainActor.run { session.status == .running } }

        let before = Signposts.statistics(.reloadRequest)
        try await store.restart(session)
        XCTAssertEqual(Signposts.statistics(.reloadRequest).subtracting(before).count, 1)

        await store.stop(session)
    }

    func testReloadWithoutTraceDoesNotRecordRequestInterval() async throws {
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter", withExtension: "sh", subdirectory: "Fixtures"))
        let provider = FlutterProvider(environment: ProcessInfo.processInfo.environment, invocation: ["/bin/bash", script.path])
        let handle = try await provider.run(project: project, target: Target(name: "default"), device: device)
        var events = handle.events.makeAsyncIterator()
        while let event = await events.next() {
            if case .started = event { break }
        }

        let before = Signposts.statistics(.reloadRequest)
        _ = try await handle.hotReload()
        XCTAssertEqual(Signposts.statistics(.reloadRequest).subtracting(before).count, 0)

        await handle.stop()
    }
}
```

The `logBatch` check uses `eventually` because Plan 05's `EventBatcher` delivers a batch up to 50 ms after its first event; the reload's `.reloaded` event alone guarantees one batch.

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter SignpostInstrumentationTests`
Expected: FAIL, `XCTAssertEqual failed: ("0") is not equal to ("1")` for the `reloadRequest` and `reloadRoundTrip` counts, and `Condition not met within 5.0 seconds` for `logBatch`.

- [ ] **Step 3: Implement ReloadTrace**

`Sources/LaunchdotCore/Performance/ReloadTrace.swift`:

```swift
public enum ReloadTrace {
    @TaskLocal private static var pending: SignpostToken?

    public static func trace<T>(_ operation: () async throws -> T) async rethrows -> T {
        try await $pending.withValue(Signposts.begin(.reloadRequest), operation: operation)
    }

    static func finishRequest() {
        guard let token = pending else { return }
        Signposts.end(token)
    }
}
```

- [ ] **Step 4: Instrument `FlutterRunHandle.send` (Plan 01)**

In `Sources/LaunchdotCore/Flutter/FlutterRunHandle.swift`, the method keeps its name and signature; its existing body moves inside `Signposts.interval(.reloadRoundTrip)` and the request interval ends right after the write.

Before:

```swift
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
```

After:

```swift
    private func send(_ request: MachineRequest) async throws {
        let line = try request.encodedLine()
        try await Signposts.interval(.reloadRoundTrip) {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                pendingRequests[request.id] = continuation
                do {
                    try process.write(line)
                    ReloadTrace.finishRequest()
                } catch {
                    pendingRequests.removeValue(forKey: request.id)
                    continuation.resume(throwing: error)
                }
            }
        }
    }
```

`send(_:)` is only called by `restart(fullRestart:)` (hot reload and hot restart), so every `reloadRoundTrip` is a reload or restart.

- [ ] **Step 5: Instrument `SessionStore` (Plans 05 and 08)**

In `Sources/LaunchdotCore/Sessions/SessionStore.swift` (Plan 05 Task 6 version with Plan 08 Task 7's `Duration`-returning `reload`/`restart`), three edits.

Event pump, before:

```swift
        Task.detached(priority: .utility) {
            for await batch in batcher.batches {
                await Self.deliver(batch, to: session, sink: sink)
```

Event pump, after:

```swift
        Task.detached(priority: .utility) {
            for await batch in batcher.batches {
                let signpost = Signposts.begin(.logBatch)
                defer { Signposts.end(signpost) }
                await Self.deliver(batch, to: session, sink: sink)
```

The `defer` runs at the end of each loop iteration, after the log-file append that follows in the same body.

`reload`, before:

```swift
            return try await session.handle.hotReload()
```

`reload`, after:

```swift
            return try await ReloadTrace.trace { try await session.handle.hotReload() }
```

`restart`, before:

```swift
            return try await session.handle.hotRestart()
```

`restart`, after:

```swift
            return try await ReloadTrace.trace { try await session.handle.hotRestart() }
```

`ReloadTrace.trace` is generic over the operation's result, so both methods still return the `Duration` and keep `@discardableResult`.

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter SignpostInstrumentationTests`
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 7: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures (the session, log and control suites of Plans 01, 05 and 08 unchanged).

- [ ] **Step 8: Commit**

```bash
git add Sources/LaunchdotCore/Performance/ReloadTrace.swift Sources/LaunchdotCore/Flutter/FlutterRunHandle.swift Sources/LaunchdotCore/Sessions/SessionStore.swift Tests/LaunchdotCoreTests/SignpostInstrumentationTests.swift
git commit -m "feat(perf): signpost log batches and the reload request path"
```

---

### Task 4: Instrument environment capture, project scan and process scan (Plans 02 and 07)

Each method keeps its name, signature and body; the edit adds a begin/`defer` end pair as its first two statements, so every return and throw path closes the interval.

**Files:**
- Modify: `Sources/LaunchdotCore/Environment/ShellEnvironmentCapture.swift` (Plan 02)
- Modify: `Sources/LaunchdotCore/Discovery/ProjectCatalog.swift` (Plan 02)
- Modify: `Sources/LaunchdotCore/Processes/ProcessScanner.swift` (Plan 07)
- Test: `Tests/LaunchdotCoreTests/ScanInstrumentationTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/ScanInstrumentationTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ScanInstrumentationTests: XCTestCase {
    func testEnvironmentCaptureIsRecorded() async {
        let before = Signposts.statistics(.environmentCapture)
        _ = try? await ShellEnvironmentCapture.capture(shell: "/bin/sh", timeout: .seconds(10))
        XCTAssertEqual(Signposts.statistics(.environmentCapture).subtracting(before).count, 1)
    }

    func testProjectScanIsRecorded() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchdot-scan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let catalog = ProjectCatalog(
            roots: [root],
            extraProjects: [],
            detectors: [],
            cacheURL: root.appendingPathComponent("cache.json"),
            scanDepth: 2
        )

        let before = Signposts.statistics(.projectScan)
        await catalog.scan()
        XCTAssertEqual(Signposts.statistics(.projectScan).subtracting(before).count, 1)
    }

    func testProcessScanIsRecordedOnceThroughTheContractOverload() {
        let before = Signposts.statistics(.processScan)
        _ = ProcessScanner().scan(includePorts: false)
        XCTAssertEqual(Signposts.statistics(.processScan).subtracting(before).count, 1)
    }

    func testProcessScanWithSessionRootsIsRecorded() {
        let before = Signposts.statistics(.processScan)
        _ = ProcessScanner().scan(includePorts: false, sessionRoots: [UUID(): getpid()])
        XCTAssertEqual(Signposts.statistics(.processScan).subtracting(before).count, 1)
    }
}
```

`ProcessScanner()` is Plan 07's no-argument initializer over the real libproc table. `scan(includePorts:)` delegates to `scan(includePorts:sessionRoots:)`, the overload `ProcessMonitor` calls, so instrumenting that one overload covers both entry points exactly once.

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ScanInstrumentationTests`
Expected: FAIL, `XCTAssertEqual failed: ("0") is not equal to ("1")` in all four tests.

- [ ] **Step 3: Instrument `ShellEnvironmentCapture.capture` (Plan 02)**

In `Sources/LaunchdotCore/Environment/ShellEnvironmentCapture.swift`, before:

```swift
    public static func capture(shell: String, timeout: Duration) async throws -> [String: String] {
        let collected = CapturedBytes()
```

After:

```swift
    public static func capture(shell: String, timeout: Duration) async throws -> [String: String] {
        let signpost = Signposts.begin(.environmentCapture)
        defer { Signposts.end(signpost) }
        let collected = CapturedBytes()
```

- [ ] **Step 4: Instrument `ProjectCatalog.scan` (Plan 02)**

In `Sources/LaunchdotCore/Discovery/ProjectCatalog.swift`, before:

```swift
    public func scan() async {
        let jobs = (roots + extraFolders).map { ScanJob(folder: $0, maxDepth: scanDepth) }
```

After:

```swift
    public func scan() async {
        let signpost = Signposts.begin(.projectScan)
        defer { Signposts.end(signpost) }
        let jobs = (roots + extraFolders).map { ScanJob(folder: $0, maxDepth: scanDepth) }
```

Full scans (first launch, Plan 04's `rebuildCatalog()`, Plan 10's Rescan) go through `scan()`; `add(folder:)` and the FSEvents-driven subtree updates are incremental and are not a project scan, so they stay unsignposted.

- [ ] **Step 5: Instrument `ProcessScanner.scan(includePorts:sessionRoots:)` (Plan 07)**

In `Sources/LaunchdotCore/Processes/ProcessScanner.swift`, before:

```swift
    public func scan(includePorts: Bool, sessionRoots: [UUID: Int32]) -> [ManagedProcess] {
        let records = ownRecords()
```

After:

```swift
    public func scan(includePorts: Bool, sessionRoots: [UUID: Int32]) -> [ManagedProcess] {
        let signpost = Signposts.begin(.processScan)
        defer { Signposts.end(signpost) }
        let records = ownRecords()
```

`scan(includePorts:)` stays as Plan 07 wrote it (`scan(includePorts: includePorts, sessionRoots: [:])`).

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter ScanInstrumentationTests`
Expected: `Executed 4 tests, with 0 failures`.

- [ ] **Step 7: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 8: Commit**

```bash
git add Sources/LaunchdotCore/Environment/ShellEnvironmentCapture.swift Sources/LaunchdotCore/Discovery/ProjectCatalog.swift Sources/LaunchdotCore/Processes/ProcessScanner.swift Tests/LaunchdotCoreTests/ScanInstrumentationTests.swift
git commit -m "feat(perf): signpost environment capture, project scan and process scan"
```

---

### Task 5: Instrument launch and hover in the app target (Plan 04)

`LaunchdotUI` has no UI automation (spec §12), so this task is verified through the unified log, not a test; the token logic is unit-tested in Core.

**Files:**
- Create: `Sources/LaunchdotCore/Performance/LaunchTrace.swift`
- Create: `Sources/App/PerformanceBootstrap.swift`
- Modify: `Sources/LaunchdotUI/DotPanelController.swift` (Plan 04 Task 15)
- Modify: `Sources/App/AppDelegate.swift` (Plan 04 Task 16)
- Test: `Tests/LaunchdotCoreTests/LaunchTraceTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/LaunchTraceTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class LaunchTraceTests: XCTestCase {
    func testFinishEndsTheIntervalBeganEarlierExactlyOnce() {
        let before = Signposts.statistics(.launch)
        LaunchTrace.begin()
        LaunchTrace.finish()
        LaunchTrace.finish()
        XCTAssertEqual(Signposts.statistics(.launch).subtracting(before).count, 1)
    }

    func testFinishWithoutBeginRecordsNothing() {
        let before = Signposts.statistics(.launch)
        LaunchTrace.finish()
        XCTAssertEqual(Signposts.statistics(.launch).subtracting(before).count, 0)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter LaunchTraceTests`
Expected: build failure, `cannot find 'LaunchTrace' in scope`.

- [ ] **Step 3: Implement LaunchTrace**

`Sources/LaunchdotCore/Performance/LaunchTrace.swift`:

```swift
import os

public enum LaunchTrace {
    private static let pending = OSAllocatedUnfairLock<SignpostToken?>(initialState: nil)

    public static func begin() {
        pending.withLock { $0 = Signposts.begin(.launch) }
    }

    public static func finish() {
        pending.withLock { token in
            guard let started = token else { return }
            Signposts.end(started)
            token = nil
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter LaunchTraceTests`
Expected: `Executed 2 tests, with 0 failures`.

- [ ] **Step 5: Write the app-side bootstrap**

`Sources/App/PerformanceBootstrap.swift`:

```swift
import LaunchdotCore

@MainActor
enum PerformanceBootstrap {
    private static var reporter: TelemetryReporter?

    static func beginLaunch() {
        LaunchTrace.begin()
    }

    static func installTelemetry() {
        reporter = TelemetryReporter.fromEnvironment()
        reporter?.start()
    }
}
```

- [ ] **Step 6: Wire the bootstrap into the app delegate**

In `Sources/App/AppDelegate.swift` (Plan 04's composition root as Plans 05, 07, 06, 08 and 10 leave it; none of them touches these lines), add `applicationWillFinishLaunching(_:)` and make telemetry the first statement of `applicationDidFinishLaunching(_:)`.

Before:

```swift
    func applicationDidFinishLaunching(_ notification: Notification) {
        FontRegistry.registerBundled()
```

After:

```swift
    func applicationWillFinishLaunching(_ notification: Notification) {
        PerformanceBootstrap.beginLaunch()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        PerformanceBootstrap.installTelemetry()
        FontRegistry.registerBundled()
```

`installTelemetry()` does nothing unless `LAUNCHDOT_TELEMETRY_FILE` is set, so regular users pay no cost. The `launch` interval starts before the delegate builds anything, so it covers the whole composition root.

- [ ] **Step 7: Instrument `DotPanelController.show()` (launch end)**

In `Sources/LaunchdotUI/DotPanelController.swift`, imports, before:

```swift
import AppKit
import Observation

@MainActor
public final class DotPanelController {
```

After:

```swift
import AppKit
import LaunchdotCore
import Observation
import QuartzCore

@MainActor
public final class DotPanelController {
```

`show()`, before:

```swift
    public func show() {
        guard !hasShown else {
            panel.orderFrontRegardless()
            return
        }
```

After:

```swift
    public func show() {
        CATransaction.begin()
        CATransaction.setCompletionBlock { LaunchTrace.finish() }
        defer { CATransaction.commit() }
        guard !hasShown else {
            panel.orderFrontRegardless()
            return
        }
```

The rest of `show()` is unchanged. The `defer` commits the transaction on both paths, including the early `guard` return. The interval ends when the transaction that orders the panel front has committed, that is, when the first frame with the dot is handed to the render server. `LaunchTrace.finish()` is a no-op after the first call, so later `show()` calls (Plan 10's `ChromeAssembly` re-showing a hidden dot, display changes) record nothing. With the dot turned off in Plan 10's settings the app never calls `show()` at launch, and no `launch` interval is recorded for that run.

- [ ] **Step 8: Instrument hover to pill in `DotPanelController.presentationDidChange()`**

Hover reaches the pill through `model.handle(.pointerEntered)` and the observation in `trackPresentation()`, which calls `presentationDidChange()`; `setPresentation(_:)` is not on that path and stays unchanged (deviation 9).

Before:

```swift
    private func presentationDidChange() {
        let new = model.presentation
        guard new != appliedPresentation else { return }
        let old = appliedPresentation
        appliedPresentation = new
```

After:

```swift
    private func presentationDidChange() {
        let new = model.presentation
        guard new != appliedPresentation else { return }
        let old = appliedPresentation
        let hoverTrace = old == .rest && new == .pill ? Signposts.begin(.hoverToPill) : nil
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            if let hoverTrace {
                Signposts.end(hoverTrace)
            }
        }
        defer { CATransaction.commit() }
        appliedPresentation = new
```

The rest of the method is unchanged. The rest → pill transition is an expansion, so `placeFrame()` sets the pill frame inside this transaction; the completion block fires after the Core Animation work added inside it finishes, so the interval covers the frame change plus the layer animation (budget 150 ms). The SwiftUI content transition is not tracked by the transaction; Animation Hitches in `Tools/profile.sh` (Task 11) covers it.

- [ ] **Step 9: Build and verify in the unified log**

Run:

```bash
xcodegen generate
xcodebuild -scheme Launchdot -destination 'platform=macOS' -configuration Release -derivedDataPath build/derived CODE_SIGNING_ALLOWED=NO build
```

Expected: `** BUILD SUCCEEDED **`.

In one terminal start the stream, in another launch the app and hover the dot once:

```bash
log stream --signpost --predicate 'subsystem == "com.samuelbrandani.launchdot"'
open build/derived/Build/Products/Release/Launchdot.app
```

Expected: begin/end signpost lines for `launch` right after launch and for `hoverToPill` on hover, both under category `Performance`.

- [ ] **Step 10: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 11: Commit**

```bash
git add Sources/LaunchdotCore/Performance/LaunchTrace.swift Sources/App/PerformanceBootstrap.swift Sources/App/AppDelegate.swift Sources/LaunchdotUI/DotPanelController.swift Tests/LaunchdotCoreTests/LaunchTraceTests.swift
git commit -m "feat(perf): signpost launch to dot visible and hover to pill"
```

---

### Task 6: Typed budgets, measurement helpers and the budgets file

The performance tests do not use `XCTest.measure` baselines. Each test measures a median of N runs itself, computes a throughput or latency, and asks `PerfGate` whether it is worse than the budget by more than the tolerance in `Tools/perf-budgets.json`.

**Files:**
- Create: `Tools/perf-budgets.json`
- Create: `Tests/LaunchdotCoreTests/Performance/Support/PerfBudgets.swift`
- Create: `Tests/LaunchdotCoreTests/Performance/Support/PerfGate.swift`
- Create: `Tests/LaunchdotCoreTests/Performance/Support/PerfMeasure.swift`
- Test: `Tests/LaunchdotCoreTests/Performance/PerfBudgetsTests.swift`

- [ ] **Step 1: Write the budgets file**

`Tools/perf-budgets.json`:

```json
{
  "tolerance": 0.2,
  "metrics": [
    { "id": "logIngestionLinesPerSecond", "direction": "higherIsBetter", "value": 50000, "unit": "lines/s" },
    { "id": "logIngestionEndToEndLinesPerSecond", "direction": "higherIsBetter", "value": 50000, "unit": "lines/s" },
    { "id": "machineParseEventsPerSecond", "direction": "higherIsBetter", "value": 20000, "unit": "events/s" },
    { "id": "ringBufferAppendsPerSecond", "direction": "higherIsBetter", "value": 5000000, "unit": "appends/s" },
    { "id": "ringBufferSnapshotMicroseconds", "direction": "lowerIsBetter", "value": 200, "unit": "us" },
    { "id": "processScanMilliseconds", "direction": "lowerIsBetter", "value": 10, "unit": "ms" },
    { "id": "projectScanMilliseconds", "direction": "lowerIsBetter", "value": 1000, "unit": "ms" },
    { "id": "signpostOverheadMicroseconds", "direction": "lowerIsBetter", "value": 5, "unit": "us" },
    { "id": "reloadRequestMilliseconds", "direction": "lowerIsBetter", "value": 5, "unit": "ms" },
    { "id": "launchToDotVisibleMilliseconds", "direction": "lowerIsBetter", "value": 300, "unit": "ms" },
    { "id": "idleFootprintMegabytes", "direction": "lowerIsBetter", "value": 60, "unit": "MB" },
    { "id": "idleResidentGrowthKilobytes", "direction": "lowerIsBetter", "value": 2048, "unit": "KB" },
    { "id": "idleCpuMillisecondsPerMinute", "direction": "lowerIsBetter", "value": 20, "unit": "ms/min" },
    { "id": "idleWakeupsPerMinute", "direction": "lowerIsBetter", "value": 6, "unit": "wakeups/min" },
    { "id": "idleBackgroundIntervals", "direction": "lowerIsBetter", "value": 0, "unit": "intervals" }
  ]
}
```

Values taken from the spec: `logIngestionLinesPerSecond` and `logIngestionEndToEndLinesPerSecond` (50,000 lines/s, §11.1), `reloadRequestMilliseconds` (5 ms), `launchToDotVisibleMilliseconds` (300 ms cold), `idleFootprintMegabytes` (60 MB), `idleCpuMillisecondsPerMinute` (0.0% rounded: 20 ms/min is 0.03%). The rest are engineering budgets chosen with generous headroom over the expected cost; Task 12 records measured values from CI so they can be tightened. A budget is a target: the gate fails only when the measurement is worse than the target by more than the tolerance (20%, §11.1).

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/Performance/PerfBudgetsTests.swift`:

```swift
import XCTest

final class PerfBudgetsTests: XCTestCase {
    private let budgets = PerfBudgets(
        tolerance: 0.2,
        metrics: [
            PerfBudget(id: .logIngestionLinesPerSecond, direction: .higherIsBetter, value: 100, unit: "lines/s"),
            PerfBudget(id: .processScanMilliseconds, direction: .lowerIsBetter, value: 100, unit: "ms")
        ]
    )

    func testHigherIsBetterPassesWithinTolerance() throws {
        XCTAssertTrue(try budgets.verdict(.logIngestionLinesPerSecond, measured: 85).passed)
        XCTAssertTrue(try budgets.verdict(.logIngestionLinesPerSecond, measured: 250).passed)
    }

    func testHigherIsBetterFailsBeyondTolerance() throws {
        let verdict = try budgets.verdict(.logIngestionLinesPerSecond, measured: 75)
        XCTAssertFalse(verdict.passed)
        XCTAssertEqual(verdict.limit, 80, accuracy: 0.0001)
    }

    func testLowerIsBetterPassesWithinTolerance() throws {
        XCTAssertTrue(try budgets.verdict(.processScanMilliseconds, measured: 115).passed)
        XCTAssertTrue(try budgets.verdict(.processScanMilliseconds, measured: 3).passed)
    }

    func testLowerIsBetterFailsBeyondTolerance() throws {
        let verdict = try budgets.verdict(.processScanMilliseconds, measured: 125)
        XCTAssertFalse(verdict.passed)
        XCTAssertEqual(verdict.limit, 120, accuracy: 0.0001)
    }

    func testZeroBudgetAllowsOnlyZero() throws {
        let strict = PerfBudgets(
            tolerance: 0.2,
            metrics: [PerfBudget(id: .idleBackgroundIntervals, direction: .lowerIsBetter, value: 0, unit: "intervals")]
        )
        XCTAssertTrue(try strict.verdict(.idleBackgroundIntervals, measured: 0).passed)
        XCTAssertFalse(try strict.verdict(.idleBackgroundIntervals, measured: 1).passed)
    }

    func testMissingBudgetThrows() {
        XCTAssertThrowsError(try budgets.verdict(.projectScanMilliseconds, measured: 1)) { error in
            XCTAssertEqual(error as? PerfBudgetError, .missingBudget(.projectScanMilliseconds))
        }
    }

    func testShippedBudgetsCoverEveryMetric() throws {
        let shipped = try PerfBudgets.load()
        XCTAssertEqual(shipped.tolerance, 0.2, accuracy: 0.0001)
        for metric in PerfMetricID.allCases {
            XCTAssertNoThrow(try shipped.budget(for: metric), "missing budget for \(metric.rawValue)")
        }
        XCTAssertEqual(shipped.metrics.count, PerfMetricID.allCases.count)
    }

    func testUnknownMetricIsRejected() {
        let json = #"{"tolerance":0.2,"metrics":[{"id":"bogus","direction":"lowerIsBetter","value":1,"unit":"ms"}]}"#
        XCTAssertThrowsError(try JSONDecoder().decode(PerfBudgets.self, from: Data(json.utf8)))
    }

    func testMedianOfOddAndEvenCounts() {
        XCTAssertEqual(PerfMeasure.median([5, 1, 3]), 3)
        XCTAssertEqual(PerfMeasure.median([4, 1, 3, 2]), 2.5)
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter PerfBudgetsTests`
Expected: build failure, `cannot find 'PerfBudgets' in scope`.

- [ ] **Step 4: Implement the typed budgets**

`Tests/LaunchdotCoreTests/Performance/Support/PerfBudgets.swift`:

```swift
import Foundation

enum PerfMetricID: String, Codable, CaseIterable {
    case logIngestionLinesPerSecond
    case logIngestionEndToEndLinesPerSecond
    case machineParseEventsPerSecond
    case ringBufferAppendsPerSecond
    case ringBufferSnapshotMicroseconds
    case processScanMilliseconds
    case projectScanMilliseconds
    case signpostOverheadMicroseconds
    case reloadRequestMilliseconds
    case launchToDotVisibleMilliseconds
    case idleFootprintMegabytes
    case idleResidentGrowthKilobytes
    case idleCpuMillisecondsPerMinute
    case idleWakeupsPerMinute
    case idleBackgroundIntervals
}

enum PerfDirection: String, Codable {
    case higherIsBetter
    case lowerIsBetter
}

struct PerfBudget: Decodable, Equatable {
    let id: PerfMetricID
    let direction: PerfDirection
    let value: Double
    let unit: String
}

enum PerfBudgetError: Error, Equatable {
    case missingBudget(PerfMetricID)
}

struct PerfVerdict: Encodable, Equatable {
    let metric: PerfMetricID
    let measured: Double
    let budget: Double
    let limit: Double
    let unit: String
    let passed: Bool

    var summary: String {
        let status = passed ? "PASS" : "FAIL"
        return "[perf] \(metric.rawValue) measured=\(Self.format(measured)) \(unit) budget=\(Self.format(budget)) limit=\(Self.format(limit)) \(status)"
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}

struct PerfBudgets: Decodable {
    let tolerance: Double
    let metrics: [PerfBudget]

    func budget(for id: PerfMetricID) throws -> PerfBudget {
        guard let found = metrics.first(where: { $0.id == id }) else {
            throw PerfBudgetError.missingBudget(id)
        }
        return found
    }

    func verdict(_ id: PerfMetricID, measured: Double) throws -> PerfVerdict {
        let found = try budget(for: id)
        let limit: Double
        let passed: Bool
        switch found.direction {
        case .higherIsBetter:
            limit = found.value * (1 - tolerance)
            passed = measured >= limit
        case .lowerIsBetter:
            limit = found.value * (1 + tolerance)
            passed = measured <= limit
        }
        return PerfVerdict(metric: id, measured: measured, budget: found.value, limit: limit, unit: found.unit, passed: passed)
    }
}

extension PerfBudgets {
    static let environmentKey = "LAUNCHDOT_PERF_BUDGETS"
    private static let repositoryDepthFromSourceFile = 5
    private static let relativePath = "Tools/perf-budgets.json"

    static func url() -> URL {
        if let override = ProcessInfo.processInfo.environment[environmentKey] {
            return URL(fileURLWithPath: override)
        }
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<repositoryDepthFromSourceFile {
            root.deleteLastPathComponent()
        }
        return root.appendingPathComponent(relativePath)
    }

    static func load() throws -> PerfBudgets {
        try JSONDecoder().decode(PerfBudgets.self, from: Data(contentsOf: url()))
    }
}
```

`#filePath` is `<repo>/Tests/LaunchdotCoreTests/Performance/Support/PerfBudgets.swift`; five deletions reach `<repo>`.

- [ ] **Step 5: Implement the gate and the measurement helpers**

`Tests/LaunchdotCoreTests/Performance/Support/PerfMeasure.swift`:

```swift
import Foundation

extension Duration {
    var seconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

enum PerfMeasure {
    static func medianSeconds(warmup: Int = 1, iterations: Int, _ body: () throws -> Void) rethrows -> Double {
        for _ in 0..<warmup {
            try body()
        }
        var samples: [Double] = []
        for _ in 0..<iterations {
            let startedAt = ContinuousClock.now
            try body()
            samples.append(startedAt.duration(to: .now).seconds)
        }
        return median(samples)
    }

    static func median(_ values: [Double]) -> Double {
        precondition(!values.isEmpty)
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }
}
```

`Tests/LaunchdotCoreTests/Performance/Support/PerfGate.swift`:

```swift
import XCTest

enum PerfGate {
    static let reportKey = "LAUNCHDOT_PERF_REPORT"
    private static let recorded = LockedValue<[PerfVerdict]>([])

    static func requireOptimizedBuild() throws {
        #if DEBUG
        throw XCTSkip("Performance tests run in release: swift test -c release -Xswiftc -enable-testing --filter PerformanceTests")
        #endif
    }

    static func check(_ metric: PerfMetricID, measured: Double, file: StaticString = #filePath, line: UInt = #line) {
        do {
            let verdict = try PerfBudgets.load().verdict(metric, measured: measured)
            print(verdict.summary)
            record(verdict)
            if !verdict.passed {
                XCTFail(verdict.summary, file: file, line: line)
            }
        } catch {
            XCTFail("Budget lookup failed for \(metric.rawValue): \(error)", file: file, line: line)
        }
    }

    private static func record(_ verdict: PerfVerdict) {
        recorded.mutate { $0.append(verdict) }
        guard let path = ProcessInfo.processInfo.environment[reportKey] else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(recorded.value) else { return }
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
```

`LockedValue` comes from Plan 01's `Tests/LaunchdotCoreTests/Support/Eventually.swift`.

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter PerfBudgetsTests`
Expected: `Executed 9 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Tools/perf-budgets.json Tests/LaunchdotCoreTests/Performance
git commit -m "test(perf): add typed performance budgets and measurement gate"
```

---

### Task 7: Log ingestion performance (pipeline and end to end)

Two measurements, both against the 50,000 lines/s budget:
- **Pipeline:** 200,000 synthetic lines (90% plain text, 10% `app.log` protocol lines) cut into 16 KB chunks that split lines mid-way like a real pipe, pushed through the real `LineSplitter` + `MachineParser` + `RingBuffer`.
- **End to end:** a fake `flutter` script floods 200,000 lines through a real `ChildProcess` and `FlutterRunHandle`; the test counts the `.log` events. This also proves the child is drained and never blocks (spec §11.5).

**Files:**
- Create: `Tests/LaunchdotCoreTests/Performance/Support/PerfWorkload.swift`
- Create: `Tests/LaunchdotCoreTests/Performance/Support/SyntheticOutput.swift`
- Create: `Tests/LaunchdotCoreTests/Fixtures/fake-flutter-flood.sh`
- Test: `Tests/LaunchdotCoreTests/Performance/SyntheticOutputTests.swift`
- Test: `Tests/LaunchdotCoreTests/Performance/LogIngestionPerformanceTests.swift`

- [ ] **Step 1: Write the failing test for the generator and pipeline**

`Tests/LaunchdotCoreTests/Performance/SyntheticOutputTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class SyntheticOutputTests: XCTestCase {
    func testChunksSplitLinesAcrossBoundaries() {
        let chunks = SyntheticFlutterOutput.chunks(totalLines: 1_000, chunkBytes: 100)
        XCTAssertGreaterThan(chunks.count, 10)
        XCTAssertTrue(chunks.dropLast().allSatisfy { $0.count == 100 })
        let joined = chunks.reduce(into: Data()) { $0.append($1) }
        XCTAssertEqual(joined.last, 0x0A)
    }

    func testPipelineCountsEveryLineAndRetainsBoundedHistory() {
        let totalLines = PerfWorkload.historyCapacity * 2
        var pipeline = IngestionPipeline()
        for chunk in SyntheticFlutterOutput.chunks(totalLines: totalLines, chunkBytes: 333) {
            pipeline.consume(chunk)
        }
        pipeline.finish()
        XCTAssertEqual(pipeline.totalLines, totalLines)
        XCTAssertEqual(pipeline.protocolMessages, totalLines / SyntheticFlutterOutput.protocolLineInterval)
        XCTAssertEqual(pipeline.retainedLines, PerfWorkload.historyCapacity)
    }

    func testEveryCorpusLineIsProtocol() {
        for line in SyntheticMachineLines.corpus {
            XCTAssertNotNil(MachineParser.parse(line), line)
        }
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter SyntheticOutputTests`
Expected: build failure, `cannot find 'SyntheticFlutterOutput' in scope`.

- [ ] **Step 3: Implement the workload constants and the generator**

`Tests/LaunchdotCoreTests/Performance/Support/PerfWorkload.swift`:

```swift
enum PerfWorkload {
    static let logLines = 200_000
    static let historyCapacity = 5_000
    static let floodLinesKey = "FLOOD_LINES"
}
```

`Tests/LaunchdotCoreTests/Performance/Support/SyntheticOutput.swift`:

```swift
import Foundation
@testable import LaunchdotCore

enum SyntheticFlutterOutput {
    static let pipeChunkBytes = 16 * 1024
    static let protocolLineInterval = 10

    static func chunks(totalLines: Int, chunkBytes: Int = pipeChunkBytes) -> [Data] {
        var text = String()
        text.reserveCapacity(totalLines * 96)
        for index in 0..<totalLines {
            text += line(at: index)
            text += "\n"
        }
        let bytes = Array(text.utf8)
        var chunks: [Data] = []
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + chunkBytes, bytes.count)
            chunks.append(Data(bytes[offset..<end]))
            offset = end
        }
        return chunks
    }

    static func line(at index: Int) -> String {
        if index % protocolLineInterval == 0 {
            return #"[{"event":"app.log","params":{"appId":"app-1","log":"flutter: structured line \#(index)","error":false}}]"#
        }
        return "flutter: plain log line \(index) with some typical payload to give it a realistic width"
    }
}

enum SyntheticMachineLines {
    static let corpus: [String] = [
        #"[{"event":"app.start","params":{"appId":"a1","deviceId":"d","directory":"/x","supportsRestart":true}}]"#,
        #"[{"event":"app.progress","params":{"appId":"a1","id":"1","progressId":null,"message":"Running Gradle task 'assembleDevDebug'...","finished":false}}]"#,
        #"[{"event":"app.started","params":{"appId":"a1"}}]"#,
        #"[{"event":"app.log","params":{"appId":"a1","log":"flutter: hello","error":true}}]"#,
        #"[{"event":"daemon.logMessage","params":{"level":"error","message":"Gradle build failed"}}]"#,
        #"[{"event":"app.stop","params":{"appId":"a1","error":"Device disconnected"}}]"#,
        #"[{"id":3,"result":{"code":0,"message":""}}]"#,
        #"[{"event":"daemon.connected","params":{"version":"0.6.1","pid":1}}]"#
    ]
}

struct IngestionPipeline {
    private var splitter = LineSplitter()
    private var history = RingBuffer<String>(capacity: PerfWorkload.historyCapacity)
    private(set) var totalLines = 0
    private(set) var protocolMessages = 0

    var retainedLines: Int { history.count }

    mutating func consume(_ chunk: Data) {
        for line in splitter.append(chunk) {
            handle(line)
        }
    }

    mutating func finish() {
        for line in splitter.flush() {
            handle(line)
        }
    }

    private mutating func handle(_ line: String) {
        totalLines += 1
        if MachineParser.parse(line) != nil {
            protocolMessages += 1
        }
        history.append(line)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter SyntheticOutputTests`
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Write the flood fixture**

`Tests/LaunchdotCoreTests/Fixtures/fake-flutter-flood.sh` (invoked as `/bin/bash fake-flutter-flood.sh run --machine -d <device>`; `FLOOD_LINES` sets the line count):

```bash
#!/bin/bash
device="$4"
total="${FLOOD_LINES:-200000}"
echo '[{"event":"app.start","params":{"appId":"app-1","deviceId":"'"${device}"'","directory":"/tmp/demo","supportsRestart":true}}]'
awk -v total="$total" 'BEGIN {
  for (i = 0; i < total; i++) {
    if (i % 10 == 0) {
      printf "[{\"event\":\"app.log\",\"params\":{\"appId\":\"app-1\",\"log\":\"flutter: structured line %d\",\"error\":false}}]\n", i
    } else {
      printf "flutter: plain log line %d with some typical payload to give it a realistic width\n", i
    }
  }
}'
echo '[{"event":"app.started","params":{"appId":"app-1"}}]'
exit 0
```

- [ ] **Step 6: Write the performance test**

`Tests/LaunchdotCoreTests/Performance/LogIngestionPerformanceTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class LogIngestionPerformanceTests: XCTestCase {
    func testPipelineThroughputStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let chunks = SyntheticFlutterOutput.chunks(totalLines: PerfWorkload.logLines)
        var totalLines = 0
        var retainedLines = 0
        let seconds = PerfMeasure.medianSeconds(warmup: 1, iterations: 5) {
            var pipeline = IngestionPipeline()
            for chunk in chunks {
                pipeline.consume(chunk)
            }
            pipeline.finish()
            totalLines = pipeline.totalLines
            retainedLines = pipeline.retainedLines
        }
        XCTAssertEqual(totalLines, PerfWorkload.logLines)
        XCTAssertEqual(retainedLines, PerfWorkload.historyCapacity)
        PerfGate.check(.logIngestionLinesPerSecond, measured: Double(PerfWorkload.logLines) / seconds)
    }

    func testEndToEndThroughputThroughFlutterRunHandleStaysWithinBudget() async throws {
        try PerfGate.requireOptimizedBuild()
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter-flood", withExtension: "sh", subdirectory: "Fixtures"))
        let environment = ProcessInfo.processInfo.environment.merging(
            [PerfWorkload.floodLinesKey: String(PerfWorkload.logLines)]
        ) { _, new in new }
        let provider = FlutterProvider(environment: environment, invocation: ["/bin/bash", script.path])
        let project = Project(name: "flood", root: FileManager.default.temporaryDirectory)
        let device = Device(id: "flood-device", name: "Flood", platform: .ios, kind: .simulator)

        var samples: [Double] = []
        for iteration in 0..<4 {
            let startedAt = ContinuousClock.now
            let handle = try await provider.run(project: project, target: Target(name: "default"), device: device)
            var logged = 0
            for await event in handle.events {
                if case .log = event {
                    logged += 1
                }
            }
            let elapsed = startedAt.duration(to: .now).seconds
            XCTAssertEqual(logged, PerfWorkload.logLines)
            if iteration > 0 {
                samples.append(elapsed)
            }
        }
        PerfGate.check(.logIngestionEndToEndLinesPerSecond, measured: Double(PerfWorkload.logLines) / PerfMeasure.median(samples))
    }
}
```

The first iteration is a warm-up (script, file cache) and is not sampled.

- [ ] **Step 7: Run in debug to verify the gate skips**

Run: `swift test --filter LogIngestionPerformanceTests`
Expected: `Executed 2 tests, with 2 tests skipped and 0 failures`.

- [ ] **Step 8: Run in release to verify the budgets**

Run: `swift test -c release -Xswiftc -enable-testing --filter LogIngestionPerformanceTests`
Expected: two lines `[perf] logIngestion… PASS` and `Executed 2 tests, with 0 failures`.

- [ ] **Step 9: Commit**

```bash
git add Tests/LaunchdotCoreTests
git commit -m "test(perf): measure log ingestion throughput against the 50k lines/s budget"
```

---

### Task 8: JSON parsing, ring buffer, signpost overhead and reload latency

**Files:**
- Test: `Tests/LaunchdotCoreTests/Performance/MachineParsePerformanceTests.swift`
- Test: `Tests/LaunchdotCoreTests/Performance/RingBufferPerformanceTests.swift`
- Test: `Tests/LaunchdotCoreTests/Performance/SignpostOverheadPerformanceTests.swift`
- Test: `Tests/LaunchdotCoreTests/Performance/ReloadLatencyPerformanceTests.swift`

- [ ] **Step 1: Write the JSON parsing test**

`Tests/LaunchdotCoreTests/Performance/MachineParsePerformanceTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class MachineParsePerformanceTests: XCTestCase {
    func testParseThroughputStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let corpus = SyntheticMachineLines.corpus
        let parsesPerRun = 50_000
        var parsed = 0
        let seconds = PerfMeasure.medianSeconds(warmup: 1, iterations: 5) {
            parsed = 0
            for index in 0..<parsesPerRun where MachineParser.parse(corpus[index % corpus.count]) != nil {
                parsed += 1
            }
        }
        XCTAssertEqual(parsed, parsesPerRun)
        PerfGate.check(.machineParseEventsPerSecond, measured: Double(parsesPerRun) / seconds)
    }
}
```

- [ ] **Step 2: Write the ring buffer tests**

`Tests/LaunchdotCoreTests/Performance/RingBufferPerformanceTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class RingBufferPerformanceTests: XCTestCase {
    private let lines = (0..<1_000).map { "flutter: line \($0)" }

    func testAppendThroughputStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let appendsPerRun = 2_000_000
        var buffer = RingBuffer<String>(capacity: PerfWorkload.historyCapacity)
        let seconds = PerfMeasure.medianSeconds(warmup: 1, iterations: 5) {
            for index in 0..<appendsPerRun {
                buffer.append(lines[index % lines.count])
            }
        }
        XCTAssertEqual(buffer.count, PerfWorkload.historyCapacity)
        PerfGate.check(.ringBufferAppendsPerSecond, measured: Double(appendsPerRun) / seconds)
    }

    func testPanelSnapshotLatencyStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let panelLines = 500
        var buffer = RingBuffer<String>(capacity: PerfWorkload.historyCapacity)
        buffer.append(contentsOf: (0..<(PerfWorkload.historyCapacity + PerfWorkload.historyCapacity / 2)).map { "line \($0)" })
        var snapshotSize = 0
        let seconds = PerfMeasure.medianSeconds(warmup: 5, iterations: 50) {
            snapshotSize = buffer.suffix(panelLines).count
        }
        XCTAssertEqual(snapshotSize, panelLines)
        PerfGate.check(.ringBufferSnapshotMicroseconds, measured: seconds * 1_000_000)
    }
}
```

- [ ] **Step 3: Write the signpost overhead test**

`Tests/LaunchdotCoreTests/Performance/SignpostOverheadPerformanceTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class SignpostOverheadPerformanceTests: XCTestCase {
    func testIntervalOverheadStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let intervalsPerRun = 200_000
        let seconds = PerfMeasure.medianSeconds(warmup: 1, iterations: 5) {
            for _ in 0..<intervalsPerRun {
                Signposts.intervalSync(.logBatch) {}
            }
        }
        PerfGate.check(.signpostOverheadMicroseconds, measured: seconds * 1_000_000 / Double(intervalsPerRun))
    }
}
```

- [ ] **Step 4: Write the reload latency test**

`Tests/LaunchdotCoreTests/Performance/ReloadLatencyPerformanceTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
final class ReloadLatencyPerformanceTests: XCTestCase {
    func testClickToRequestWrittenStaysWithinBudget() async throws {
        try PerfGate.requireOptimizedBuild()
        let script = try XCTUnwrap(Bundle.module.url(forResource: "fake-flutter", withExtension: "sh", subdirectory: "Fixtures"))
        let provider = FlutterProvider(environment: ProcessInfo.processInfo.environment, invocation: ["/bin/bash", script.path])
        let project = Project(name: "demo", root: FileManager.default.temporaryDirectory)
        let device = Device(id: "sim-1", name: "iPhone 17", platform: .ios, kind: .simulator)
        let store = SessionStore()
        let session = try await store.start(project: project, target: Target(name: "default"), device: device, provider: provider)
        try await eventually { await MainActor.run { session.status == .running } }

        let reloads = 20
        let before = Signposts.statistics(.reloadRequest)
        for _ in 0..<reloads {
            try await store.reload(session)
        }
        let delta = Signposts.statistics(.reloadRequest).subtracting(before)
        XCTAssertEqual(delta.count, reloads)
        PerfGate.check(.reloadRequestMilliseconds, measured: delta.meanNanoseconds / 1_000_000)

        await store.stop(session)
    }
}
```

The measured interval is the mean of `reloadRequest` (from `SessionStore.reload` to the write returning), which is the spec's "click to reload request written to stdin" without the Flutter tool's own response time.

- [ ] **Step 5: Run in debug to verify the gate skips**

Run: `swift test --filter 'LogIngestionPerformanceTests|MachineParsePerformanceTests|RingBufferPerformanceTests|SignpostOverheadPerformanceTests|ReloadLatencyPerformanceTests'`
Expected: `Executed 7 tests, with 7 tests skipped and 0 failures` (the two log ingestion tests from Task 7 plus the five here). The class list is explicit because a bare `--filter PerformanceTests` also matches Plan 07's `ProcessScannerPerformanceTests`, which does not skip in debug.

- [ ] **Step 6: Run in release to verify the budgets**

Run: `swift test -c release -Xswiftc -enable-testing --filter 'MachineParsePerformanceTests|RingBufferPerformanceTests|SignpostOverheadPerformanceTests|ReloadLatencyPerformanceTests'`
Expected: five `[perf] … PASS` lines and `Executed 5 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Tests/LaunchdotCoreTests/Performance
git commit -m "test(perf): measure event parsing, ring buffer, signpost overhead and reload request latency"
```

---

### Task 9: Process scan and project scan performance (Plans 02 and 07)

Uses Plan 07's `ProcessScanner()` (no-argument initializer over the real libproc table) and Plan 02's `ProjectCatalog`, `ProjectDetector` and `DetectedProject` as declared. This plan's `ProcessScanPerformanceTests` (median of 30 full scans against `processScanMilliseconds`, release only) complements Plan 07's `ProcessScannerPerformanceTests` (average of 50 scans against `LAUNCHDOT_SCAN_BUDGET_MS`, every configuration); Task 12 sets that variable in CI.

The project scan runs over a generated tree of **10,000 folders**: 100 group folders, each with 100 child folders, 50 of which contain a marker file. A stub `ProjectDetector` keyed on that marker file keeps the test independent of Plan 02's Flutter detection rules, so it measures the catalog's traversal, filtering, diffing and caching cost.

**Files:**
- Create: `Tests/LaunchdotCoreTests/Performance/Support/GeneratedProjectTree.swift`
- Test: `Tests/LaunchdotCoreTests/Performance/ProcessScanPerformanceTests.swift`
- Test: `Tests/LaunchdotCoreTests/Performance/ProjectScanPerformanceTests.swift`

- [ ] **Step 1: Write the tree generator and stub detector**

`Tests/LaunchdotCoreTests/Performance/Support/GeneratedProjectTree.swift`:

```swift
import Foundation
@testable import LaunchdotCore

enum GeneratedProjectTree {
    static let groupCount = 100
    static let foldersPerGroup = 100
    static let projectInterval = 200
    static let markerFileName = "marker.yaml"

    static var folderCount: Int { groupCount * foldersPerGroup }
    static var projectCount: Int { folderCount / projectInterval }

    static func make(at root: URL) throws {
        let fileManager = FileManager.default
        for group in 0..<groupCount {
            let groupURL = root.appendingPathComponent("group-\(group)", isDirectory: true)
            for folder in 0..<foldersPerGroup {
                let folderURL = groupURL.appendingPathComponent("folder-\(folder)", isDirectory: true)
                try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
                if (group * foldersPerGroup + folder) % projectInterval == 0 {
                    try Data("name: generated\n".utf8).write(to: folderURL.appendingPathComponent(markerFileName))
                }
            }
        }
    }
}

struct MarkerFileDetector: ProjectDetector {
    func detect(at root: URL) async -> DetectedProject? {
        let marker = root.appendingPathComponent(GeneratedProjectTree.markerFileName)
        guard FileManager.default.fileExists(atPath: marker.path) else { return nil }
        let project = Project(name: root.lastPathComponent, root: root)
        return DetectedProject(project: project, targets: [Target(name: "default")], source: .detected)
    }
}
```

- [ ] **Step 2: Write the process scan test**

`Tests/LaunchdotCoreTests/Performance/ProcessScanPerformanceTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ProcessScanPerformanceTests: XCTestCase {
    func testFullScanStaysWithinBudget() throws {
        try PerfGate.requireOptimizedBuild()
        let scanner = ProcessScanner()
        let seconds = PerfMeasure.medianSeconds(warmup: 3, iterations: 30) {
            _ = scanner.scan(includePorts: false)
        }
        PerfGate.check(.processScanMilliseconds, measured: seconds * 1_000)
    }
}
```

- [ ] **Step 3: Write the project scan test**

`Tests/LaunchdotCoreTests/Performance/ProjectScanPerformanceTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ProjectScanPerformanceTests: XCTestCase {
    func testScanOfTenThousandFoldersStaysWithinBudget() async throws {
        try PerfGate.requireOptimizedBuild()
        let scratch = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("launchdot-perf-\(UUID().uuidString)", isDirectory: true)
        let root = scratch.appendingPathComponent("tree", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        try GeneratedProjectTree.make(at: root)

        var samples: [Double] = []
        for iteration in 0..<4 {
            let catalog = ProjectCatalog(
                roots: [root],
                extraProjects: [],
                detectors: [MarkerFileDetector()],
                cacheURL: scratch.appendingPathComponent("cache-\(iteration).json"),
                scanDepth: 4
            )
            let startedAt = ContinuousClock.now
            await catalog.scan()
            let elapsed = startedAt.duration(to: .now).seconds
            let found = await catalog.entries.count
            XCTAssertEqual(found, GeneratedProjectTree.projectCount)
            if iteration > 0 {
                samples.append(elapsed)
            }
        }
        PerfGate.check(.projectScanMilliseconds, measured: PerfMeasure.median(samples) * 1_000)
    }
}
```

- [ ] **Step 4: Run in debug to verify the gate skips**

Run: `swift test --filter 'ProcessScanPerformanceTests|ProjectScanPerformanceTests'`
Expected: `Executed 2 tests, with 2 tests skipped and 0 failures`.

- [ ] **Step 5: Run in release to verify the budgets**

Run: `swift test -c release -Xswiftc -enable-testing --filter 'ProcessScanPerformanceTests|ProjectScanPerformanceTests'`
Expected: `[perf] processScanMilliseconds … PASS`, `[perf] projectScanMilliseconds … PASS`, `Executed 2 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Tests/LaunchdotCoreTests/Performance
git commit -m "test(perf): measure process scan and a 10,000-folder project scan"
```

---

### Task 10: Idle soak script and report evaluation

The script launches the built app with no sessions, lets it settle, takes calibration snapshots, samples `ps` while idle, and writes a JSON report. A Swift test judges the report against the typed budgets, so the pass/fail logic is unit-tested and shares `PerfGate` with the other budgets.

Measurement layout:

```
launch ── settle ── S0 ── 2 s ── S1 ── idle window (samples every 10 s) ── S2
                    afterSettle   afterCalibration                         afterIdle
```

- Request overhead = `S1.wakeups - S0.wakeups` (one snapshot request plus 2 idle seconds).
- Idle wakeups = `(S2.wakeups - S1.wakeups) - overhead`, per minute of idle window, floored at zero.
- Background intervals = sum over `logBatch`, `processScan`, `projectScan`, `environmentCapture` of `S2.count - S0.count`.
- Launch time = `afterIdle` statistics of `launch` (must have exactly one interval).
- Footprint = largest `phys_footprint` of the three snapshots.
- RSS growth and CPU per minute from the `ps` samples (first versus last sample).

**Files:**
- Create: `Tests/LaunchdotCoreTests/Performance/Support/IdleSoakReport.swift`
- Create: `Tools/idle-soak.sh`
- Test: `Tests/LaunchdotCoreTests/Performance/IdleSoakEvaluatorTests.swift`
- Test: `Tests/LaunchdotCoreTests/Performance/IdleSoakReportTests.swift`

- [ ] **Step 1: Write the failing evaluator test**

`Tests/LaunchdotCoreTests/Performance/IdleSoakEvaluatorTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class IdleSoakEvaluatorTests: XCTestCase {
    private func snapshot(
        footprintMegabytes: UInt64 = 40,
        wakeups: UInt64,
        launchCount: Int = 1,
        logBatches: Int = 0
    ) -> TelemetrySnapshot {
        let intervals = SignpostName.allCases.map { name -> IntervalEntry in
            switch name {
            case .launch:
                return IntervalEntry(name: name, statistics: IntervalStatistics(count: launchCount, totalNanoseconds: 180_000_000, maxNanoseconds: 180_000_000))
            case .logBatch:
                return IntervalEntry(name: name, statistics: IntervalStatistics(count: logBatches, totalNanoseconds: 0, maxNanoseconds: 0))
            default:
                return IntervalEntry(name: name, statistics: .empty)
            }
        }
        return TelemetrySnapshot(
            footprintBytes: footprintMegabytes * 1_048_576,
            cpuMicroseconds: 0,
            interruptWakeups: wakeups,
            platformIdleWakeups: 0,
            intervals: intervals
        )
    }

    private func report(
        afterIdle: TelemetrySnapshot,
        samples: [IdleSoakSample]? = nil
    ) -> IdleSoakReport {
        IdleSoakReport(
            settleSeconds: 30,
            durationSeconds: 120,
            afterSettle: snapshot(wakeups: 100),
            afterCalibration: snapshot(wakeups: 103),
            afterIdle: afterIdle,
            samples: samples ?? [
                IdleSoakSample(elapsedSeconds: 0, residentKilobytes: 50_000, cpuMilliseconds: 1_000),
                IdleSoakSample(elapsedSeconds: 90, residentKilobytes: 50_100, cpuMilliseconds: 1_010)
            ]
        )
    }

    private func value(_ metric: PerfMetricID, in measurements: [PerfMeasurement]) throws -> Double {
        try XCTUnwrap(measurements.first { $0.metric == metric }).value
    }

    func testQuietIdleProducesZeroWakeupsAndBackgroundWork() throws {
        let measurements = try IdleSoakEvaluator.measurements(from: report(afterIdle: snapshot(wakeups: 106)))
        XCTAssertEqual(try value(.idleWakeupsPerMinute, in: measurements), 0, accuracy: 0.0001)
        XCTAssertEqual(try value(.idleBackgroundIntervals, in: measurements), 0)
        XCTAssertEqual(try value(.launchToDotVisibleMilliseconds, in: measurements), 180, accuracy: 0.0001)
        XCTAssertEqual(try value(.idleFootprintMegabytes, in: measurements), 40, accuracy: 0.0001)
        XCTAssertEqual(try value(.idleResidentGrowthKilobytes, in: measurements), 100)
        XCTAssertEqual(try value(.idleCpuMillisecondsPerMinute, in: measurements), 10.0 / 1.5, accuracy: 0.0001)
    }

    func testWakeupsAboveRequestOverheadAreCountedPerMinute() throws {
        let measurements = try IdleSoakEvaluator.measurements(from: report(afterIdle: snapshot(wakeups: 133)))
        XCTAssertEqual(try value(.idleWakeupsPerMinute, in: measurements), 27.0 / 1.5, accuracy: 0.0001)
    }

    func testBackgroundIntervalsDuringIdleAreSummed() throws {
        let measurements = try IdleSoakEvaluator.measurements(from: report(afterIdle: snapshot(wakeups: 106, logBatches: 4)))
        XCTAssertEqual(try value(.idleBackgroundIntervals, in: measurements), 4)
    }

    func testTooFewSamplesThrows() {
        let sparse = report(
            afterIdle: snapshot(wakeups: 106),
            samples: [IdleSoakSample(elapsedSeconds: 0, residentKilobytes: 1, cpuMilliseconds: 1)]
        )
        XCTAssertThrowsError(try IdleSoakEvaluator.measurements(from: sparse)) { error in
            XCTAssertEqual(error as? IdleSoakEvaluatorError, .tooFewSamples(1))
        }
    }

    func testMissingLaunchIntervalThrows() {
        let silent = report(afterIdle: snapshot(wakeups: 106, launchCount: 0))
        XCTAssertThrowsError(try IdleSoakEvaluator.measurements(from: silent)) { error in
            XCTAssertEqual(error as? IdleSoakEvaluatorError, .launchNotRecorded(0))
        }
    }

    func testSoakReportDecodesFromScriptShape() throws {
        let intervals = SignpostName.allCases.map { #"{"name":"\#($0.rawValue)","statistics":{"count":0,"totalNanoseconds":0,"maxNanoseconds":0}}"# }.joined(separator: ",")
        let snapshotJSON = #"{"footprintBytes":1,"cpuMicroseconds":2,"interruptWakeups":3,"platformIdleWakeups":4,"intervals":[\#(intervals)]}"#
        let json = #"{"settleSeconds":30,"durationSeconds":120,"afterSettle":\#(snapshotJSON),"afterCalibration":\#(snapshotJSON),"afterIdle":\#(snapshotJSON),"samples":[{"elapsedSeconds":0,"residentKilobytes":10,"cpuMilliseconds":20}]}"#
        let decoded = try JSONDecoder().decode(IdleSoakReport.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.samples, [IdleSoakSample(elapsedSeconds: 0, residentKilobytes: 10, cpuMilliseconds: 20)])
        XCTAssertEqual(decoded.afterIdle.interruptWakeups, 3)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter IdleSoakEvaluatorTests`
Expected: build failure, `cannot find 'IdleSoakReport' in scope`.

- [ ] **Step 3: Implement the report types and the evaluator**

`Tests/LaunchdotCoreTests/Performance/Support/IdleSoakReport.swift`:

```swift
import Foundation
@testable import LaunchdotCore

struct IdleSoakSample: Decodable, Equatable {
    let elapsedSeconds: Int
    let residentKilobytes: Int
    let cpuMilliseconds: Int
}

struct IdleSoakReport: Decodable {
    let settleSeconds: Int
    let durationSeconds: Int
    let afterSettle: TelemetrySnapshot
    let afterCalibration: TelemetrySnapshot
    let afterIdle: TelemetrySnapshot
    let samples: [IdleSoakSample]
}

struct PerfMeasurement: Equatable {
    let metric: PerfMetricID
    let value: Double
}

enum IdleSoakEvaluatorError: Error, Equatable {
    case tooFewSamples(Int)
    case launchNotRecorded(Int)
    case emptyWindow
}

enum IdleSoakReportLocation {
    static let environmentKey = "LAUNCHDOT_IDLE_REPORT"
}

enum IdleSoakEvaluator {
    private static let backgroundIntervals: [SignpostName] = [.logBatch, .processScan, .projectScan, .environmentCapture]
    private static let bytesPerMegabyte = 1_048_576.0
    private static let nanosecondsPerMillisecond = 1_000_000.0
    private static let secondsPerMinute = 60.0

    static func measurements(from report: IdleSoakReport) throws -> [PerfMeasurement] {
        guard report.samples.count >= 2, let first = report.samples.first, let last = report.samples.last else {
            throw IdleSoakEvaluatorError.tooFewSamples(report.samples.count)
        }
        let launch = report.afterIdle.statistics(for: .launch)
        guard launch.count == 1 else {
            throw IdleSoakEvaluatorError.launchNotRecorded(launch.count)
        }
        let windowSeconds = Double(last.elapsedSeconds - first.elapsedSeconds)
        guard windowSeconds > 0 else {
            throw IdleSoakEvaluatorError.emptyWindow
        }
        let minutes = windowSeconds / secondsPerMinute

        let requestOverhead = difference(report.afterCalibration.interruptWakeups, report.afterSettle.interruptWakeups)
        let idleWakeups = max(0, difference(report.afterIdle.interruptWakeups, report.afterCalibration.interruptWakeups) - requestOverhead)
        let background = backgroundIntervals.reduce(0) { total, name in
            total + report.afterIdle.statistics(for: name).count - report.afterSettle.statistics(for: name).count
        }
        let largestFootprint = [report.afterSettle, report.afterCalibration, report.afterIdle].map(\.footprintBytes).max() ?? 0

        return [
            PerfMeasurement(metric: .launchToDotVisibleMilliseconds, value: Double(launch.maxNanoseconds) / nanosecondsPerMillisecond),
            PerfMeasurement(metric: .idleFootprintMegabytes, value: Double(largestFootprint) / bytesPerMegabyte),
            PerfMeasurement(metric: .idleResidentGrowthKilobytes, value: Double(max(0, last.residentKilobytes - first.residentKilobytes))),
            PerfMeasurement(metric: .idleCpuMillisecondsPerMinute, value: Double(max(0, last.cpuMilliseconds - first.cpuMilliseconds)) / minutes),
            PerfMeasurement(metric: .idleWakeupsPerMinute, value: Double(idleWakeups) / minutes),
            PerfMeasurement(metric: .idleBackgroundIntervals, value: Double(max(0, background)))
        ]
    }

    private static func difference(_ later: UInt64, _ earlier: UInt64) -> Int {
        Int(later) - Int(earlier)
    }
}
```

`TelemetrySnapshot` and `IntervalEntry` already conform to `Codable`, so `IdleSoakReport` decodes without extra code.

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter IdleSoakEvaluatorTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Write the report test**

`Tests/LaunchdotCoreTests/Performance/IdleSoakReportTests.swift`:

```swift
import XCTest

final class IdleSoakReportTests: XCTestCase {
    func testIdleReportStaysWithinBudgets() throws {
        guard let path = ProcessInfo.processInfo.environment[IdleSoakReportLocation.environmentKey] else {
            throw XCTSkip("Set \(IdleSoakReportLocation.environmentKey) to the report written by Tools/idle-soak.sh")
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let report = try JSONDecoder().decode(IdleSoakReport.self, from: data)
        for measurement in try IdleSoakEvaluator.measurements(from: report) {
            PerfGate.check(measurement.metric, measured: measurement.value)
        }
    }
}
```

- [ ] **Step 6: Write the soak script**

`Tools/idle-soak.sh`:

```bash
#!/bin/bash
set -euo pipefail

readonly TELEMETRY_ENV="LAUNCHDOT_TELEMETRY_FILE"
readonly SAMPLE_INTERVAL_SECONDS=10
readonly CALIBRATION_GAP_SECONDS=2
readonly SNAPSHOT_TIMEOUT_TICKS=50
readonly MINIMUM_SAMPLES=4

usage() {
  echo "usage: Tools/idle-soak.sh <Launchdot.app> [duration-seconds=600] [settle-seconds=30]" >&2
  exit 64
}

[[ $# -ge 1 ]] || usage

app="$1"
duration="${2:-600}"
settle="${3:-30}"
measure_seconds=$((duration - settle))

if (( measure_seconds < MINIMUM_SAMPLES * SAMPLE_INTERVAL_SECONDS )); then
  echo "duration must exceed settle by at least $((MINIMUM_SAMPLES * SAMPLE_INTERVAL_SECONDS)) seconds" >&2
  exit 64
fi

executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"
binary="$app/Contents/MacOS/$executable"
[[ -x "$binary" ]] || { echo "executable not found: $binary" >&2; exit 66; }

out_dir="${SOAK_OUTPUT_DIR:-build/idle-soak}"
mkdir -p "$out_dir"
telemetry="$out_dir/telemetry.json"
report="$out_dir/idle-soak-report.json"
rm -f "$telemetry" "$out_dir"/snapshot-*.json

env "$TELEMETRY_ENV=$telemetry" "$binary" >"$out_dir/app.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT

assert_alive() {
  kill -0 "$pid" 2>/dev/null || { echo "Launchdot exited during the soak; see $out_dir/app.log" >&2; exit 1; }
}

request_snapshot() {
  local destination="$1"
  local ticks=0
  rm -f "$telemetry"
  kill -USR1 "$pid"
  until [[ -s "$telemetry" ]]; do
    sleep 0.2
    assert_alive
    ticks=$((ticks + 1))
    if (( ticks >= SNAPSHOT_TIMEOUT_TICKS )); then
      echo "no telemetry from pid $pid; is TelemetryReporter installed at launch?" >&2
      exit 1
    fi
  done
  mv "$telemetry" "$destination"
}

declare -a samples=()

sample() {
  local elapsed="$1" resident cpu_ms
  resident="$(ps -o rss= -p "$pid" | tr -d ' ')"
  cpu_ms="$(ps -o cputime= -p "$pid" | awk '{n = split($1, parts, ":"); total = 0; for (i = 1; i <= n; i++) total = total * 60 + parts[i]; printf "%d", total * 1000}')"
  samples+=("{\"elapsedSeconds\":$elapsed,\"residentKilobytes\":$resident,\"cpuMilliseconds\":$cpu_ms}")
}

for ((second = 0; second < settle; second++)); do
  sleep 1
  assert_alive
done

request_snapshot "$out_dir/snapshot-after-settle.json"
sleep "$CALIBRATION_GAP_SECONDS"
request_snapshot "$out_dir/snapshot-after-calibration.json"

started_at=$SECONDS
sample 0
while (( SECONDS - started_at < measure_seconds )); do
  sleep "$SAMPLE_INTERVAL_SECONDS"
  assert_alive
  sample $((SECONDS - started_at))
done

request_snapshot "$out_dir/snapshot-after-idle.json"

joined="$(IFS=,; echo "${samples[*]}")"
cat > "$report" <<EOF
{
  "settleSeconds": $settle,
  "durationSeconds": $duration,
  "afterSettle": $(cat "$out_dir/snapshot-after-settle.json"),
  "afterCalibration": $(cat "$out_dir/snapshot-after-calibration.json"),
  "afterIdle": $(cat "$out_dir/snapshot-after-idle.json"),
  "samples": [$joined]
}
EOF

echo "report: $report"
```

`ps -o rss= -o cputime=` is deliberately written as two separate `-o` options per call: `ps` treats everything after `=` in one `-o` argument, commas included, as the header text.

- [ ] **Step 7: Make the script executable and check its usage guard**

Run:

```bash
chmod +x Tools/idle-soak.sh
Tools/idle-soak.sh; echo "exit=$?"
Tools/idle-soak.sh build/derived/Build/Products/Release/Launchdot.app 40 30; echo "exit=$?"
```

Expected: the first prints `usage: Tools/idle-soak.sh <Launchdot.app> [duration-seconds=600] [settle-seconds=30]` and `exit=64`; the second prints `duration must exceed settle by at least 40 seconds` and `exit=64`.

- [ ] **Step 8: Run a short soak locally and evaluate it**

Requires the release app built in Task 5, Step 9.

```bash
Tools/idle-soak.sh build/derived/Build/Products/Release/Launchdot.app 120 30
LAUNCHDOT_IDLE_REPORT=build/idle-soak/idle-soak-report.json swift test -c release -Xswiftc -enable-testing --filter IdleSoakReportTests
```

Expected: the script prints `report: build/idle-soak/idle-soak-report.json` after about 2 minutes; the test prints six `[perf] … PASS` lines (`launchToDotVisibleMilliseconds`, `idleFootprintMegabytes`, `idleResidentGrowthKilobytes`, `idleCpuMillisecondsPerMinute`, `idleWakeupsPerMinute`, `idleBackgroundIntervals`) and `Executed 1 test, with 0 failures`.

If `idleWakeupsPerMinute` fails while `idleBackgroundIntervals` is 0, the wakeups come from AppKit or the system, not from Launchdot code. Record the measured value from the `[perf]` line, set the budget in `Tools/perf-budgets.json` to the observed worst case rounded up, and put the measurement in the commit body. If `idleBackgroundIntervals` is not 0, the app is doing periodic work at idle: that is a bug in the feature that owns the named interval, not a budget to relax.

- [ ] **Step 9: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures (`IdleSoakReportTests` is skipped without the environment key, the performance suites are skipped in debug).

- [ ] **Step 10: Commit**

```bash
git add Tools/idle-soak.sh Tests/LaunchdotCoreTests/Performance
git add --chmod=+x Tools/idle-soak.sh
git commit -m "test(perf): add idle soak script and report evaluation"
```

---

### Task 11: Profiling wrapper around xctrace

Records repeatable Instruments traces with the **built-in** templates (deviation 1). It launches the app under `xctrace`, so it also covers "Launch to dot visible" through the `launch` signpost lane when the trace is opened in Instruments.

**Files:**
- Create: `Tools/profile.sh`

- [ ] **Step 1: Write the script**

`Tools/profile.sh`:

```bash
#!/bin/bash
set -euo pipefail

readonly DEFAULT_TIME_LIMIT="30s"
readonly KINDS=(time-profiler allocations hitches energy)

usage() {
  cat >&2 <<'USAGE'
usage: Tools/profile.sh <kind> <Launchdot.app> [time-limit=30s]
kinds: time-profiler | allocations | hitches | energy | all
output: build/profiles/<timestamp>/<kind>.trace (override the folder with PROFILE_OUTPUT_DIR)
USAGE
  exit 64
}

is_kind() {
  local candidate="$1" each
  for each in "${KINDS[@]}" all; do
    [[ "$candidate" == "$each" ]] && return 0
  done
  return 1
}

template_candidates() {
  case "$1" in
    time-profiler) echo "Time Profiler" ;;
    allocations) echo "Allocations" ;;
    hitches) echo "Animation Hitches" ;;
    energy) printf '%s\n' "Power Profiler" "Energy Log" ;;
    *) usage ;;
  esac
}

resolve_template() {
  local kind="$1" candidate
  while IFS= read -r candidate; do
    if grep -Fxq "$candidate" <<<"$available_templates"; then
      echo "$candidate"
      return 0
    fi
  done < <(template_candidates "$kind")
  echo "xctrace has no template for '$kind' (tried: $(template_candidates "$kind" | paste -sd, -)). Available templates:" >&2
  echo "$available_templates" >&2
  exit 1
}

record() {
  local kind="$1" template="$2" app="$3" limit="$4" output
  output="$out_dir/$kind.trace"
  rm -rf "$output"
  echo "recording '$template' for $limit -> $output"
  xcrun xctrace record \
    --template "$template" \
    --output "$output" \
    --time-limit "$limit" \
    --no-prompt \
    --launch -- "$app"
}

[[ $# -ge 2 ]] || usage

kind="$1"
app="$2"
limit="${3:-$DEFAULT_TIME_LIMIT}"
is_kind "$kind" || usage
[[ -d "$app" ]] || { echo "app bundle not found: $app" >&2; exit 66; }

if [[ "$kind" == "all" ]]; then
  selected=("${KINDS[@]}")
else
  selected=("$kind")
fi

available_templates="$(xcrun xctrace list templates)"
templates=()
for each in "${selected[@]}"; do
  templates+=("$(resolve_template "$each")")
done

out_dir="${PROFILE_OUTPUT_DIR:-build/profiles/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$out_dir"

for index in "${!selected[@]}"; do
  record "${selected[$index]}" "${templates[$index]}" "$app" "$limit"
done

echo "traces in $out_dir"
```

- [ ] **Step 2: Make it executable and check the guards**

Run:

```bash
chmod +x Tools/profile.sh
Tools/profile.sh; echo "exit=$?"
Tools/profile.sh bogus build/derived/Build/Products/Release/Launchdot.app; echo "exit=$?"
```

Expected: both print the usage text and `exit=64` (the second because `is_kind` rejects an unknown kind before the app check and before any folder is created).

- [ ] **Step 3: Record a real trace**

Run: `Tools/profile.sh time-profiler build/derived/Build/Products/Release/Launchdot.app 10s`
Expected: `recording 'Time Profiler' for 10s -> build/profiles/<timestamp>/time-profiler.trace`, then `traces in build/profiles/<timestamp>`, and the `.trace` bundle exists. Open it with `open build/profiles/<timestamp>/time-profiler.trace` to confirm Instruments loads it.

For `hitches` and `energy`, hover the dot and run a reload during the time limit; for the idle energy budget leave the app untouched.

- [ ] **Step 4: Commit**

```bash
git add Tools/profile.sh
git add --chmod=+x Tools/profile.sh
git commit -m "chore(perf): add xctrace profiling wrapper using built-in templates"
```

---

### Task 12: CI workflow and documentation

**Files:**
- Modify: `.github/workflows/ci.yml`
- Modify: `README.md`

- [ ] **Step 1: Replace the CI workflow**

`.github/workflows/ci.yml` (full file). It keeps Plan 01's `test` job and Plan 04's `app` job (Plan 04 Task 17 Step 9) as they were, adds the schedule guard to both, and adds the `perf` job. `LAUNCHDOT_SCAN_BUDGET_MS` is the hand-off from Plan 07: its `ProcessScannerPerformanceTests` asserts a 5 ms average scan by default and runs in every job (it does not skip in debug, and `--filter PerformanceTests` matches it in release); on CI runners it uses this plan's `processScanMilliseconds` budget plus the 20% tolerance, 12 ms.

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:
  schedule:
    - cron: "0 5 * * *"
  workflow_dispatch:

concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

permissions:
  contents: read

env:
  LAUNCHDOT_SCAN_BUDGET_MS: "12"

jobs:
  test:
    if: github.event_name != 'schedule'
    runs-on: macos-15
    steps:
      - uses: actions/checkout@v4
      - name: Show toolchain
        run: swift --version
      - name: Test
        run: swift test

  app:
    if: github.event_name != 'schedule'
    runs-on: macos-15
    steps:
      - uses: actions/checkout@v4
      - name: Install XcodeGen
        run: brew install xcodegen
      - name: Generate project
        run: xcodegen generate
      - name: Build app
        run: xcodebuild -scheme Launchdot -destination 'platform=macOS' build

  perf:
    runs-on: macos-15
    timeout-minutes: 30
    env:
      APP_SCHEME: Launchdot
      XCODE_PROJECT: Launchdot.xcodeproj
      SOAK_SECONDS: ${{ github.event_name == 'pull_request' && '120' || '600' }}
      SOAK_SETTLE_SECONDS: "30"
    steps:
      - uses: actions/checkout@v4
      - name: Show toolchain
        run: swift --version
      - name: Performance tests (release)
        env:
          LAUNCHDOT_PERF_REPORT: ${{ github.workspace }}/build/perf/perf-verdicts.json
        run: swift test -c release -Xswiftc -enable-testing --filter PerformanceTests
      - name: Install XcodeGen
        run: brew install xcodegen
      - name: Generate project
        run: xcodegen generate
      - name: Build app (release)
        run: >
          xcodebuild
          -project "$XCODE_PROJECT"
          -scheme "$APP_SCHEME"
          -configuration Release
          -derivedDataPath build/derived
          CODE_SIGNING_ALLOWED=NO
          build
      - name: Idle soak
        run: Tools/idle-soak.sh "build/derived/Build/Products/Release/$APP_SCHEME.app" "$SOAK_SECONDS" "$SOAK_SETTLE_SECONDS"
      - name: Evaluate idle soak against budgets
        env:
          LAUNCHDOT_IDLE_REPORT: ${{ github.workspace }}/build/idle-soak/idle-soak-report.json
          LAUNCHDOT_PERF_REPORT: ${{ github.workspace }}/build/perf/idle-verdicts.json
        run: swift test -c release -Xswiftc -enable-testing --filter IdleSoakReportTests
      - name: Upload performance results
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: performance-${{ github.run_id }}
          path: |
            build/perf
            build/idle-soak
          if-no-files-found: ignore
```

The `test` job keeps running the debug suite, where every `*PerformanceTests` class of this plan skips itself (Plan 07's `ProcessScannerPerformanceTests` runs, against `LAUNCHDOT_SCAN_BUDGET_MS`). The `perf` job builds in release and uses `-Xswiftc -enable-testing` so `@testable import` works. Pull requests run a 2-minute soak (30 s settle, 90 s idle window); pushes to `main`, the nightly schedule and manual runs run the full 10 minutes.

- [ ] **Step 2: Validate the workflow syntax**

Run: `python3 -c "import sys, yaml; yaml.safe_load(open('.github/workflows/ci.yml')); print('ok')"`
Expected: `ok`.

- [ ] **Step 3: Add the performance section to the README**

Append to `README.md`:

~~~markdown
## Performance

Budgets live in [`Tools/perf-budgets.json`](Tools/perf-budgets.json) and are enforced in CI (regressions above 20% fail the build).

```bash
swift test -c release -Xswiftc -enable-testing --filter PerformanceTests
Tools/idle-soak.sh build/derived/Build/Products/Release/Launchdot.app 120 30
LAUNCHDOT_IDLE_REPORT=build/idle-soak/idle-soak-report.json swift test -c release -Xswiftc -enable-testing --filter IdleSoakReportTests
Tools/profile.sh all build/derived/Build/Products/Release/Launchdot.app 30s
```

Signposts (subsystem `com.samuelbrandani.launchdot`, category `Performance`): `launch`, `hoverToPill`, `reloadRequest`, `reloadRoundTrip`, `logBatch`, `processScan`, `projectScan`, `environmentCapture`. Watch them live with `log stream --signpost --predicate 'subsystem == "com.samuelbrandani.launchdot"'`.

| Budget (spec 11.1) | Checked by |
|---|---|
| Launch to dot visible | idle soak (`launch` signpost) |
| Idle CPU, wakeups, memory | idle soak (`ps` + `SIGUSR1` telemetry) |
| Click to reload request | `ReloadLatencyPerformanceTests` |
| Log ingestion, per session | `LogIngestionPerformanceTests` |
| Process scan, project scan | `ProcessScanPerformanceTests`, `ProjectScanPerformanceTests`, Plan 07's `ProcessScannerPerformanceTests` (`LAUNCHDOT_SCAN_BUDGET_MS`, default 5) |
| Hover to pill, CPU with 2 sessions, panel first frame | by hand with `Tools/profile.sh` (Animation Hitches, Time Profiler) before a release |
~~~

- [ ] **Step 4: Run the full local gate**

Run:

```bash
swift test
swift test -c release -Xswiftc -enable-testing --filter PerformanceTests
```

Expected: the first passes with 0 failures (this plan's performance classes skipped); the second prints nine `[perf] … PASS` lines and `Executed 12 tests, with 0 failures` (this plan's 9 gated tests plus the 3 tests of Plan 07's `ProcessScannerPerformanceTests`).

- [ ] **Step 5: Commit**

```bash
git add .github/workflows/ci.yml README.md
git commit -m "ci: add release performance job and idle soak"
```

- [ ] **Step 6: Mark the plan done in the roadmap**

In `docs/superpowers/plans/2026-12-01-roadmap.md`, change the status of row 11 from `[written](2026-12-01-11-performance.md)` to `done`, then:

```bash
git add docs/superpowers/plans/2026-12-01-roadmap.md
git commit -m "docs: mark plan 11 as done"
```

---

## Self-review

**Spec coverage**
- §11.10 signposts around the eight points: `launch` (Task 5, `AppDelegate.applicationWillFinishLaunching` → `DotPanelController.show()` commit), `hoverToPill` (Task 5, `DotPanelController.presentationDidChange()`), `reloadRequest` and `reloadRoundTrip` (Task 3, `SessionStore.reload/restart` and `FlutterRunHandle.send`), `logBatch` (Task 3, Plan 05's event pump), `processScan` (`ProcessScanner.scan(includePorts:sessionRoots:)`), `projectScan` (`ProjectCatalog.scan()`), `environmentCapture` (`ShellEnvironmentCapture.capture`) (Task 4).
- §11.10 Instruments templates: Task 11, with the built-in-template deviation stated in the header.
- §11.10 XCTest performance tests: log ingestion, JSON parsing, ring buffer, process scan, project scan over 10,000 folders (Tasks 7–9), plus signpost overhead and reload latency; self-computed against `Tools/perf-budgets.json`, no `measure` baselines.
- §11.10 idle soak in CI: Task 10 (script, evaluator, report test) and Task 12 (job). Zero timer wakeups is gated exactly for Launchdot-owned work and with a noise floor for kernel counters (deviation 3).
- §11.1 budgets: every row is either gated in CI or listed in the README matrix as a by-hand check (hover animation, 2-session CPU, panel first frame); regressions above 20% fail through `tolerance: 0.2`.
- §12 CI: `perf` job on `macos-15` in release configuration, separate from `test`.
- Contract: `Signposts.interval` and `SignpostName` match the declared signature and cases; all additions are extra public members.

**Placeholder scan:** no TBD/TODO/"similar to"/"fill in". Every edit to code of Plans 01, 02, 04, 05, 07, 08 and 10 is an exact before/after diff against the text those plans write; instrumented methods keep their names, signatures and bodies.

**Type consistency:** `SignpostName`, `SignpostToken`, `IntervalStatistics.subtracting`, `IntervalEntry`, `TelemetrySnapshot.statistics(for:)`, `PerfMetricID` cases (15, matching the 15 entries in `perf-budgets.json`), `PerfGate.check/requireOptimizedBuild`, `PerfMeasure.medianSeconds/median`, `IdleSoakReport.afterSettle/afterCalibration/afterIdle` (same keys as the script's heredoc) are used with the same names and signatures in every task. `FlutterProvider(environment:invocation:)`, `LockedValue`, `eventually`, `MachineParser.parse` and `RingBuffer` are used exactly as Plan 01 declares them; `SessionStore()` and `start/stop` as Plan 05 leaves them, `reload/restart` as Plan 08 leaves them (`@discardableResult` `Duration`); `ShellEnvironmentCapture.capture(shell:timeout:)`, `ProjectCatalog(roots:extraProjects:detectors:cacheURL:scanDepth:)`, `ProjectDetector.detect(at:)` and `DetectedProject(project:targets:source:)` as Plan 02 declares them; `ProcessScanner()` and `scan(includePorts:)`/`scan(includePorts:sessionRoots:)` as Plan 07 declares them; `DotPanelController.show()`/`presentationDidChange()` and `AppDelegate.applicationDidFinishLaunching(_:)` as Plan 04 writes them.
