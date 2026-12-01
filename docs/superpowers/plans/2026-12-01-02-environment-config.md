# Plan 02 — Environment and Configuration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `LaunchdotCore` learns where tools live (cached login-shell environment), what a project is (`.launchdot.yml` plus Flutter auto-detection), which projects exist on disk (incrementally scanned, cached and watched catalog) and where user settings are stored (typed `PreferencesStore`).

**Architecture:** `EnvironmentStore` (actor) serves the environment from an on-disk cache keyed by the modification times of the shell rc files and re-captures in the background only when they change. `ConfigLoader` decodes `.launchdot.yml` through Yams into typed blocks and merges them with `FlutterProjectDetector` (pubspec, `lib/main_<name>.dart`, Gradle `productFlavors`, `.fvmrc`). `ProjectScanner` walks a root depth-limited without following symlinks and without descending into projects; `ProjectCatalog` (actor) owns the result, persists it, publishes updates and applies FSEvents batches (2 s latency) as per-folder diffs planned by the pure `WatchChangePlanner`. `PreferencesStore` keeps JSON-encoded values in `UserDefaults` behind `PreferenceKey<Value>`.

**Tech Stack:** Swift 5.10 tools, macOS 14+, Foundation, CoreServices (FSEvents), Yams 5 (YAML), XCTest.

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §4.5, §4.6, §9 (environment capture), §11.7 (project discovery, environment).
**Contract:** `docs/superpowers/plans/2026-12-01-interfaces.md`, section "Plan 02". Every name and signature there is implemented exactly. Additions are listed at the end of this file under "Contract notes".
**Builds on:** Plan 01 (`Project`, `Target`, `ProviderKind`, `FlutterProvider`, `ChildProcess`, test helpers `LockedValue` and `eventually` in `Tests/LaunchdotCoreTests/Support/Eventually.swift`).

**Conventions for every task:**
- No comments in code. Names carry the meaning.
- Protocol and file-format strings live in typed enums or named constants, never as bare literals in `switch`.
- YAML and JSON are decoded into typed `Decodable` structs, never `[String: Any]`.
- Tests build fixture trees in temporary directories with `TempDirectory` (Task 1); no checked-in fixture trees.
- Commit messages: Conventional Commits, English, no co-author lines.

---

## File structure

```
Package.swift                                         modified: Yams dependency
Sources/LaunchdotCore/
  Model/Project.swift                                 modified: id includes the working directory
  Environment/ShellEnvironmentCapture.swift           $SHELL -ilc capture, parser, errors
  Environment/ShellRCFile.swift                       rc file names and modification stamps
  Environment/EnvironmentFallback.swift               PATH fallback when capture fails
  Environment/EnvironmentStore.swift                  cached, coalesced, background-refreshed environment
  Config/DetectedProject.swift                        DetectedProject, ConfigSource, ProjectDetector
  Config/LaunchdotConfig.swift                        typed YAML blocks (single and projects: list)
  Config/ConfigLoader.swift                           load, errors, merge with detection
  Flutter/GradleFlavorParser.swift                    productFlavors names from build.gradle(.kts)
  Flutter/PubspecManifest.swift                       typed pubspec.yaml subset
  Flutter/FVMResolver.swift                           .fvmrc lookup
  Flutter/FlutterProjectDetector.swift                pubspec + entries + flavors -> DetectedProject
  Flutter/FlutterProvider+Detection.swift             FlutterProvider: ProjectDetector
  Discovery/FolderURL.swift                           real-path folder URLs
  Discovery/ProjectScanner.swift                      depth-limited walk, results, ConfigFailure
  Discovery/CatalogCache.swift                        catalog persistence
  Discovery/WatchChangePlanner.swift                  FSEvents batch -> folders to rescan
  Discovery/FSEventsWatcher.swift                     FSEventStream wrapper
  Discovery/ProjectCatalog.swift                      the actor
  Preferences/PreferenceKey.swift                     typed key
  Preferences/PreferencesStore.swift                  UserDefaults-backed store
  Preferences/CorePreferences.swift                   keys of this plan, LastSelection
Tests/LaunchdotCoreTests/
  Support/TempDirectory.swift
  Support/MarkerDetector.swift
  ProjectIdentityTests.swift
  FolderURLTests.swift
  ShellEnvironmentCaptureTests.swift
  RCFileStampsTests.swift
  EnvironmentStoreTests.swift
  GradleFlavorParserTests.swift
  FlutterProjectDetectorTests.swift
  ConfigLoaderTests.swift
  ProjectScannerTests.swift
  ProjectCatalogTests.swift
  WatchChangePlannerTests.swift
  PreferencesStoreTests.swift
```

---

### Task 1: Yams dependency, project identity, temp-directory test helper

`Project.id` is `root.path` in Plan 01. A repository with `projects:` holds several projects with the same root and different `cwd`, so their ids would collide in `SessionStore`, `LastSelection` keys and SwiftUI lists. The id becomes the run directory path; for a project without `cwd` that is still `root.path`, so Plan 01's `testProjectIdentityIsRootPath` keeps passing.

Paths need one canonical spelling: FSEvents reports real paths (`/private/var/...`), `URL.resolvingSymlinksInPath()` rewrites `/private/var` to `/var`, and `contentsOfDirectory` returns directory URLs with a trailing slash. `URL.canonicalFolder` (real path via `realpath(3)`, directory URL) is used for scan roots, added folders and the test temp directory so every comparison is plain string-prefix matching.

**Files:**
- Modify: `Package.swift`
- Modify: `Sources/LaunchdotCore/Model/Project.swift`
- Create: `Sources/LaunchdotCore/Discovery/FolderURL.swift`
- Create: `Tests/LaunchdotCoreTests/Support/TempDirectory.swift`
- Test: `Tests/LaunchdotCoreTests/ProjectIdentityTests.swift`
- Test: `Tests/LaunchdotCoreTests/FolderURLTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/ProjectIdentityTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ProjectIdentityTests: XCTestCase {
    func testProjectsSharingARootButNotAWorkingDirectoryHaveDistinctIds() {
        let root = URL(fileURLWithPath: "/tmp/mono")
        let app = Project(name: "app", root: root, workingDirectory: "packages/app")
        let admin = Project(name: "admin", root: root, workingDirectory: "packages/admin")
        XCTAssertNotEqual(app.id, admin.id)
        XCTAssertEqual(app.id, "/tmp/mono/packages/app")
    }

    func testProjectWithoutWorkingDirectoryKeepsRootPathAsId() {
        let project = Project(name: "demo", root: URL(fileURLWithPath: "/tmp/demo"))
        XCTAssertEqual(project.id, "/tmp/demo")
    }
}
```

`Tests/LaunchdotCoreTests/FolderURLTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class FolderURLTests: XCTestCase {
    func testCanonicalFolderResolvesSystemSymlinks() {
        XCTAssertEqual(URL(fileURLWithPath: "/tmp").canonicalFolder.path, "/private/tmp")
    }

    func testCanonicalFolderOfMissingPathKeepsThePath() {
        XCTAssertEqual(URL(fileURLWithPath: "/definitely/not/here").canonicalFolder.path, "/definitely/not/here")
    }

    func testCanonicalFolderIsADirectoryURL() {
        XCTAssertTrue(URL(fileURLWithPath: "/tmp").canonicalFolder.hasDirectoryPath)
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter ProjectIdentityTests`
Expected: `testProjectsSharingARootButNotAWorkingDirectoryHaveDistinctIds` FAILS (`XCTAssertNotEqual failed: ("/tmp/mono") is equal to ("/tmp/mono")`).

Run: `swift test --filter FolderURLTests`
Expected: build failure, `value of type 'URL' has no member 'canonicalFolder'`.

- [ ] **Step 3: Change `Project.id`**

In `Sources/LaunchdotCore/Model/Project.swift` replace the `id` property:

```swift
    public var id: String { runDirectory.path }
```

The rest of the file is unchanged. Call sites that relied on `id == root.path`: none besides `ModelTests.testProjectIdentityIsRootPath`, which uses a project without `workingDirectory` and keeps passing.

- [ ] **Step 4: Add Yams to the package**

Replace `Package.swift` entirely:

```swift
// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Launchdot",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LaunchdotCore", targets: ["LaunchdotCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.3")
    ],
    targets: [
        .target(
            name: "LaunchdotCore",
            dependencies: [.product(name: "Yams", package: "Yams")]
        ),
        .testTarget(
            name: "LaunchdotCoreTests",
            dependencies: ["LaunchdotCore"],
            resources: [.copy("Fixtures")]
        )
    ]
)
```

- [ ] **Step 5: Add the canonical folder URL**

`Sources/LaunchdotCore/Discovery/FolderURL.swift`:

```swift
import Foundation

extension URL {
    var canonicalFolder: URL {
        guard let resolved = realpath(path, nil) else {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    }
}
```

- [ ] **Step 6: Write the temp-directory helper used by every later test**

`Tests/LaunchdotCoreTests/Support/TempDirectory.swift`:

```swift
import Foundation
@testable import LaunchdotCore

final class TempDirectory {
    let url: URL

    init() throws {
        let unique = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchdot-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: unique, withIntermediateDirectories: true)
        url = unique.canonicalFolder
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func path(_ relative: String) -> URL {
        url.appendingPathComponent(relative)
    }

    @discardableResult
    func makeDirectory(_ relative: String) throws -> URL {
        let directory = path(relative)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @discardableResult
    func write(_ relative: String, _ contents: String = "") throws -> URL {
        let file = path(relative)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    func remove(_ relative: String) throws {
        try FileManager.default.removeItem(at: path(relative))
    }

    func setModificationDate(_ relative: String, secondsSince1970: TimeInterval) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: secondsSince1970)],
            ofItemAtPath: path(relative).path
        )
    }

    func makeSymbolicLink(_ relative: String, to destination: URL) throws {
        try FileManager.default.createDirectory(at: path(relative).deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: path(relative), withDestinationURL: destination)
    }
}
```

The temp root is a real path (`/var` is `/private/var` on macOS) so every path a test builds equals the path FSEvents and the catalog report.

- [ ] **Step 7: Run the tests to verify they pass**

Run: `swift test --filter ProjectIdentityTests`
Expected: SwiftPM fetches Yams, `Executed 2 tests, with 0 failures`.

Run: `swift test --filter FolderURLTests`
Expected: `Executed 3 tests, with 0 failures`.

Run: `swift test --filter ModelTests`
Expected: `Executed 4 tests, with 0 failures`.

- [ ] **Step 8: Commit**

```bash
git add Package.swift Sources/LaunchdotCore/Model/Project.swift Sources/LaunchdotCore/Discovery/FolderURL.swift Tests/LaunchdotCoreTests/Support/TempDirectory.swift Tests/LaunchdotCoreTests/ProjectIdentityTests.swift Tests/LaunchdotCoreTests/FolderURLTests.swift
git commit -m "build(core): add Yams, canonical folder URLs and per-directory project ids"
```

---

### Task 2: Login-shell environment capture

Spec §9: run `$SHELL -ilc env`, 10 s timeout. Two hardening choices: `env -0` (NUL-separated, so multi-line values survive) and a marker printed right before it, so banners printed by rc files (`neofetch`, `fortune`, nvm messages) are discarded. Stderr is merged into the same pipe by `ChildProcess`; rc-file noise always precedes the marker, so the parser reads only what follows the last marker.

**Files:**
- Create: `Sources/LaunchdotCore/Environment/ShellEnvironmentCapture.swift`
- Test: `Tests/LaunchdotCoreTests/ShellEnvironmentCaptureTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/ShellEnvironmentCaptureTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ShellEnvironmentCaptureTests: XCTestCase {
    private func fakeShell(_ body: String, in temp: TempDirectory) throws -> String {
        let script = try temp.write("fake-shell.sh", "#!/bin/sh\n\(body)\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script.path
    }

    func testParserKeepsEmptyAndMultilineValuesAndDropsNoiseBeforeMarker() {
        let output = Data("banner\nignored=1\u{0}__LAUNCHDOT_ENV_BEGIN__A=1\u{0}B=two words\u{0}MULTI=a\nb\u{0}EMPTY=\u{0}".utf8)
        XCTAssertEqual(
            ShellEnvironmentParser.parse(output),
            ["A": "1", "B": "two words", "MULTI": "a\nb", "EMPTY": ""]
        )
    }

    func testParserKeepsEqualsSignsInsideValues() {
        let output = Data("__LAUNCHDOT_ENV_BEGIN__OPTS=a=b=c\u{0}".utf8)
        XCTAssertEqual(ShellEnvironmentParser.parse(output), ["OPTS": "a=b=c"])
    }

    func testParserReturnsNilWithoutMarker() {
        XCTAssertNil(ShellEnvironmentParser.parse(Data("A=1\u{0}".utf8)))
    }

    func testParserReturnsNilWhenNothingFollowsMarker() {
        XCTAssertNil(ShellEnvironmentParser.parse(Data("__LAUNCHDOT_ENV_BEGIN__".utf8)))
    }

    func testCaptureReadsVariablesAfterRcNoise() async throws {
        let temp = try TempDirectory()
        let shell = try fakeShell(
            #"printf 'rc noise\n'; printf '%s' '__LAUNCHDOT_ENV_BEGIN__'; printf 'PATH=/custom/bin\0FOO=bar\0'"#,
            in: temp
        )
        let environment = try await ShellEnvironmentCapture.capture(shell: shell, timeout: .seconds(5))
        XCTAssertEqual(environment, ["PATH": "/custom/bin", "FOO": "bar"])
    }

    func testCaptureTimesOutAndKillsTheShell() async throws {
        let temp = try TempDirectory()
        let shell = try fakeShell("exec sleep 30", in: temp)
        do {
            _ = try await ShellEnvironmentCapture.capture(shell: shell, timeout: .milliseconds(300))
            XCTFail("expected a timeout")
        } catch {
            XCTAssertEqual(error as? ShellCaptureError, .timedOut)
        }
    }

    func testCaptureWithoutMarkerThrows() async throws {
        let temp = try TempDirectory()
        let shell = try fakeShell("echo nothing useful", in: temp)
        do {
            _ = try await ShellEnvironmentCapture.capture(shell: shell, timeout: .seconds(5))
            XCTFail("expected markerMissing")
        } catch {
            XCTAssertEqual(error as? ShellCaptureError, .markerMissing)
        }
    }

    func testCaptureWithMissingShellThrowsLaunchFailed() async throws {
        do {
            _ = try await ShellEnvironmentCapture.capture(shell: "/nonexistent/shell", timeout: .seconds(5))
            XCTFail("expected launchFailed")
        } catch {
            XCTAssertEqual(error as? ShellCaptureError, .launchFailed)
        }
    }

    func testCaptureFromRealShellContainsPath() async throws {
        let environment = try await ShellEnvironmentCapture.capture(shell: "/bin/sh", timeout: .seconds(10))
        XCTAssertNotNil(environment["PATH"])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ShellEnvironmentCaptureTests`
Expected: build failure, `cannot find 'ShellEnvironmentParser' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Environment/ShellEnvironmentCapture.swift`:

```swift
import Foundation

public enum ShellCaptureError: Error, Equatable {
    case launchFailed
    case timedOut
    case markerMissing
}

enum ShellEnvironmentParser {
    static let beginMarker = "__LAUNCHDOT_ENV_BEGIN__"

    static func parse(_ output: Data) -> [String: String]? {
        guard let markerRange = output.range(of: Data(beginMarker.utf8), options: .backwards) else { return nil }
        var environment: [String: String] = [:]
        for record in output[markerRange.upperBound...].split(separator: 0) {
            let text = String(decoding: record, as: UTF8.self)
            guard let separator = text.firstIndex(of: "="), separator != text.startIndex else { continue }
            environment[String(text[..<separator])] = String(text[text.index(after: separator)...])
        }
        return environment.isEmpty ? nil : environment
    }
}

private final class CapturedBytes: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes = Data()

    func append(_ data: Data) {
        lock.withLock { bytes.append(data) }
    }

    var value: Data {
        lock.withLock { bytes }
    }
}

public struct ShellEnvironmentCapture: Sendable {
    private enum Outcome: Sendable {
        case exited
        case timedOut
        case launchFailed
    }

    private static let shellArguments = ["-ilc"]
    private static let script = "printf '%s' '\(ShellEnvironmentParser.beginMarker)'; env -0"

    public static func capture(shell: String, timeout: Duration) async throws -> [String: String] {
        let collected = CapturedBytes()
        let process = ChildProcess(
            executable: URL(fileURLWithPath: shell),
            arguments: shellArguments + [script],
            workingDirectory: FileManager.default.homeDirectoryForCurrentUser,
            environment: ProcessInfo.processInfo.environment
        )
        let outcome = await withTaskGroup(of: Outcome.self) { group in
            group.addTask {
                await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
                    do {
                        try process.start(
                            onOutput: { collected.append($0) },
                            onExit: { _ in continuation.resume(returning: .exited) }
                        )
                    } catch {
                        continuation.resume(returning: .launchFailed)
                    }
                }
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return .timedOut
            }
            let first = await group.next() ?? .launchFailed
            if case .timedOut = first {
                await process.terminate(grace: .zero)
            }
            group.cancelAll()
            return first
        }
        switch outcome {
        case .launchFailed:
            throw ShellCaptureError.launchFailed
        case .timedOut:
            throw ShellCaptureError.timedOut
        case .exited:
            guard let environment = ShellEnvironmentParser.parse(collected.value) else {
                throw ShellCaptureError.markerMissing
            }
            return environment
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ShellEnvironmentCaptureTests`
Expected: `Executed 9 tests, with 0 failures` (the timeout test takes about 0.5 s).

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Environment/ShellEnvironmentCapture.swift Tests/LaunchdotCoreTests/ShellEnvironmentCaptureTests.swift
git commit -m "feat(env): capture the login-shell environment with timeout"
```

---

### Task 3: RC file stamps and PATH fallback

**Files:**
- Create: `Sources/LaunchdotCore/Environment/ShellRCFile.swift`
- Create: `Sources/LaunchdotCore/Environment/EnvironmentFallback.swift`
- Test: `Tests/LaunchdotCoreTests/RCFileStampsTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/RCFileStampsTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class RCFileStampsTests: XCTestCase {
    func testStampsCoverEveryRcFileAndOnlyExistingOnesHaveADate() throws {
        let temp = try TempDirectory()
        try temp.makeDirectory("home")
        try temp.write("home/.zshrc", "export A=1")
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_000)

        let stamps = RCFileStamps.current(home: temp.path("home"))

        XCTAssertEqual(stamps.map(\.name), [".zshenv", ".zprofile", ".zshrc", ".bash_profile", ".profile"])
        XCTAssertEqual(stamps.first { $0.name == ".zshrc" }?.modifiedAt, 1_700_000_000)
        XCTAssertNil(stamps.first { $0.name == ".zprofile" }?.modifiedAt)
    }

    func testStampChangesWhenFileIsTouched() throws {
        let temp = try TempDirectory()
        try temp.write("home/.zshrc", "export A=1")
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_000)
        let before = RCFileStamps.current(home: temp.path("home"))
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_500)
        XCTAssertNotEqual(before, RCFileStamps.current(home: temp.path("home")))
    }

    func testFallbackAppendsToolDirectoriesAfterExistingPath() {
        let home = URL(fileURLWithPath: "/Users/dev")
        let environment = EnvironmentFallback.environment(base: ["PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"], home: home)
        XCTAssertEqual(
            environment["PATH"],
            "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin:/Users/dev/.local/bin:/Users/dev/fvm/default/bin"
        )
        XCTAssertEqual(environment["LANG"], "en_US.UTF-8")
    }

    func testFallbackDoesNotDuplicateDirectories() {
        let home = URL(fileURLWithPath: "/Users/dev")
        let environment = EnvironmentFallback.environment(base: ["PATH": "/usr/local/bin:/usr/bin"], home: home)
        XCTAssertEqual(
            environment["PATH"],
            "/usr/local/bin:/usr/bin:/opt/homebrew/bin:/Users/dev/.local/bin:/Users/dev/fvm/default/bin"
        )
    }

    func testFallbackUsesSystemPathWhenBaseHasNone() {
        let environment = EnvironmentFallback.environment(base: [:], home: URL(fileURLWithPath: "/Users/dev"))
        XCTAssertTrue(environment["PATH"]?.hasPrefix("/usr/bin:/bin:/usr/sbin:/sbin:") == true)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter RCFileStampsTests`
Expected: build failure, `cannot find 'RCFileStamps' in scope`.

- [ ] **Step 3: Implement the stamps**

`Sources/LaunchdotCore/Environment/ShellRCFile.swift`:

```swift
import Foundation

public enum ShellRCFile: String, CaseIterable, Sendable {
    case zshenv = ".zshenv"
    case zprofile = ".zprofile"
    case zshrc = ".zshrc"
    case bashProfile = ".bash_profile"
    case profile = ".profile"
}

public struct RCFileStamp: Codable, Hashable, Sendable {
    public let name: String
    public let modifiedAt: TimeInterval?

    public init(name: String, modifiedAt: TimeInterval?) {
        self.name = name
        self.modifiedAt = modifiedAt
    }
}

public enum RCFileStamps {
    public static func current(home: URL) -> [RCFileStamp] {
        ShellRCFile.allCases.map { file in
            let path = home.appendingPathComponent(file.rawValue).path
            let attributes = try? FileManager.default.attributesOfItem(atPath: path)
            let date = attributes?[.modificationDate] as? Date
            return RCFileStamp(name: file.rawValue, modifiedAt: date?.timeIntervalSince1970)
        }
    }
}
```

- [ ] **Step 4: Implement the fallback**

`Sources/LaunchdotCore/Environment/EnvironmentFallback.swift`:

```swift
import Foundation

public enum EnvironmentFallback {
    private static let pathKey = "PATH"
    private static let pathSeparator = ":"
    private static let systemPath = "/usr/bin:/bin:/usr/sbin:/sbin"

    static func extraDirectories(home: URL) -> [String] {
        [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            home.appendingPathComponent(".local/bin").path,
            home.appendingPathComponent("fvm/default/bin").path
        ]
    }

    public static func environment(base: [String: String], home: URL) -> [String: String] {
        var environment = base
        var directories = (base[pathKey] ?? systemPath).split(separator: Character(pathSeparator)).map(String.init)
        for directory in extraDirectories(home: home) where !directories.contains(directory) {
            directories.append(directory)
        }
        environment[pathKey] = directories.joined(separator: pathSeparator)
        return environment
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter RCFileStampsTests`
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Environment/ShellRCFile.swift Sources/LaunchdotCore/Environment/EnvironmentFallback.swift Tests/LaunchdotCoreTests/RCFileStampsTests.swift
git commit -m "feat(env): stamp shell rc files and add PATH fallback"
```

---

### Task 4: EnvironmentStore

Behavior (spec §11.7): the cache on disk is used immediately; the capture reruns in the background only when an rc file changed or on demand; a run never waits for a capture unless no cache exists yet. When there is no cache and the capture fails, the fallback environment is served and kept in memory until the next explicit `refresh()`, so a broken shell does not cost 10 s on every run.

**Files:**
- Create: `Sources/LaunchdotCore/Environment/EnvironmentStore.swift`
- Test: `Tests/LaunchdotCoreTests/EnvironmentStoreTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/EnvironmentStoreTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class EnvironmentStoreTests: XCTestCase {
    private let first = ["PATH": "/first/bin"]
    private let second = ["PATH": "/second/bin"]

    private func makeStore(
        _ temp: TempDirectory,
        variables: [String: String],
        calls: LockedValue<Int>,
        delay: Duration = .zero,
        fails: Bool = false
    ) throws -> EnvironmentStore {
        try temp.makeDirectory("home")
        return EnvironmentStore(
            cacheURL: temp.path("cache/environment.json"),
            home: temp.path("home"),
            shell: "/bin/zsh",
            timeout: .seconds(10),
            baseEnvironment: ["PATH": "/usr/bin"],
            capturer: { _, _ in
                calls.mutate { $0 += 1 }
                if delay > .zero { try await Task.sleep(for: delay) }
                if fails { throw ShellCaptureError.timedOut }
                return variables
            }
        )
    }

    func testFirstCurrentCapturesAndPersists() async throws {
        let temp = try TempDirectory()
        let calls = LockedValue(0)
        let store = try makeStore(temp, variables: first, calls: calls)

        let environment = await store.current()

        XCTAssertEqual(environment, first)
        XCTAssertEqual(calls.value, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: temp.path("cache/environment.json").path))
        let duration = await store.lastCaptureDuration
        XCTAssertNotNil(duration)
    }

    func testSecondStoreUsesDiskCacheWithoutCapturing() async throws {
        let temp = try TempDirectory()
        _ = await (try makeStore(temp, variables: first, calls: LockedValue(0))).current()

        let calls = LockedValue(0)
        let reader = try makeStore(temp, variables: second, calls: calls)
        let environment = await reader.current()
        try await Task.sleep(for: .milliseconds(150))

        XCTAssertEqual(environment, first)
        XCTAssertEqual(calls.value, 0)
    }

    func testChangedRcFileServesCacheThenRefreshesInBackground() async throws {
        let temp = try TempDirectory()
        try temp.write("home/.zshrc", "export A=1")
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_000)
        _ = await (try makeStore(temp, variables: first, calls: LockedValue(0))).current()
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_500)

        let calls = LockedValue(0)
        let reader = try makeStore(temp, variables: second, calls: calls)
        let served = await reader.current()

        XCTAssertEqual(served, first)
        try await eventually { await reader.current() == second }
        XCTAssertEqual(calls.value, 1)
    }

    func testCaptureFailureWithoutCacheServesFallbackAndWritesNoCache() async throws {
        let temp = try TempDirectory()
        let store = try makeStore(temp, variables: first, calls: LockedValue(0), fails: true)

        let environment = await store.current()

        XCTAssertTrue(environment["PATH"]?.contains("/opt/homebrew/bin") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path("cache/environment.json").path))
    }

    func testConcurrentRefreshesShareOneCapture() async throws {
        let temp = try TempDirectory()
        let calls = LockedValue(0)
        let store = try makeStore(temp, variables: first, calls: calls, delay: .milliseconds(150))

        async let one: Void = store.refresh()
        async let two: Void = store.refresh()
        _ = try await (one, two)

        XCTAssertEqual(calls.value, 1)
    }

    func testRefreshIfStaleCapturesOnlyWhenRcFilesChanged() async throws {
        let temp = try TempDirectory()
        try temp.write("home/.zshrc", "export A=1")
        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_000)
        let calls = LockedValue(0)
        let store = try makeStore(temp, variables: first, calls: calls)
        _ = await store.current()

        await store.refreshIfStale()
        XCTAssertEqual(calls.value, 1)

        try temp.setModificationDate("home/.zshrc", secondsSince1970: 1_700_000_500)
        await store.refreshIfStale()
        XCTAssertEqual(calls.value, 2)
    }

    func testExplicitRefreshAlwaysCaptures() async throws {
        let temp = try TempDirectory()
        let calls = LockedValue(0)
        let store = try makeStore(temp, variables: first, calls: calls)
        _ = await store.current()
        try await store.refresh()
        XCTAssertEqual(calls.value, 2)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter EnvironmentStoreTests`
Expected: build failure, `cannot find 'EnvironmentStore' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Environment/EnvironmentStore.swift`:

```swift
import Foundation

struct EnvironmentCacheFile: Codable, Equatable {
    let rcFiles: [RCFileStamp]
    let variables: [String: String]
}

public actor EnvironmentStore {
    typealias Capturer = @Sendable (String, Duration) async throws -> [String: String]

    private static let captureTimeout: Duration = .seconds(10)

    private let cacheURL: URL
    private let home: URL
    private let shell: String
    private let timeout: Duration
    private let baseEnvironment: [String: String]
    private let capturer: Capturer
    private var cached: [String: String]?
    private var cachedStamps: [RCFileStamp]?
    private var inflight: Task<Void, Error>?

    public private(set) var lastCaptureDuration: Duration?

    public init(cacheURL: URL, home: URL, shell: String) {
        self.cacheURL = cacheURL
        self.home = home
        self.shell = shell
        self.timeout = Self.captureTimeout
        self.baseEnvironment = ProcessInfo.processInfo.environment
        self.capturer = { shell, timeout in
            try await ShellEnvironmentCapture.capture(shell: shell, timeout: timeout)
        }
    }

    init(
        cacheURL: URL,
        home: URL,
        shell: String,
        timeout: Duration,
        baseEnvironment: [String: String],
        capturer: @escaping Capturer
    ) {
        self.cacheURL = cacheURL
        self.home = home
        self.shell = shell
        self.timeout = timeout
        self.baseEnvironment = baseEnvironment
        self.capturer = capturer
    }

    public func current() async -> [String: String] {
        if let cached { return cached }
        if let file = loadCacheFile() {
            cached = file.variables
            cachedStamps = file.rcFiles
            if file.rcFiles != RCFileStamps.current(home: home) {
                startBackgroundRefresh()
            }
            return file.variables
        }
        _ = try? await refresh()
        if let cached { return cached }
        let fallback = EnvironmentFallback.environment(base: baseEnvironment, home: home)
        cached = fallback
        return fallback
    }

    public func refresh() async throws {
        if let running = inflight {
            try await running.value
            return
        }
        let task = Task { try await performCapture() }
        inflight = task
        defer { inflight = nil }
        try await task.value
    }

    public func refreshIfStale() async {
        guard cachedStamps != RCFileStamps.current(home: home) else { return }
        _ = try? await refresh()
    }

    private func startBackgroundRefresh() {
        Task(priority: .utility) { [weak self] in
            _ = try? await self?.refresh()
        }
    }

    private func performCapture() async throws {
        let stamps = RCFileStamps.current(home: home)
        let clock = ContinuousClock()
        let start = clock.now
        let variables = try await capturer(shell, timeout)
        lastCaptureDuration = start.duration(to: clock.now)
        cached = variables
        cachedStamps = stamps
        storeCacheFile(EnvironmentCacheFile(rcFiles: stamps, variables: variables))
    }

    private func loadCacheFile() -> EnvironmentCacheFile? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        return try? JSONDecoder().decode(EnvironmentCacheFile.self, from: data)
    }

    private func storeCacheFile(_ file: EnvironmentCacheFile) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(file) else { return }
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: cacheURL, options: .atomic)
    }
}
```

The cache write is best effort on purpose: a read-only disk must not break a run; the next launch simply captures again.

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter EnvironmentStoreTests`
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Environment/EnvironmentStore.swift Tests/LaunchdotCoreTests/EnvironmentStoreTests.swift
git commit -m "feat(env): serve a disk-cached environment refreshed in the background"
```

---

### Task 5: Gradle `productFlavors` parser

Reads flavor names from `android/app/build.gradle` (Groovy) or `build.gradle.kts` (Kotlin). It is a scanner, not a Gradle evaluator: it finds the `productFlavors { … }` block, then collects the headers of the blocks that sit directly inside it, accepting `dev {` (Groovy) and `create("dev") {` / `register("dev") {` / `maybeCreate("dev") {` (Kotlin DSL and Groovy).

**Files:**
- Create: `Sources/LaunchdotCore/Flutter/GradleFlavorParser.swift`
- Test: `Tests/LaunchdotCoreTests/GradleFlavorParserTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/GradleFlavorParserTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class GradleFlavorParserTests: XCTestCase {
    func testGroovyFlavorsWithNestedBlocksAndComments() {
        let source = """
        android {
            flavorDimensions "env"
            productFlavors {
                dev {
                    dimension "env"
                    applicationIdSuffix ".dev"
                    resValue "string", "app_name", "App Dev"
                }
                stage {
                    dimension "env"
                }
                // legacy {
                /* old {
                } */
                prod { dimension "env" }
            }
            buildTypes {
                release { minifyEnabled false }
            }
        }
        """
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev", "stage", "prod"])
    }

    func testKotlinCreateAndRegister() {
        let source = """
        android {
            productFlavors {
                create("dev") { dimension = "env" }
                register("stage") {
                    dimension = "env"
                }
                maybeCreate('prod').apply { }
            }
        }
        """
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev", "stage"])
    }

    func testNoProductFlavorsBlock() {
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: "android { defaultConfig { applicationId \"x\" } }"), [])
    }

    func testCommentedOutProductFlavorsBlock() {
        let source = """
        android {
            // productFlavors {
            //     dev { }
            // }
        }
        """
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), [])
    }

    func testUrlInsideStringIsNotTreatedAsComment() {
        let source = """
        android {
            productFlavors {
                dev {
                    buildConfigField "String", "API", "\\"https://api.dev\\""
                }
                prod { }
            }
        }
        """
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev", "prod"])
    }

    func testDuplicateNamesAreReportedOnce() {
        let source = "android { productFlavors { dev { } dev { } } }"
        XCTAssertEqual(GradleFlavorParser.flavorNames(in: source), ["dev"])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter GradleFlavorParserTests`
Expected: build failure, `cannot find 'GradleFlavorParser' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Flutter/GradleFlavorParser.swift`:

```swift
import Foundation

enum GradleFlavorParser {
    private static let blockName = "productFlavors"
    private static let creatorFunctions = ["create", "register", "maybeCreate"]

    static func flavorNames(in source: String) -> [String] {
        let text = strippingComments(from: source)
        guard let body = productFlavorsBody(in: text) else { return [] }
        var seen = Set<String>()
        return topLevelHeaders(in: body)
            .compactMap(flavorName(fromHeader:))
            .filter { seen.insert($0).inserted }
    }

    private static func strippingComments(from source: String) -> [Character] {
        let characters = Array(source)
        var result: [Character] = []
        var index = 0
        while index < characters.count {
            let current = characters[index]
            let next: Character? = index + 1 < characters.count ? characters[index + 1] : nil
            if current == "/", next == "/", result.last != ":" {
                while index < characters.count, characters[index] != "\n" {
                    index += 1
                }
            } else if current == "/", next == "*" {
                index += 2
                while index + 1 < characters.count, !(characters[index] == "*" && characters[index + 1] == "/") {
                    index += 1
                }
                index += 2
            } else {
                result.append(current)
                index += 1
            }
        }
        return result
    }

    private static func productFlavorsBody(in text: [Character]) -> [Character]? {
        let needle = Array(blockName)
        var searchStart = 0
        while let start = firstIndex(of: needle, in: text, from: searchStart) {
            var cursor = start + needle.count
            while cursor < text.count, text[cursor].isWhitespace {
                cursor += 1
            }
            if cursor < text.count, text[cursor] == "{" {
                return matchedBody(in: text, openingBraceAt: cursor)
            }
            searchStart = start + needle.count
        }
        return nil
    }

    private static func firstIndex(of needle: [Character], in text: [Character], from start: Int) -> Int? {
        var index = start
        while index + needle.count <= text.count {
            if Array(text[index..<index + needle.count]) == needle {
                return index
            }
            index += 1
        }
        return nil
    }

    private static func matchedBody(in text: [Character], openingBraceAt opening: Int) -> [Character]? {
        var depth = 0
        for index in opening..<text.count {
            if text[index] == "{" {
                depth += 1
            } else if text[index] == "}" {
                depth -= 1
                if depth == 0 {
                    return Array(text[(opening + 1)..<index])
                }
            }
        }
        return nil
    }

    private static func topLevelHeaders(in body: [Character]) -> [String] {
        var headers: [String] = []
        var depth = 0
        var pending = ""
        for character in body {
            switch character {
            case "{":
                if depth == 0 {
                    headers.append(pending.trimmingCharacters(in: .whitespacesAndNewlines))
                    pending = ""
                }
                depth += 1
            case "}":
                depth -= 1
                if depth == 0 {
                    pending = ""
                }
            case "\n":
                if depth == 0 {
                    pending = ""
                }
            default:
                if depth == 0 {
                    pending.append(character)
                }
            }
        }
        return headers
    }

    private static func flavorName(fromHeader header: String) -> String? {
        if isIdentifier(header) {
            return header
        }
        for creator in creatorFunctions {
            guard header.hasPrefix(creator + "("), header.hasSuffix(")") else { continue }
            let argument = header.dropFirst(creator.count + 1).dropLast().trimmingCharacters(in: .whitespaces)
            if argument.count >= 3,
               let quote = argument.first,
               quote == "\"" || quote == "'",
               argument.last == quote {
                return String(argument.dropFirst().dropLast())
            }
        }
        return nil
    }

    private static func isIdentifier(_ text: String) -> Bool {
        guard let first = text.first, first.isLetter || first == "_" else { return false }
        return text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter GradleFlavorParserTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Flutter/GradleFlavorParser.swift Tests/LaunchdotCoreTests/GradleFlavorParserTests.swift
git commit -m "feat(flutter): read Android productFlavors from Gradle files"
```

---

### Task 6: Flutter detection and the detector protocol

Rules (spec §4.3): the root has `pubspec.yaml` with a `flutter` dependency; targets come from `lib/main_<name>.dart` files and Android `productFlavors`; a `default` target for `lib/main.dart` when no flavors exist; fvm when `.fvmrc` exists.

Target rules, in order:
1. `default` (entry `nil`, so `flutter run` uses `lib/main.dart`) when `lib/main.dart` exists and there are no flavors.
2. One target per `lib/main_<name>.dart`, sorted by name; flavor = `<name>` when Gradle declares a flavor of that name, else `nil`.
3. One flavor-only target per Gradle flavor without a matching entry file, in Gradle order (entry `nil`).
4. If nothing matched, a single `default` target, so a detected project is always runnable.

**Files:**
- Create: `Sources/LaunchdotCore/Config/DetectedProject.swift`
- Create: `Sources/LaunchdotCore/Flutter/PubspecManifest.swift`
- Create: `Sources/LaunchdotCore/Flutter/FVMResolver.swift`
- Create: `Sources/LaunchdotCore/Flutter/FlutterProjectDetector.swift`
- Create: `Sources/LaunchdotCore/Flutter/FlutterProvider+Detection.swift`
- Test: `Tests/LaunchdotCoreTests/FlutterProjectDetectorTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/FlutterProjectDetectorTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

extension TempDirectory {
    static let flutterPubspec = """
    name: demo
    description: demo app
    environment:
      sdk: ">=3.0.0 <4.0.0"
    dependencies:
      flutter:
        sdk: flutter
      cupertino_icons: ^1.0.2
      remote_package:
        git:
          url: https://example.com/x.git
    dev_dependencies:
      flutter_test:
        sdk: flutter
    flutter:
      uses-material-design: true
    """

    static let dartOnlyPubspec = """
    name: cli_tool
    environment:
      sdk: ">=3.0.0 <4.0.0"
    dependencies:
      args: ^2.4.0
      path:
    """

    @discardableResult
    func flutterProject(
        _ relative: String,
        mains: [String] = ["lib/main.dart"],
        gradleFlavors: [String] = []
    ) throws -> URL {
        let root = try makeDirectory(relative)
        try write("\(relative)/pubspec.yaml", Self.flutterPubspec)
        for main in mains {
            try write("\(relative)/\(main)", "void main() {}")
        }
        if !gradleFlavors.isEmpty {
            let blocks = gradleFlavors.map { "\($0) { dimension \"env\" }" }.joined(separator: "\n        ")
            try write(
                "\(relative)/android/app/build.gradle",
                "android {\n    productFlavors {\n        \(blocks)\n    }\n}\n"
            )
        }
        return root
    }
}

final class FlutterProjectDetectorTests: XCTestCase {
    private let detector = FlutterProjectDetector()

    func testFolderWithoutPubspecIsNotAProject() throws {
        let temp = try TempDirectory()
        XCTAssertNil(detector.detect(at: temp.url))
    }

    func testDartOnlyPubspecIsNotAFlutterProject() throws {
        let temp = try TempDirectory()
        try temp.write("pubspec.yaml", TempDirectory.dartOnlyPubspec)
        XCTAssertNil(detector.detect(at: temp.url))
    }

    func testBrokenPubspecIsNotAFlutterProject() throws {
        let temp = try TempDirectory()
        try temp.write("pubspec.yaml", "dependencies: [")
        XCTAssertNil(detector.detect(at: temp.url))
    }

    func testPlainFlutterProjectGetsDefaultTarget() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("my_app")

        let detected = try XCTUnwrap(detector.detect(at: root))

        XCTAssertEqual(detected.project.name, "my_app")
        XCTAssertEqual(detected.project.root, root)
        XCTAssertEqual(detected.project.provider, .flutter)
        XCTAssertNil(detected.project.workingDirectory)
        XCTAssertFalse(detected.project.usesFVM)
        XCTAssertEqual(detected.source, .detected)
        XCTAssertEqual(detected.targets, [Target(name: "default")])
    }

    func testEntriesAndFlavorsBecomeTargets() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject(
            "isa",
            mains: ["lib/main_stage.dart", "lib/main_dev.dart", "lib/main.dart"],
            gradleFlavors: ["dev", "stage", "prod"]
        )

        let detected = try XCTUnwrap(detector.detect(at: root))

        XCTAssertEqual(detected.targets, [
            Target(name: "dev", flavor: "dev", entry: "lib/main_dev.dart"),
            Target(name: "stage", flavor: "stage", entry: "lib/main_stage.dart"),
            Target(name: "prod", flavor: "prod")
        ])
    }

    func testEntriesWithoutFlavorsKeepDefaultAndHaveNoFlavor() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("app", mains: ["lib/main.dart", "lib/main_demo.dart"])

        let detected = try XCTUnwrap(detector.detect(at: root))

        XCTAssertEqual(detected.targets, [
            Target(name: "default"),
            Target(name: "demo", entry: "lib/main_demo.dart")
        ])
    }

    func testKotlinGradleFileIsRead() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("kts", mains: ["lib/main.dart"])
        try temp.write("kts/android/app/build.gradle.kts", "android { productFlavors { create(\"qa\") { } } }")

        let detected = try XCTUnwrap(detector.detect(at: root))

        XCTAssertEqual(detected.targets, [Target(name: "qa", flavor: "qa")])
    }

    func testProjectWithoutAnyEntryStillHasADefaultTarget() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("bare", mains: [])
        let detected = try XCTUnwrap(detector.detect(at: root))
        XCTAssertEqual(detected.targets, [Target(name: "default")])
    }

    func testFvmrcInRootEnablesFVM() throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("pinned")
        try temp.write("pinned/.fvmrc", "{\"flutter\": \"3.24.0\"}")
        XCTAssertTrue(try XCTUnwrap(detector.detect(at: root)).project.usesFVM)
    }

    func testFvmrcInParentFolderEnablesFVM() throws {
        let temp = try TempDirectory()
        try temp.write(".fvmrc", "{\"flutter\": \"3.24.0\"}")
        let root = try temp.flutterProject("packages/app")
        XCTAssertTrue(try XCTUnwrap(detector.detect(at: root)).project.usesFVM)
    }

    func testFlutterProviderIsAProjectDetector() async throws {
        let temp = try TempDirectory()
        let root = try temp.flutterProject("via_provider")
        let detector: any ProjectDetector = FlutterProvider(environment: [:])
        let detected = await detector.detect(at: root)
        XCTAssertEqual(detected?.project.name, "via_provider")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter FlutterProjectDetectorTests`
Expected: build failure, `cannot find 'FlutterProjectDetector' in scope`.

- [ ] **Step 3: Implement the shared types**

`Sources/LaunchdotCore/Config/DetectedProject.swift`:

```swift
import Foundation

public enum ConfigSource: String, Codable, Sendable {
    case detected
    case file
}

public struct DetectedProject: Hashable, Sendable, Codable {
    public let project: Project
    public let targets: [Target]
    public let source: ConfigSource

    public init(project: Project, targets: [Target], source: ConfigSource) {
        self.project = project
        self.targets = targets
        self.source = source
    }
}

extension DetectedProject: Identifiable {
    public var id: String { project.id }
}

public protocol ProjectDetector: Sendable {
    func detect(at root: URL) async -> DetectedProject?
}
```

- [ ] **Step 4: Implement the pubspec reader**

`Sources/LaunchdotCore/Flutter/PubspecManifest.swift`:

```swift
import Foundation
import Yams

struct PubspecDependency: Decodable {
    private enum CodingKeys: String, CodingKey {
        case sdk
    }

    let sdk: String?

    init(from decoder: Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        sdk = try? container?.decodeIfPresent(String.self, forKey: .sdk)
    }
}

struct PubspecManifest: Decodable {
    private static let flutterDependencyName = "flutter"

    let name: String?
    let dependencies: [String: PubspecDependency]?

    static func parse(_ text: String) -> PubspecManifest? {
        try? YAMLDecoder().decode(PubspecManifest.self, from: text)
    }

    var dependsOnFlutter: Bool {
        dependencies?[Self.flutterDependencyName] != nil
    }
}
```

- [ ] **Step 5: Implement the fvm lookup**

`Sources/LaunchdotCore/Flutter/FVMResolver.swift`:

```swift
import Foundation

enum FVMResolver {
    static let configFileName = ".fvmrc"
    private static let ancestorLevels = 4

    static func hasConfig(near directory: URL) -> Bool {
        var current = directory
        for _ in 0...ancestorLevels {
            if FileManager.default.fileExists(atPath: current.appendingPathComponent(configFileName).path) {
                return true
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path {
                return false
            }
            current = parent
        }
        return false
    }
}
```

- [ ] **Step 6: Implement the detector**

`Sources/LaunchdotCore/Flutter/FlutterProjectDetector.swift`:

```swift
import Foundation

public struct FlutterProjectDetector: Sendable {
    static let defaultTargetName = "default"
    private static let pubspecFileName = "pubspec.yaml"
    private static let libDirectory = "lib"
    private static let defaultEntryFileName = "main.dart"
    private static let entryPrefix = "main_"
    private static let entrySuffix = ".dart"
    private static let gradleFiles = ["android/app/build.gradle", "android/app/build.gradle.kts"]

    public init() {}

    public func detect(at root: URL) -> DetectedProject? {
        let pubspec = root.appendingPathComponent(Self.pubspecFileName)
        guard let text = try? String(contentsOf: pubspec, encoding: .utf8),
              let manifest = PubspecManifest.parse(text),
              manifest.dependsOnFlutter
        else { return nil }
        let project = Project(
            name: root.lastPathComponent,
            root: root,
            provider: .flutter,
            usesFVM: FVMResolver.hasConfig(near: root)
        )
        return DetectedProject(project: project, targets: targets(in: root), source: .detected)
    }

    func targets(in directory: URL) -> [Target] {
        let flavors = flavorNames(in: directory)
        let entries = entryNames(in: directory)
        var targets: [Target] = []
        if flavors.isEmpty, hasDefaultEntry(in: directory) {
            targets.append(Target(name: Self.defaultTargetName))
        }
        for name in entries {
            targets.append(Target(
                name: name,
                flavor: flavors.contains(name) ? name : nil,
                entry: "\(Self.libDirectory)/\(Self.entryPrefix)\(name)\(Self.entrySuffix)"
            ))
        }
        for flavor in flavors where !entries.contains(flavor) {
            targets.append(Target(name: flavor, flavor: flavor))
        }
        return targets.isEmpty ? [Target(name: Self.defaultTargetName)] : targets
    }

    private func hasDefaultEntry(in directory: URL) -> Bool {
        let entry = directory
            .appendingPathComponent(Self.libDirectory)
            .appendingPathComponent(Self.defaultEntryFileName)
        return FileManager.default.fileExists(atPath: entry.path)
    }

    private func entryNames(in directory: URL) -> [String] {
        let lib = directory.appendingPathComponent(Self.libDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: lib.path)) ?? []
        return files
            .compactMap { file -> String? in
                guard file.hasPrefix(Self.entryPrefix), file.hasSuffix(Self.entrySuffix) else { return nil }
                let name = String(file.dropFirst(Self.entryPrefix.count).dropLast(Self.entrySuffix.count))
                return name.isEmpty ? nil : name
            }
            .sorted()
    }

    private func flavorNames(in directory: URL) -> [String] {
        var names: [String] = []
        for gradleFile in Self.gradleFiles {
            let url = directory.appendingPathComponent(gradleFile)
            guard let source = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for name in GradleFlavorParser.flavorNames(in: source) where !names.contains(name) {
                names.append(name)
            }
        }
        return names
    }
}
```

- [ ] **Step 7: Make `FlutterProvider` a `ProjectDetector`**

`Sources/LaunchdotCore/Flutter/FlutterProvider+Detection.swift`:

```swift
import Foundation

extension FlutterProvider: ProjectDetector {
    public func detect(at root: URL) async -> DetectedProject? {
        FlutterProjectDetector().detect(at: root)
    }
}
```

`Provider` (Plan 01) is unchanged; no Plan 01 fake or call site needs an update. `FakeProvider` does not conform to `ProjectDetector`.

- [ ] **Step 8: Run the test to verify it passes**

Run: `swift test --filter FlutterProjectDetectorTests`
Expected: `Executed 11 tests, with 0 failures`.

- [ ] **Step 9: Commit**

```bash
git add Sources/LaunchdotCore/Config/DetectedProject.swift Sources/LaunchdotCore/Flutter Tests/LaunchdotCoreTests/FlutterProjectDetectorTests.swift
git commit -m "feat(flutter): detect Flutter projects, targets, flavors and fvm"
```

---

### Task 7: `.launchdot.yml` parsing and merge

Shape (spec §4.5): either a single project block at the top level, or a `projects:` list of blocks that each carry a `name`. Fields: `name`, `provider` (default `flutter`), `cwd`, `fvm` (`auto` | `true` | `false`, default `auto`), `web.port`, `targets` (kept in file order). Target fields: `flavor`, `entry`, `defines`, `args`, `webPort`. Unknown keys are ignored on purpose: `provider: command` blocks carry `run`, `devices`, `keys`… that Plan 09 decodes itself from the same file.

Merge: targets declared in the file win; if the block declares none and the provider is Flutter, targets come from `FlutterProjectDetector` run in the block's directory; `web.port` fills `webPort` of every target that has none. An empty or comment-only file is a valid marker: one Flutter block, fully auto-detected.

**Files:**
- Create: `Sources/LaunchdotCore/Config/LaunchdotConfig.swift`
- Create: `Sources/LaunchdotCore/Config/ConfigLoader.swift`
- Test: `Tests/LaunchdotCoreTests/ConfigLoaderTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/ConfigLoaderTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ConfigLoaderTests: XCTestCase {
    private let isaExample = """
    provider: flutter
    cwd: packages/app
    fvm: auto
    web:
      port: 8080
    targets:
      dev:   { flavor: dev,   entry: lib/main_dev.dart }
      stage: { flavor: stage, entry: lib/main_stage.dart }
      prod:  { flavor: prod,  entry: lib/main_prod.dart }
      field: { flavor: dev,   entry: lib/main_dev.dart, defines: { ISA_FIELD_LOG: "true" } }
    """

    private func load(_ yaml: String, in temp: TempDirectory) throws -> [DetectedProject] {
        try temp.write(ConfigLoader.fileName, yaml)
        let config = try XCTUnwrap(try ConfigLoader.load(at: temp.url))
        return ConfigLoader.projects(from: config, root: temp.url)
    }

    func testMissingFileYieldsNil() throws {
        let temp = try TempDirectory()
        XCTAssertNil(try ConfigLoader.load(at: temp.url))
    }

    func testSpecExampleKeepsTargetOrderAndAppliesWebPort() throws {
        let temp = try TempDirectory()

        let projects = try load(isaExample, in: temp)

        XCTAssertEqual(projects.count, 1)
        let detected = projects[0]
        XCTAssertEqual(detected.source, .file)
        XCTAssertEqual(detected.project.name, temp.url.lastPathComponent)
        XCTAssertEqual(detected.project.root, temp.url)
        XCTAssertEqual(detected.project.workingDirectory, "packages/app")
        XCTAssertEqual(detected.project.provider, .flutter)
        XCTAssertFalse(detected.project.usesFVM)
        XCTAssertEqual(detected.targets.map(\.name), ["dev", "stage", "prod", "field"])
        XCTAssertEqual(detected.targets[0], Target(name: "dev", flavor: "dev", entry: "lib/main_dev.dart", webPort: 8080))
        XCTAssertEqual(detected.targets[3].defines, ["ISA_FIELD_LOG": "true"])
        XCTAssertEqual(detected.targets[3].flavor, "dev")
    }

    func testFvmAutoLooksForFvmrcInRootAndRunDirectory() throws {
        let temp = try TempDirectory()
        try temp.write(".fvmrc", "{}")
        XCTAssertTrue(try load(isaExample, in: temp)[0].project.usesFVM)
    }

    func testExplicitFvmSettingsOverrideDetection() throws {
        let temp = try TempDirectory()
        try temp.write(".fvmrc", "{}")
        XCTAssertFalse(try load("fvm: false", in: temp)[0].project.usesFVM)
        XCTAssertTrue(try load("fvm: true", in: temp)[0].project.usesFVM)
    }

    func testMultiProjectList() throws {
        let temp = try TempDirectory()
        let yaml = """
        projects:
          - name: app
            cwd: packages/app
            targets:
              dev: { flavor: dev }
          - name: admin
            cwd: ./packages/admin/
            fvm: true
        """

        let projects = try load(yaml, in: temp)

        XCTAssertEqual(projects.map(\.project.name), ["app", "admin"])
        XCTAssertEqual(projects[1].project.workingDirectory, "packages/admin")
        XCTAssertTrue(projects[1].project.usesFVM)
        XCTAssertEqual(projects[0].targets, [Target(name: "dev", flavor: "dev")])
        XCTAssertNotEqual(projects[0].project.id, projects[1].project.id)
    }

    func testProjectInListWithoutNameIsRejected() throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "projects:\n  - cwd: packages/app\n")
        XCTAssertThrowsError(try ConfigLoader.load(at: temp.url)) { error in
            guard case ConfigError.invalid = error else { return XCTFail("unexpected error \(error)") }
        }
    }

    func testBlockWithoutTargetsFallsBackToFlutterDetectionInItsDirectory() throws {
        let temp = try TempDirectory()
        try temp.flutterProject("packages/app", mains: ["lib/main_dev.dart"], gradleFlavors: ["dev", "prod"])

        let projects = try load("cwd: packages/app\nweb:\n  port: 9000\n", in: temp)

        XCTAssertEqual(projects[0].targets, [
            Target(name: "dev", flavor: "dev", entry: "lib/main_dev.dart", webPort: 9000),
            Target(name: "prod", flavor: "prod", webPort: 9000)
        ])
    }

    func testTargetLevelWebPortWinsOverProjectLevel() throws {
        let temp = try TempDirectory()
        let yaml = """
        web:
          port: 8080
        targets:
          a: { }
          b: { webPort: 9090 }
        """
        let projects = try load(yaml, in: temp)
        XCTAssertEqual(projects[0].targets.map(\.webPort), [8080, 9090])
    }

    func testEmptyAndCommentOnlyFilesAreAutoDetectedMarkers() throws {
        let temp = try TempDirectory()
        try temp.flutterProject("", mains: ["lib/main.dart"])
        for content in ["", "# nothing yet\n\n"] {
            let projects = try load(content, in: temp)
            XCTAssertEqual(projects.count, 1)
            XCTAssertEqual(projects[0].targets, [Target(name: "default")])
            XCTAssertEqual(projects[0].source, .file)
        }
    }

    func testUnquotedScalarsInDefinesBecomeStrings() throws {
        let temp = try TempDirectory()
        let yaml = """
        targets:
          t:
            defines: { ENABLED: true, PORT: 8080 }
            args: [--no-pub, --verbose]
        """
        let target = try load(yaml, in: temp)[0].targets[0]
        XCTAssertEqual(target.defines, ["ENABLED": "true", "PORT": "8080"])
        XCTAssertEqual(target.extraArguments, ["--no-pub", "--verbose"])
    }

    func testCommandProviderBlockIgnoresItsOwnKeys() throws {
        let temp = try TempDirectory()
        let yaml = """
        provider: command
        run: "npx expo run:ios --device {device}"
        devices: "xcrun simctl list devices booted -j"
        devicesFormat: simctl-json
        keys:
          reload: "r"
        """
        let detected = try load(yaml, in: temp)[0]
        XCTAssertEqual(detected.project.provider, .command)
        XCTAssertEqual(detected.targets, [Target(name: "default")])
    }

    func testInvalidYamlThrowsConfigError() throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "targets: [")
        XCTAssertThrowsError(try ConfigLoader.load(at: temp.url)) { error in
            guard case ConfigError.invalid(let path, _) = error else { return XCTFail("unexpected error \(error)") }
            XCTAssertTrue(path.hasSuffix(ConfigLoader.fileName))
        }
    }

    func testUnknownProviderThrows() throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "provider: gradle\n")
        XCTAssertThrowsError(try ConfigLoader.load(at: temp.url))
    }

    func testInvalidFvmValueThrows() throws {
        let temp = try TempDirectory()
        try temp.write(ConfigLoader.fileName, "fvm: sometimes\n")
        XCTAssertThrowsError(try ConfigLoader.load(at: temp.url))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ConfigLoaderTests`
Expected: build failure, `cannot find 'ConfigLoader' in scope`.

- [ ] **Step 3: Implement the typed config**

`Sources/LaunchdotCore/Config/LaunchdotConfig.swift`:

```swift
import Foundation

public enum FVMSetting: Decodable, Equatable, Sendable {
    case auto
    case enabled
    case disabled

    private enum Keyword: String {
        case auto
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let flag = try? container.decode(Bool.self) {
            self = flag ? .enabled : .disabled
            return
        }
        let text = try container.decode(String.self)
        guard Keyword(rawValue: text) != nil else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "fvm must be auto, true or false")
        }
        self = .auto
    }
}

public struct WebBlock: Decodable, Equatable, Sendable {
    public let port: Int?

    public init(port: Int? = nil) {
        self.port = port
    }
}

public struct TargetBlock: Decodable, Equatable, Sendable {
    public let flavor: String?
    public let entry: String?
    public let defines: [String: String]?
    public let args: [String]?
    public let webPort: Int?

    public init(
        flavor: String? = nil,
        entry: String? = nil,
        defines: [String: String]? = nil,
        args: [String]? = nil,
        webPort: Int? = nil
    ) {
        self.flavor = flavor
        self.entry = entry
        self.defines = defines
        self.args = args
        self.webPort = webPort
    }
}

public struct NamedTargetBlock: Equatable, Sendable {
    public let name: String
    public let block: TargetBlock

    public init(name: String, block: TargetBlock) {
        self.name = name
        self.block = block
    }
}

private struct DynamicKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        return nil
    }
}

private struct TargetBlockList: Decodable {
    let entries: [NamedTargetBlock]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicKey.self)
        entries = try container.allKeys.map { key in
            let block = try container.decodeIfPresent(TargetBlock.self, forKey: key) ?? TargetBlock()
            return NamedTargetBlock(name: key.stringValue, block: block)
        }
    }
}

public struct ProjectBlock: Decodable, Equatable, Sendable {
    public let name: String?
    public let provider: ProviderKind?
    public let cwd: String?
    public let fvm: FVMSetting?
    public let web: WebBlock?
    public let targets: [NamedTargetBlock]

    private enum CodingKeys: String, CodingKey {
        case name, provider, cwd, fvm, web, targets
    }

    public init(
        name: String? = nil,
        provider: ProviderKind? = nil,
        cwd: String? = nil,
        fvm: FVMSetting? = nil,
        web: WebBlock? = nil,
        targets: [NamedTargetBlock] = []
    ) {
        self.name = name
        self.provider = provider
        self.cwd = cwd
        self.fvm = fvm
        self.web = web
        self.targets = targets
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        provider = try container.decodeIfPresent(ProviderKind.self, forKey: .provider)
        cwd = try container.decodeIfPresent(String.self, forKey: .cwd)
        fvm = try container.decodeIfPresent(FVMSetting.self, forKey: .fvm)
        web = try container.decodeIfPresent(WebBlock.self, forKey: .web)
        targets = try container.decodeIfPresent(TargetBlockList.self, forKey: .targets)?.entries ?? []
    }
}

public struct LaunchdotConfig: Decodable, Sendable {
    public let blocks: [ProjectBlock]

    private enum CodingKeys: String, CodingKey {
        case projects
    }

    public init(blocks: [ProjectBlock]) {
        self.blocks = blocks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.contains(.projects) else {
            blocks = [try ProjectBlock(from: decoder)]
            return
        }
        let listed = try container.decode([ProjectBlock].self, forKey: .projects)
        guard listed.allSatisfy({ $0.name != nil }) else {
            throw DecodingError.dataCorruptedError(
                forKey: .projects,
                in: container,
                debugDescription: "every entry of projects needs a name"
            )
        }
        blocks = listed
    }
}
```

- [ ] **Step 4: Implement the loader**

`Sources/LaunchdotCore/Config/ConfigLoader.swift`:

```swift
import Foundation
import Yams

public enum ConfigError: Error, Equatable, LocalizedError {
    case unreadable(path: String)
    case invalid(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let path):
            return "Cannot read \(path)"
        case .invalid(let path, let reason):
            return "Invalid \(path): \(reason)"
        }
    }
}

public enum ConfigLoader {
    public static let fileName = ".launchdot.yml"
    private static let commentPrefix = "#"

    public static func load(at root: URL) throws -> LaunchdotConfig? {
        let file = root.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            throw ConfigError.unreadable(path: file.path)
        }
        if hasNoContent(text) {
            return LaunchdotConfig(blocks: [ProjectBlock()])
        }
        do {
            return try YAMLDecoder().decode(LaunchdotConfig.self, from: text)
        } catch {
            throw ConfigError.invalid(path: file.path, reason: String(describing: error))
        }
    }

    public static func projects(from config: LaunchdotConfig, root: URL) -> [DetectedProject] {
        config.blocks.map { detectedProject(from: $0, root: root) }
    }

    private static func hasNoContent(_ text: String) -> Bool {
        text.split(separator: "\n", omittingEmptySubsequences: true).allSatisfy { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty || trimmed.hasPrefix(commentPrefix)
        }
    }

    private static func detectedProject(from block: ProjectBlock, root: URL) -> DetectedProject {
        let provider = block.provider ?? .flutter
        let workingDirectory = normalizedWorkingDirectory(block.cwd)
        let runDirectory = workingDirectory.map { root.appendingPathComponent($0, isDirectory: true) } ?? root
        let project = Project(
            name: block.name ?? root.lastPathComponent,
            root: root,
            workingDirectory: workingDirectory,
            provider: provider,
            usesFVM: usesFVM(block.fvm ?? .auto, root: root, runDirectory: runDirectory)
        )
        let targets = resolvedTargets(for: block, provider: provider, runDirectory: runDirectory)
        return DetectedProject(project: project, targets: targets, source: .file)
    }

    private static func normalizedWorkingDirectory(_ cwd: String?) -> String? {
        guard var path = cwd?.trimmingCharacters(in: .whitespaces) else { return nil }
        while path.hasPrefix("./") {
            path.removeFirst(2)
        }
        while path.hasSuffix("/") {
            path.removeLast()
        }
        return path.isEmpty || path == "." ? nil : path
    }

    private static func usesFVM(_ setting: FVMSetting, root: URL, runDirectory: URL) -> Bool {
        switch setting {
        case .enabled:
            return true
        case .disabled:
            return false
        case .auto:
            return FVMResolver.hasConfig(near: runDirectory) || FVMResolver.hasConfig(near: root)
        }
    }

    private static func resolvedTargets(for block: ProjectBlock, provider: ProviderKind, runDirectory: URL) -> [Target] {
        let projectWebPort = block.web?.port
        if !block.targets.isEmpty {
            return block.targets.map { named in
                Target(
                    name: named.name,
                    flavor: named.block.flavor,
                    entry: named.block.entry,
                    defines: named.block.defines ?? [:],
                    extraArguments: named.block.args ?? [],
                    webPort: named.block.webPort ?? projectWebPort
                )
            }
        }
        switch provider {
        case .flutter:
            return FlutterProjectDetector().targets(in: runDirectory).map { $0.defaultingWebPort(to: projectWebPort) }
        case .command:
            return [Target(name: FlutterProjectDetector.defaultTargetName, webPort: projectWebPort)]
        }
    }
}

extension Target {
    fileprivate func defaultingWebPort(to port: Int?) -> Target {
        guard webPort == nil, let port else { return self }
        return Target(name: name, flavor: flavor, entry: entry, defines: defines, extraArguments: extraArguments, webPort: port)
    }
}
```

`switch provider` is exhaustive over Plan 01's `ProviderKind` (`flutter`, `command`). If a later plan adds a case, the compiler flags this switch.

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter ConfigLoaderTests`
Expected: `Executed 14 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Config/LaunchdotConfig.swift Sources/LaunchdotCore/Config/ConfigLoader.swift Tests/LaunchdotCoreTests/ConfigLoaderTests.swift
git commit -m "feat(config): parse .launchdot.yml into projects and targets"
```

---

### Task 8: ProjectScanner

Spec §4.6 and §11.7: depth-limited (root is depth 0), skips `node_modules`, `build`, `.dart_tool`, `Pods`, `.git` (hidden folders are skipped as a class), never follows symlinks, finds any folder with `.launchdot.yml` plus anything a detector recognizes. A folder recognized as a project is not descended into, otherwise every Flutter package of a monorepo and every plugin `example/` would show up as its own project. A broken `.launchdot.yml` is reported as a `ConfigFailure` instead of being swallowed.

**Files:**
- Create: `Sources/LaunchdotCore/Discovery/ProjectScanner.swift`
- Create: `Tests/LaunchdotCoreTests/Support/MarkerDetector.swift`
- Test: `Tests/LaunchdotCoreTests/ProjectScannerTests.swift`

- [ ] **Step 1: Write the test support detector**

`Tests/LaunchdotCoreTests/Support/MarkerDetector.swift`:

```swift
import Foundation
@testable import LaunchdotCore

struct MarkerDetector: ProjectDetector {
    static let markerFileName = "marker.txt"

    func detect(at root: URL) async -> DetectedProject? {
        let marker = root.appendingPathComponent(Self.markerFileName)
        guard FileManager.default.fileExists(atPath: marker.path) else { return nil }
        return DetectedProject(
            project: Project(name: root.lastPathComponent, root: root),
            targets: [Target(name: "default")],
            source: .detected
        )
    }
}

extension TempDirectory {
    @discardableResult
    func marker(_ relative: String) throws -> URL {
        try write("\(relative)/\(MarkerDetector.markerFileName)")
        return path(relative)
    }
}
```

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/ProjectScannerTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ProjectScannerTests: XCTestCase {
    private let scanner = ProjectScanner(detectors: [MarkerDetector()])

    private func names(_ results: [FolderResult]) -> [String] {
        results.flatMap(\.projects).map(\.project.name).sorted()
    }

    func testFindsProjectsAtDifferentDepths() async throws {
        let temp = try TempDirectory()
        try temp.marker("a")
        try temp.marker("group/b")
        try temp.marker("group/deeper/c")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(names(results), ["a", "b", "c"])
    }

    func testRootItselfCanBeAProject() async throws {
        let temp = try TempDirectory()
        try temp.write(MarkerDetector.markerFileName)
        let results = await scanner.scan(root: temp.url, maxDepth: 4)
        XCTAssertEqual(results.map(\.folder.path), [temp.url.path])
    }

    func testRespectsDepthLimit() async throws {
        let temp = try TempDirectory()
        try temp.marker("l1/l2/l3/l4")
        try temp.marker("l1/l2/l3/l4x/l5")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(names(results), ["l4"])
    }

    func testSkipsHeavyFoldersAndHiddenFolders() async throws {
        let temp = try TempDirectory()
        try temp.marker("keep")
        for skipped in ["node_modules/x", "build/x", ".dart_tool/x", "Pods/x", ".git/x", ".hidden/x", "keep2/node_modules/x"] {
            try temp.marker(skipped)
        }
        try temp.marker("keep2")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(names(results), ["keep", "keep2"])
    }

    func testDoesNotDescendIntoProjects() async throws {
        let temp = try TempDirectory()
        try temp.marker("outer")
        try temp.marker("outer/example")
        let results = await scanner.scan(root: temp.url, maxDepth: 4)
        XCTAssertEqual(names(results), ["outer"])
    }

    func testDoesNotFollowSymbolicLinks() async throws {
        let outside = try TempDirectory()
        try outside.marker("real")
        let temp = try TempDirectory()
        try temp.makeSymbolicLink("link", to: outside.url)
        try temp.makeSymbolicLink("direct", to: outside.path("real"))

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(results.count, 0)
    }

    func testFolderWithConfigIsAProjectEvenWithoutADetectorMatch() async throws {
        let temp = try TempDirectory()
        try temp.write("tool/\(ConfigLoader.fileName)", "provider: command\nrun: make\n")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].projects.first?.source, .file)
        XCTAssertEqual(results[0].projects.first?.project.provider, .command)
    }

    func testMultiProjectConfigYieldsOneResultWithSeveralProjects() async throws {
        let temp = try TempDirectory()
        try temp.write("mono/\(ConfigLoader.fileName)", "projects:\n  - name: one\n  - name: two\n    cwd: sub\n")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].projects.map(\.project.name), ["one", "two"])
    }

    func testBrokenConfigIsReportedAsFailure() async throws {
        let temp = try TempDirectory()
        try temp.write("broken/\(ConfigLoader.fileName)", "targets: [")

        let results = await scanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(results[0].projects.isEmpty)
        XCTAssertEqual(results[0].failure?.folder.path, temp.path("broken").path)
        XCTAssertFalse(results[0].failure?.message.isEmpty ?? true)
    }

    func testMissingRootYieldsNothing() async throws {
        let temp = try TempDirectory()
        let results = await scanner.scan(root: temp.path("does-not-exist"), maxDepth: 4)
        XCTAssertEqual(results.count, 0)
    }

    func testDetectsFlutterProjectsThroughFlutterProvider() async throws {
        let temp = try TempDirectory()
        try temp.flutterProject("apps/real")
        try temp.write("apps/dart_only/pubspec.yaml", TempDirectory.dartOnlyPubspec)
        let flutterScanner = ProjectScanner(detectors: [FlutterProvider(environment: [:])])

        let results = await flutterScanner.scan(root: temp.url, maxDepth: 4)

        XCTAssertEqual(names(results), ["real"])
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter ProjectScannerTests`
Expected: build failure, `cannot find 'ProjectScanner' in scope`.

- [ ] **Step 4: Implement**

`Sources/LaunchdotCore/Discovery/ProjectScanner.swift`:

```swift
import Foundation

public struct ConfigFailure: Hashable, Sendable {
    public let folder: URL
    public let message: String

    public init(folder: URL, message: String) {
        self.folder = folder
        self.message = message
    }
}

struct FolderResult: Sendable {
    let folder: URL
    let projects: [DetectedProject]
    let failure: ConfigFailure?
}

struct ProjectScanner: Sendable {
    static let skippedFolderNames: Set<String> = ["node_modules", "build", ".dart_tool", "Pods", ".git"]
    private static let childKeys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]

    let detectors: [any ProjectDetector]

    func scan(root: URL, maxDepth: Int) async -> [FolderResult] {
        var results: [FolderResult] = []
        var pending: [(folder: URL, depth: Int)] = [(URL(fileURLWithPath: root.path, isDirectory: true), 0)]
        while let (folder, depth) = pending.popLast() {
            if let result = await identify(folder) {
                results.append(result)
                continue
            }
            guard depth < maxDepth else { continue }
            pending.append(contentsOf: childDirectories(of: folder).map { ($0, depth + 1) })
        }
        return results.sorted { $0.folder.path < $1.folder.path }
    }

    private func identify(_ folder: URL) async -> FolderResult? {
        do {
            if let config = try ConfigLoader.load(at: folder) {
                return FolderResult(
                    folder: folder,
                    projects: ConfigLoader.projects(from: config, root: folder),
                    failure: nil
                )
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            return FolderResult(folder: folder, projects: [], failure: ConfigFailure(folder: folder, message: message))
        }
        for detector in detectors {
            if let detected = await detector.detect(at: folder) {
                return FolderResult(folder: folder, projects: [detected], failure: nil)
            }
        }
        return nil
    }

    private func childDirectories(of folder: URL) -> [URL] {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: Self.childKeys,
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return children.filter { child in
            guard !Self.skippedFolderNames.contains(child.lastPathComponent) else { return false }
            guard let values = try? child.resourceValues(forKeys: Set(Self.childKeys)) else { return false }
            return values.isDirectory == true && values.isSymbolicLink != true
        }
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter ProjectScannerTests`
Expected: `Executed 11 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Discovery/ProjectScanner.swift Tests/LaunchdotCoreTests/Support/MarkerDetector.swift Tests/LaunchdotCoreTests/ProjectScannerTests.swift
git commit -m "feat(discovery): scan roots for projects without following symlinks"
```

---

### Task 9: ProjectCatalog — scan, cache, updates, add

The catalog starts from the disk cache (so the project list is there before the first scan finishes), publishes only when the sorted list actually changed, and keeps `byFolder` as its internal model so Task 10 can replace one subtree at a time. Roots and added folders become canonical folder URLs once, at the boundary (Task 1), so every later comparison is plain string prefix matching.

**Files:**
- Create: `Sources/LaunchdotCore/Discovery/CatalogCache.swift`
- Create: `Sources/LaunchdotCore/Discovery/ProjectCatalog.swift`
- Test: `Tests/LaunchdotCoreTests/ProjectCatalogTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/ProjectCatalogTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ProjectCatalogTests: XCTestCase {
    private func makeCatalog(
        _ temp: TempDirectory,
        roots: [String] = ["ws"],
        extras: [String] = [],
        depth: Int = 4
    ) throws -> ProjectCatalog {
        for root in roots {
            try temp.makeDirectory(root)
        }
        return ProjectCatalog(
            roots: roots.map { temp.path($0) },
            extraProjects: extras.map { temp.path($0) },
            detectors: [MarkerDetector()],
            cacheURL: temp.path("cache/catalog.json"),
            scanDepth: depth
        )
    }

    func testScanFindsProjectsSortedByName() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/zeta")
        try temp.marker("ws/Alpha")
        try temp.marker("ws/group/beta")
        let catalog = try makeCatalog(temp)

        await catalog.scan()

        let names = await catalog.entries.map(\.project.name)
        XCTAssertEqual(names, ["Alpha", "beta", "zeta"])
    }

    func testScanHonorsScanDepth() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/a/b")
        let shallow = try makeCatalog(temp, depth: 1)
        await shallow.scan()
        let shallowCount = await shallow.entries.count
        XCTAssertEqual(shallowCount, 0)

        let deep = try makeCatalog(temp, depth: 2)
        await deep.scan()
        let deepCount = await deep.entries.count
        XCTAssertEqual(deepCount, 1)
    }

    func testCacheServesEntriesBeforeScanAndScanDropsStaleOnes() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/alpha")
        try temp.marker("ws/beta")
        await (try makeCatalog(temp)).scan()

        let second = try makeCatalog(temp)
        let cachedNames = await second.entries.map(\.project.name)
        XCTAssertEqual(cachedNames, ["alpha", "beta"])

        try temp.remove("ws/beta")
        await second.scan()
        let names = await second.entries.map(\.project.name)
        XCTAssertEqual(names, ["alpha"])
    }

    func testCorruptCacheIsIgnored() async throws {
        let temp = try TempDirectory()
        try temp.write("cache/catalog.json", "not json")
        let catalog = try makeCatalog(temp)
        let count = await catalog.entries.count
        XCTAssertEqual(count, 0)
    }

    func testUpdatesStreamYieldsSnapshotThenChanges() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/one")
        let catalog = try makeCatalog(temp)

        var iterator = await catalog.updates().makeAsyncIterator()
        let initial = await iterator.next()
        await catalog.scan()
        let updated = await iterator.next()

        XCTAssertEqual(initial?.count, 0)
        XCTAssertEqual(updated?.map(\.project.name), ["one"])
    }

    func testUnchangedScanDoesNotPublish() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/one")
        let catalog = try makeCatalog(temp)
        await catalog.scan()

        let received = LockedValue(0)
        let stream = await catalog.updates()
        let consumer = Task {
            for await _ in stream {
                received.mutate { $0 += 1 }
            }
        }
        try await eventually { received.value == 1 }
        await catalog.scan()
        try await Task.sleep(for: .milliseconds(150))
        consumer.cancel()

        XCTAssertEqual(received.value, 1)
    }

    func testAddFolderOutsideRootsSurvivesLaterScans() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/inside")
        try temp.marker("elsewhere/gamma")
        let catalog = try makeCatalog(temp)
        await catalog.scan()

        await catalog.add(folder: temp.path("elsewhere/gamma"))
        let afterAdd = await catalog.entries.map(\.project.name)
        XCTAssertEqual(afterAdd, ["gamma", "inside"])

        await catalog.scan()
        let afterScan = await catalog.entries.map(\.project.name)
        XCTAssertEqual(afterScan, ["gamma", "inside"])
    }

    func testExtraProjectsAreScannedFromTheStart() async throws {
        let temp = try TempDirectory()
        try temp.marker("elsewhere/gamma")
        let catalog = try makeCatalog(temp, roots: ["ws"], extras: ["elsewhere/gamma"])
        await catalog.scan()
        let names = await catalog.entries.map(\.project.name)
        XCTAssertEqual(names, ["gamma"])
    }

    func testEntriesReachDiskCacheWithTargets() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/one")
        await (try makeCatalog(temp)).scan()

        let data = try Data(contentsOf: temp.path("cache/catalog.json"))
        let file = try JSONDecoder().decode(CatalogCacheFile.self, from: data)
        XCTAssertEqual(file.entries.map(\.project.name), ["one"])
        XCTAssertEqual(file.entries.first?.targets, [Target(name: "default")])
    }

    func testBrokenConfigIsExposedAsFailure() async throws {
        let temp = try TempDirectory()
        try temp.write("ws/bad/\(ConfigLoader.fileName)", "targets: [")
        let catalog = try makeCatalog(temp)

        await catalog.scan()

        let failures = await catalog.configFailures
        XCTAssertEqual(failures.map(\.folder.path), [temp.path("ws/bad").path])
        let entries = await catalog.entries
        XCTAssertTrue(entries.isEmpty)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ProjectCatalogTests`
Expected: build failure, `cannot find 'ProjectCatalog' in scope`.

- [ ] **Step 3: Implement the cache**

`Sources/LaunchdotCore/Discovery/CatalogCache.swift`:

```swift
import Foundation

struct CatalogCacheFile: Codable, Equatable {
    static let currentVersion = 1

    let version: Int
    let entries: [DetectedProject]
}

enum CatalogCache {
    static func load(from url: URL) -> [DetectedProject] {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(CatalogCacheFile.self, from: data),
              file.version == CatalogCacheFile.currentVersion
        else { return [] }
        return file.entries
    }

    static func store(_ entries: [DetectedProject], to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let file = CatalogCacheFile(version: CatalogCacheFile.currentVersion, entries: entries)
        guard let data = try? encoder.encode(file) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
```

- [ ] **Step 4: Implement the catalog (watching is added in Task 10)**

`Sources/LaunchdotCore/Discovery/ProjectCatalog.swift`:

```swift
import Foundation

private struct ScanJob: Sendable {
    let folder: URL
    let maxDepth: Int
}

private struct SubtreeScan: Sendable {
    let folder: URL
    let results: [FolderResult]
}

public actor ProjectCatalog {
    private let roots: [URL]
    private var extraFolders: [URL]
    private let detectors: [any ProjectDetector]
    private let cacheURL: URL
    private let scanDepth: Int
    private var byFolder: [String: [DetectedProject]]
    private var failuresByFolder: [String: ConfigFailure] = [:]
    private var snapshot: [DetectedProject]
    private var continuations: [UUID: AsyncStream<[DetectedProject]>.Continuation] = [:]

    public init(roots: [URL], extraProjects: [URL], detectors: [any ProjectDetector], cacheURL: URL, scanDepth: Int) {
        self.roots = roots.map(Self.normalized)
        self.extraFolders = extraProjects.map(Self.normalized)
        self.detectors = detectors
        self.cacheURL = cacheURL
        self.scanDepth = scanDepth
        let cached = CatalogCache.load(from: cacheURL)
        self.byFolder = Dictionary(grouping: cached, by: { $0.project.root.path })
        self.snapshot = Self.sorted(cached)
    }

    public var entries: [DetectedProject] { snapshot }

    public var configFailures: [ConfigFailure] {
        failuresByFolder.values.sorted { $0.folder.path < $1.folder.path }
    }

    public func updates() -> AsyncStream<[DetectedProject]> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: [DetectedProject].self, bufferingPolicy: .bufferingNewest(1))
        continuation.yield(snapshot)
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeContinuation(id) }
        }
        return stream
    }

    public func scan() async {
        let jobs = (roots + extraFolders).map { ScanJob(folder: $0, maxDepth: scanDepth) }
        let scans = await runScans(jobs)
        byFolder = [:]
        failuresByFolder = [:]
        for scan in scans {
            scan.results.forEach(record)
        }
        commit()
    }

    public func add(folder: URL) async {
        let normalized = Self.normalized(folder)
        if !extraFolders.contains(normalized) {
            extraFolders.append(normalized)
        }
        await replaceSubtrees(of: [ScanJob(folder: normalized, maxDepth: scanDepth)])
    }

    private func replaceSubtrees(of jobs: [ScanJob]) async {
        let scans = await runScans(jobs)
        for scan in scans {
            removeSubtree(at: scan.folder.path)
            scan.results.forEach(record)
        }
        commit()
    }

    private func runScans(_ jobs: [ScanJob]) async -> [SubtreeScan] {
        let scanner = ProjectScanner(detectors: detectors)
        return await Task.detached(priority: .utility) {
            var scans: [SubtreeScan] = []
            for job in jobs {
                let results = await scanner.scan(root: job.folder, maxDepth: job.maxDepth)
                scans.append(SubtreeScan(folder: job.folder, results: results))
            }
            return scans
        }.value
    }

    private func record(_ result: FolderResult) {
        let key = result.folder.path
        byFolder[key] = result.projects.isEmpty ? nil : result.projects
        failuresByFolder[key] = result.failure
    }

    private func removeSubtree(at path: String) {
        let prefix = path + "/"
        for key in byFolder.keys where key == path || key.hasPrefix(prefix) {
            byFolder[key] = nil
        }
        for key in failuresByFolder.keys where key == path || key.hasPrefix(prefix) {
            failuresByFolder[key] = nil
        }
    }

    private func commit() {
        let updated = Self.sorted(byFolder.values.flatMap { $0 })
        guard updated != snapshot else { return }
        snapshot = updated
        CatalogCache.store(updated, to: cacheURL)
        for continuation in continuations.values {
            continuation.yield(updated)
        }
    }

    private func removeContinuation(_ id: UUID) {
        continuations[id] = nil
    }

    private static func normalized(_ url: URL) -> URL {
        url.canonicalFolder
    }

    private static func sorted(_ entries: [DetectedProject]) -> [DetectedProject] {
        entries.sorted { lhs, rhs in
            (lhs.project.name.lowercased(), lhs.project.id) < (rhs.project.name.lowercased(), rhs.project.id)
        }
    }
}
```

`replaceSubtrees(of:)` is also what the FSEvents path uses in Task 10.

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter ProjectCatalogTests`
Expected: `Executed 10 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Discovery/CatalogCache.swift Sources/LaunchdotCore/Discovery/ProjectCatalog.swift Tests/LaunchdotCoreTests/ProjectCatalogTests.swift
git commit -m "feat(discovery): add project catalog with disk cache and updates stream"
```

---

### Task 10: FSEvents watching applied as diffs

An FSEvents batch (2 s latency) is turned into the smallest set of folders worth re-identifying, by the pure `WatchChangePlanner`:

- Events outside every root, under a skipped folder (`node_modules`, `build`, `.dart_tool`, `Pods`, `.git`) or under a hidden folder are dropped. A hidden last component is kept only for `.launchdot.yml` and `.fvmrc`.
- A file event matters only for `.launchdot.yml`, `pubspec.yaml`, `.fvmrc`, `build.gradle`, `build.gradle.kts` and `main*.dart` (target entries). Everything else, including every Dart file saved while developing, is ignored without touching disk.
- A directory event matters outside known projects (a new or removed folder); inside a known project only an event on the project folder itself counts.
- Inside a known project the folder to re-identify is the project folder; elsewhere it is the directory (or the file's parent), rescanned with the remaining depth budget.
- Plans nested inside another plan collapse into the ancestor.

The catalog then replaces just those subtrees (`replaceSubtrees(of:)` from Task 9) and publishes only if the list changed.

**Files:**
- Create: `Sources/LaunchdotCore/Discovery/WatchChangePlanner.swift`
- Create: `Sources/LaunchdotCore/Discovery/FSEventsWatcher.swift`
- Modify: `Sources/LaunchdotCore/Discovery/ProjectCatalog.swift`
- Test: `Tests/LaunchdotCoreTests/WatchChangePlannerTests.swift`
- Modify: `Tests/LaunchdotCoreTests/ProjectCatalogTests.swift`

- [ ] **Step 1: Write the failing planner test**

`Tests/LaunchdotCoreTests/WatchChangePlannerTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class WatchChangePlannerTests: XCTestCase {
    private let roots = [URL(fileURLWithPath: "/r")]

    private func plan(_ changes: [ChangeEvent], known: Set<String> = [], maxDepth: Int = 4) -> [PlannedRescan] {
        WatchChangePlanner.plan(changes: changes, roots: roots, knownProjectFolders: known, maxDepth: maxDepth)
    }

    private func file(_ path: String) -> ChangeEvent { ChangeEvent(path: path, isDirectory: false) }
    private func directory(_ path: String) -> ChangeEvent { ChangeEvent(path: path, isDirectory: true) }

    func testMarkerFileInsideKnownProjectRescansTheProjectFolder() {
        let plans = plan([file("/r/app/pubspec.yaml")], known: ["/r/app"])
        XCTAssertEqual(plans, [PlannedRescan(folder: URL(fileURLWithPath: "/r/app"), remainingDepth: 3)])
    }

    func testNestedGradleFileAndEntryFileRescanTheOwningProject() {
        let plans = plan(
            [file("/r/app/android/app/build.gradle.kts"), file("/r/app/lib/main_dev.dart")],
            known: ["/r/app"]
        )
        XCTAssertEqual(plans.map(\.folder.path), ["/r/app"])
    }

    func testOrdinaryFileInsideKnownProjectIsIgnored() {
        XCTAssertEqual(plan([file("/r/app/lib/src/widget.dart"), file("/r/app/README.md")], known: ["/r/app"]), [])
    }

    func testDirectoryInsideKnownProjectIsIgnoredButTheProjectFolderItselfCounts() {
        XCTAssertEqual(plan([directory("/r/app/lib/src")], known: ["/r/app"]), [])
        XCTAssertEqual(plan([directory("/r/app")], known: ["/r/app"]).map(\.folder.path), ["/r/app"])
    }

    func testNewDirectoryOutsideProjectsIsRescannedWithRemainingDepth() {
        XCTAssertEqual(
            plan([directory("/r/group/new")]),
            [PlannedRescan(folder: URL(fileURLWithPath: "/r/group/new"), remainingDepth: 2)]
        )
    }

    func testNewMarkerFileOutsideProjectsRescansItsParent() {
        XCTAssertEqual(
            plan([file("/r/fresh/pubspec.yaml")]),
            [PlannedRescan(folder: URL(fileURLWithPath: "/r/fresh"), remainingDepth: 3)]
        )
    }

    func testLaunchdotConfigAndFvmrcAreRelevantDespiteBeingHidden() {
        XCTAssertEqual(plan([file("/r/a/.launchdot.yml"), file("/r/b/.fvmrc")]).map(\.folder.path), ["/r/a", "/r/b"])
    }

    func testSkippedAndHiddenFoldersAreIgnored() {
        let changes = [
            file("/r/app/node_modules/x/pubspec.yaml"),
            directory("/r/build"),
            file("/r/app/.dart_tool/pubspec.yaml"),
            file("/r/.git/HEAD"),
            directory("/r/.cache/thing"),
            file("/r/Pods/pubspec.yaml")
        ]
        XCTAssertEqual(plan(changes), [])
    }

    func testPathsOutsideRootsAreIgnored() {
        XCTAssertEqual(plan([directory("/elsewhere/x"), directory("/rx/y")]), [])
    }

    func testBeyondDepthBudgetIsIgnored() {
        XCTAssertEqual(plan([directory("/r/a/b/c/d/e")]), [])
        XCTAssertEqual(plan([directory("/r/a/b/c/d")]).map(\.remainingDepth), [0])
    }

    func testPlansInsideAnotherPlanCollapseIntoTheAncestor() {
        let plans = plan([directory("/r/a/b"), directory("/r/a"), directory("/r/c/d")])
        XCTAssertEqual(plans.map(\.folder.path), ["/r/a", "/r/c/d"])
    }

    func testDuplicatesCollapse() {
        let plans = plan([file("/r/app/pubspec.yaml"), file("/r/app/pubspec.yaml")], known: ["/r/app"])
        XCTAssertEqual(plans.count, 1)
    }

    func testMostSpecificRootWinsWhenRootsNest() {
        let nested = [URL(fileURLWithPath: "/r"), URL(fileURLWithPath: "/r/inner")]
        let plans = WatchChangePlanner.plan(
            changes: [directory("/r/inner/x")],
            roots: nested,
            knownProjectFolders: [],
            maxDepth: 4
        )
        XCTAssertEqual(plans, [PlannedRescan(folder: URL(fileURLWithPath: "/r/inner/x"), remainingDepth: 3)])
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter WatchChangePlannerTests`
Expected: build failure, `cannot find 'WatchChangePlanner' in scope`.

- [ ] **Step 3: Implement the planner**

`Sources/LaunchdotCore/Discovery/WatchChangePlanner.swift`:

```swift
import Foundation

struct ChangeEvent: Equatable, Sendable {
    let path: String
    let isDirectory: Bool
}

struct PlannedRescan: Equatable {
    let folder: URL
    let remainingDepth: Int
}

enum WatchChangePlanner {
    static let markerFileNames: Set<String> = [
        ConfigLoader.fileName,
        FVMResolver.configFileName,
        "pubspec.yaml",
        "build.gradle",
        "build.gradle.kts"
    ]
    private static let entryFilePrefix = "main"
    private static let entryFileSuffix = ".dart"
    private static let hiddenPrefix = "."

    static func plan(
        changes: [ChangeEvent],
        roots: [URL],
        knownProjectFolders: Set<String>,
        maxDepth: Int
    ) -> [PlannedRescan] {
        let rootPaths = roots.map(\.path).sorted { $0.count > $1.count }
        var folders: [String: Int] = [:]
        for change in changes {
            guard let rescan = rescan(for: change, rootPaths: rootPaths, known: knownProjectFolders, maxDepth: maxDepth) else { continue }
            folders[rescan.path] = rescan.remainingDepth
        }
        let paths = folders.keys.sorted()
        return paths
            .filter { path in !paths.contains { $0 != path && path.hasPrefix($0 + "/") } }
            .map { PlannedRescan(folder: URL(fileURLWithPath: $0), remainingDepth: folders[$0] ?? 0) }
    }

    private static func rescan(
        for change: ChangeEvent,
        rootPaths: [String],
        known: Set<String>,
        maxDepth: Int
    ) -> (path: String, remainingDepth: Int)? {
        guard let rootPath = rootPaths.first(where: { change.path == $0 || change.path.hasPrefix($0 + "/") }) else { return nil }
        let relative = change.path.dropFirst(rootPath.count).split(separator: "/").map(String.init)
        guard let last = relative.last, isPathWatchable(relative, last: last, isDirectory: change.isDirectory) else {
            return change.isDirectory && relative.isEmpty ? (rootPath, maxDepth) : nil
        }
        if let projectPath = owningProject(of: change.path, in: known) {
            let relevant = change.isDirectory ? change.path == projectPath : isRelevantFile(named: last)
            guard relevant else { return nil }
            return (projectPath, remainingDepth(of: projectPath, rootPath: rootPath, maxDepth: maxDepth))
        }
        if !change.isDirectory, !isRelevantFile(named: last) { return nil }
        let folder = change.isDirectory ? change.path : (change.path as NSString).deletingLastPathComponent
        let depth = remainingDepth(of: folder, rootPath: rootPath, maxDepth: maxDepth)
        return depth < 0 ? nil : (folder, depth)
    }

    private static func isPathWatchable(_ relative: [String], last: String, isDirectory: Bool) -> Bool {
        for component in relative.dropLast() where isIgnoredFolder(component) {
            return false
        }
        if ProjectScanner.skippedFolderNames.contains(last) {
            return false
        }
        if last.hasPrefix(hiddenPrefix) {
            return !isDirectory && markerFileNames.contains(last)
        }
        return true
    }

    private static func isIgnoredFolder(_ name: String) -> Bool {
        ProjectScanner.skippedFolderNames.contains(name) || name.hasPrefix(hiddenPrefix)
    }

    private static func isRelevantFile(named name: String) -> Bool {
        markerFileNames.contains(name) || (name.hasPrefix(entryFilePrefix) && name.hasSuffix(entryFileSuffix))
    }

    private static func owningProject(of path: String, in known: Set<String>) -> String? {
        var candidate = path
        while candidate.count > 1 {
            if known.contains(candidate) { return candidate }
            candidate = (candidate as NSString).deletingLastPathComponent
        }
        return nil
    }

    private static func remainingDepth(of folder: String, rootPath: String, maxDepth: Int) -> Int {
        let components = folder.dropFirst(rootPath.count).split(separator: "/").count
        return maxDepth - components
    }
}
```

- [ ] **Step 4: Run the planner test to verify it passes**

Run: `swift test --filter WatchChangePlannerTests`
Expected: `Executed 13 tests, with 0 failures`.

- [ ] **Step 5: Implement the FSEvents wrapper**

`Sources/LaunchdotCore/Discovery/FSEventsWatcher.swift`:

```swift
import CoreServices
import Foundation

final class FSEventsWatcher: @unchecked Sendable {
    typealias Handler = @Sendable ([ChangeEvent]) -> Void

    private final class CallbackBox {
        let handler: Handler

        init(handler: @escaping Handler) {
            self.handler = handler
        }
    }

    private let paths: [String]
    private let latency: TimeInterval
    private let box: CallbackBox
    private let queue = DispatchQueue(label: "launchdot.fsevents", qos: .utility)
    private var stream: FSEventStreamRef?

    init(paths: [String], latency: TimeInterval, handler: @escaping Handler) {
        self.paths = paths
        self.latency = latency
        self.box = CallbackBox(handler: handler)
    }

    deinit {
        stop()
    }

    @discardableResult
    func start() -> Bool {
        guard stream == nil else { return true }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(box).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, eventFlags, _ in
            guard let info else { return }
            let box = Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue()
            let changedPaths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
            var events: [ChangeEvent] = []
            events.reserveCapacity(count)
            for index in 0..<min(count, changedPaths.count) {
                let isDirectory = eventFlags[index] & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir) != 0
                events.append(ChangeEvent(path: changedPaths[index], isDirectory: isDirectory))
            }
            box.handler(events)
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency,
            flags
        ) else { return false }
        FSEventStreamSetDispatchQueue(created, queue)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return false
        }
        stream = created
        return true
    }

    func stop() {
        guard let running = stream else { return }
        FSEventStreamStop(running)
        FSEventStreamInvalidate(running)
        FSEventStreamRelease(running)
        stream = nil
    }
}
```

- [ ] **Step 6: Write the failing catalog tests**

Append to `Tests/LaunchdotCoreTests/ProjectCatalogTests.swift`, inside the class:

```swift
    func testChangeBatchAddsAndRemovesOnlyAffectedProjects() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/keep")
        try temp.marker("ws/doomed")
        let catalog = try makeCatalog(temp)
        await catalog.scan()

        try temp.marker("ws/group/fresh")
        try temp.remove("ws/doomed")
        await catalog.handle(changes: [
            ChangeEvent(path: temp.path("ws/group").path, isDirectory: true),
            ChangeEvent(path: temp.path("ws/doomed").path, isDirectory: true)
        ])

        let names = await catalog.entries.map(\.project.name)
        XCTAssertEqual(names, ["fresh", "keep"])
    }

    func testChangeBatchWithIrrelevantEventsDoesNotPublish() async throws {
        let temp = try TempDirectory()
        try temp.marker("ws/app")
        let catalog = try makeCatalog(temp)
        await catalog.scan()

        let received = LockedValue(0)
        let stream = await catalog.updates()
        let consumer = Task {
            for await _ in stream {
                received.mutate { $0 += 1 }
            }
        }
        try await eventually { received.value == 1 }
        await catalog.handle(changes: [
            ChangeEvent(path: temp.path("ws/app/lib/src/a.dart").path, isDirectory: false),
            ChangeEvent(path: temp.path("ws/app/build/out.bin").path, isDirectory: false)
        ])
        try await Task.sleep(for: .milliseconds(150))
        consumer.cancel()

        XCTAssertEqual(received.value, 1)
    }

    func testChangedConfigFileRefreshesTargetsOfKnownProject() async throws {
        let temp = try TempDirectory()
        try temp.write("ws/app/\(ConfigLoader.fileName)", "targets:\n  dev: { flavor: dev }\n")
        let catalog = try makeCatalog(temp)
        await catalog.scan()

        try temp.write("ws/app/\(ConfigLoader.fileName)", "targets:\n  dev: { flavor: dev }\n  prod: { flavor: prod }\n")
        await catalog.handle(changes: [
            ChangeEvent(path: temp.path("ws/app/\(ConfigLoader.fileName)").path, isDirectory: false)
        ])

        let targets = await catalog.entries.first?.targets.map(\.name)
        XCTAssertEqual(targets, ["dev", "prod"])
    }

    func testFSEventsWatcherPicksUpANewProject() async throws {
        let temp = try TempDirectory()
        let catalog = try makeCatalog(temp)
        await catalog.startWatching()
        try await Task.sleep(for: .milliseconds(500))

        try temp.marker("ws/fresh")

        try await eventually(timeout: .seconds(20)) {
            await catalog.entries.map(\.project.name) == ["fresh"]
        }
        await catalog.stopWatching()
    }

    func testStopWatchingEndsDelivery() async throws {
        let temp = try TempDirectory()
        let catalog = try makeCatalog(temp)
        await catalog.startWatching()
        await catalog.stopWatching()
        try temp.marker("ws/late")
        try await Task.sleep(for: .seconds(3))
        let count = await catalog.entries.count
        XCTAssertEqual(count, 0)
    }
```

- [ ] **Step 7: Run the tests to verify they fail**

Run: `swift test --filter ProjectCatalogTests`
Expected: build failure, `value of type 'ProjectCatalog' has no member 'handle'` (and `startWatching`).

- [ ] **Step 8: Add watching to the catalog**

In `Sources/LaunchdotCore/Discovery/ProjectCatalog.swift`:

Add stored property and constant next to the other stored properties:

```swift
    private static let watchLatency: TimeInterval = 2.0
    private var watcher: FSEventsWatcher?
```

Add these methods inside the actor (before `private func replaceSubtrees`):

```swift
    public func startWatching() {
        stopWatching()
        let paths = (roots + extraFolders).map(\.path)
        guard !paths.isEmpty else { return }
        let created = FSEventsWatcher(paths: paths, latency: Self.watchLatency) { [weak self] changes in
            Task { await self?.handle(changes: changes) }
        }
        guard created.start() else { return }
        watcher = created
    }

    public func stopWatching() {
        watcher?.stop()
        watcher = nil
    }

    func handle(changes: [ChangeEvent]) async {
        let plans = WatchChangePlanner.plan(
            changes: changes,
            roots: roots + extraFolders,
            knownProjectFolders: Set(byFolder.keys),
            maxDepth: scanDepth
        )
        guard !plans.isEmpty else { return }
        await replaceSubtrees(of: plans.map { ScanJob(folder: $0.folder, maxDepth: $0.remainingDepth) })
    }
```

Change `add(folder:)` so a running watcher also covers the new folder:

```swift
    public func add(folder: URL) async {
        let normalized = Self.normalized(folder)
        if !extraFolders.contains(normalized) {
            extraFolders.append(normalized)
        }
        await replaceSubtrees(of: [ScanJob(folder: normalized, maxDepth: scanDepth)])
        if watcher != nil {
            startWatching()
        }
    }
```

- [ ] **Step 9: Run the tests to verify they pass**

Run: `swift test --filter ProjectCatalogTests`
Expected: `Executed 15 tests, with 0 failures` (the FSEvents tests take about 3 s and 4 s).

Run: `swift test --filter WatchChangePlannerTests`
Expected: `Executed 13 tests, with 0 failures`.

- [ ] **Step 10: Commit**

```bash
git add Sources/LaunchdotCore/Discovery Tests/LaunchdotCoreTests/WatchChangePlannerTests.swift Tests/LaunchdotCoreTests/ProjectCatalogTests.swift
git commit -m "feat(discovery): watch scan roots with FSEvents and apply changes as diffs"
```

---

### Task 11: PreferencesStore with typed keys

Values are stored in `UserDefaults` as JSON `Data` under the key's name, so any `Codable & Sendable` value works (URL lists, dictionaries keyed by enums, `Set`s) and a value that no longer decodes after a schema change falls back to the key's default instead of crashing. `PreferenceKey` has two initializers because plans 04, 05 and 10 declare their keys in parallel: `init(name:defaultValue:)` (memberwise) and `init(_:default:)`.

**Files:**
- Create: `Sources/LaunchdotCore/Preferences/PreferenceKey.swift`
- Create: `Sources/LaunchdotCore/Preferences/PreferencesStore.swift`
- Create: `Sources/LaunchdotCore/Preferences/CorePreferences.swift`
- Test: `Tests/LaunchdotCoreTests/PreferencesStoreTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/PreferencesStoreTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class PreferencesStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults = UserDefaults.standard

    override func setUp() {
        super.setUp()
        suiteName = "launchdot-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName) ?? .standard
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private enum Mode: String, Codable, Sendable {
        case compact
        case wide
    }

    func testReturnsDefaultWhenNothingStored() {
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.value(for: PreferenceKey(name: "t.depth", defaultValue: 4)), 4)
        XCTAssertEqual(store.value(for: PreferenceKey("t.flag", default: true)), true)
    }

    func testRoundTripsScalarsAndStructures() {
        let store = PreferencesStore(defaults: defaults)
        let number = PreferenceKey(name: "t.number", defaultValue: 0)
        let text = PreferenceKey(name: "t.text", defaultValue: "")
        let flag = PreferenceKey(name: "t.flag", defaultValue: false)
        let modes = PreferenceKey<Set<Mode>>(name: "t.modes", defaultValue: [])
        let byMode = PreferenceKey<[Mode: Int]>(name: "t.byMode", defaultValue: [:])

        store.set(7, for: number)
        store.set("hello", for: text)
        store.set(true, for: flag)
        store.set([Mode.wide], for: modes)
        store.set([Mode.compact: 1, Mode.wide: 2], for: byMode)

        XCTAssertEqual(store.value(for: number), 7)
        XCTAssertEqual(store.value(for: text), "hello")
        XCTAssertTrue(store.value(for: flag))
        XCTAssertEqual(store.value(for: modes), [.wide])
        XCTAssertEqual(store.value(for: byMode), [.compact: 1, .wide: 2])
    }

    func testValuesSurviveANewStoreOnTheSameDefaults() {
        let key = PreferenceKey(name: "t.persist", defaultValue: 0)
        PreferencesStore(defaults: defaults).set(42, for: key)
        XCTAssertEqual(PreferencesStore(defaults: defaults).value(for: key), 42)
    }

    func testUndecodableStoredDataFallsBackToDefault() {
        defaults.set(Data("not json".utf8), forKey: "t.broken")
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.value(for: PreferenceKey(name: "t.broken", defaultValue: 9)), 9)
    }

    func testStoredValueOfAnotherTypeFallsBackToDefault() {
        let store = PreferencesStore(defaults: defaults)
        store.set("text", for: PreferenceKey(name: "t.shared", defaultValue: ""))
        XCTAssertEqual(store.value(for: PreferenceKey(name: "t.shared", defaultValue: 5)), 5)
    }

    func testResetRestoresDefault() {
        let store = PreferencesStore(defaults: defaults)
        let key = PreferenceKey(name: "t.reset", defaultValue: 1)
        store.set(2, for: key)
        store.reset(key)
        XCTAssertEqual(store.value(for: key), 1)
    }

    func testCorePreferenceDefaults() {
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.value(for: CorePreferences.scanRoots), [])
        XCTAssertEqual(store.value(for: CorePreferences.extraProjects), [])
        XCTAssertEqual(store.value(for: CorePreferences.scanDepth), 4)
        XCTAssertEqual(store.value(for: CorePreferences.lastSelection), [:])
    }

    func testScanRootsRoundTripAsURLs() {
        let store = PreferencesStore(defaults: defaults)
        let roots = [URL(fileURLWithPath: "/Users/dev/workspace"), URL(fileURLWithPath: "/Volumes/Work")]
        store.set(roots, for: CorePreferences.scanRoots)
        XCTAssertEqual(store.value(for: CorePreferences.scanRoots), roots)
    }

    func testLastSelectionPerProject() {
        let store = PreferencesStore(defaults: defaults)
        XCTAssertNil(store.lastSelection(forProject: "/p/a"))

        store.setLastSelection(LastSelection(targetName: "dev", deviceId: "ABC"), forProject: "/p/a")
        store.setLastSelection(LastSelection(targetName: "prod", deviceId: "XYZ"), forProject: "/p/b")
        store.setLastSelection(LastSelection(targetName: "stage", deviceId: "ABC"), forProject: "/p/a")

        XCTAssertEqual(store.lastSelection(forProject: "/p/a"), LastSelection(targetName: "stage", deviceId: "ABC"))
        XCTAssertEqual(store.lastSelection(forProject: "/p/b"), LastSelection(targetName: "prod", deviceId: "XYZ"))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter PreferencesStoreTests`
Expected: build failure, `cannot find 'PreferenceKey' in scope`.

- [ ] **Step 3: Implement the key**

`Sources/LaunchdotCore/Preferences/PreferenceKey.swift`:

```swift
public struct PreferenceKey<Value: Codable & Sendable>: Sendable {
    public let name: String
    public let defaultValue: Value

    public init(name: String, defaultValue: Value) {
        self.name = name
        self.defaultValue = defaultValue
    }

    public init(_ name: String, default defaultValue: Value) {
        self.init(name: name, defaultValue: defaultValue)
    }
}
```

- [ ] **Step 4: Implement the store**

`Sources/LaunchdotCore/Preferences/PreferencesStore.swift`:

```swift
import Foundation

public final class PreferencesStore: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func value<Value: Codable & Sendable>(for key: PreferenceKey<Value>) -> Value {
        guard let data = defaults.data(forKey: key.name),
              let stored = try? JSONDecoder().decode(Value.self, from: data)
        else { return key.defaultValue }
        return stored
    }

    public func set<Value: Codable & Sendable>(_ value: Value, for key: PreferenceKey<Value>) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        defaults.set(data, forKey: key.name)
    }

    public func reset<Value: Codable & Sendable>(_ key: PreferenceKey<Value>) {
        defaults.removeObject(forKey: key.name)
    }
}
```

- [ ] **Step 5: Implement the core keys**

`Sources/LaunchdotCore/Preferences/CorePreferences.swift`:

```swift
import Foundation

public struct LastSelection: Codable, Hashable, Sendable {
    public let targetName: String
    public let deviceId: String

    public init(targetName: String, deviceId: String) {
        self.targetName = targetName
        self.deviceId = deviceId
    }
}

public enum CorePreferences {
    public static let scanRoots = PreferenceKey<[URL]>(name: "core.scanRoots", defaultValue: [])
    public static let extraProjects = PreferenceKey<[URL]>(name: "core.extraProjects", defaultValue: [])
    public static let scanDepth = PreferenceKey<Int>(name: "core.scanDepth", defaultValue: 4)
    public static let lastSelection = PreferenceKey<[String: LastSelection]>(name: "core.lastSelection", defaultValue: [:])
}

extension PreferencesStore {
    public func lastSelection(forProject projectID: String) -> LastSelection? {
        value(for: CorePreferences.lastSelection)[projectID]
    }

    public func setLastSelection(_ selection: LastSelection, forProject projectID: String) {
        var selections = value(for: CorePreferences.lastSelection)
        selections[projectID] = selection
        set(selections, for: CorePreferences.lastSelection)
    }
}
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter PreferencesStoreTests`
Expected: `Executed 9 tests, with 0 failures`.

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/Preferences Tests/LaunchdotCoreTests/PreferencesStoreTests.swift
git commit -m "feat(prefs): add typed preference keys backed by UserDefaults"
```

---

### Task 12: Whole-suite check

**Files:** none.

- [ ] **Step 1: Run every test**

Run: `swift test`
Expected: all Plan 01 and Plan 02 tests pass, `0 failures`.

- [ ] **Step 2: Build clean**

Run: `swift build 2>&1 | grep -E "warning:|error:" | grep -v FlutterRunHandle.swift || echo "no warnings"`
Expected: `no warnings` (the `no 'async' operations` warning in Plan 01's `FlutterRunHandle.swift` is Plan 01's and is filtered out).

- [ ] **Step 3: Check that no source comment slipped in**

Run: `grep -rnE "^\s*(//|/\*)" Sources/LaunchdotCore/Environment Sources/LaunchdotCore/Config Sources/LaunchdotCore/Discovery Sources/LaunchdotCore/Preferences Sources/LaunchdotCore/Flutter/GradleFlavorParser.swift Sources/LaunchdotCore/Flutter/PubspecManifest.swift Sources/LaunchdotCore/Flutter/FVMResolver.swift Sources/LaunchdotCore/Flutter/FlutterProjectDetector.swift Sources/LaunchdotCore/Flutter/FlutterProvider+Detection.swift || echo "no comments"`
Expected: `no comments`.

When this plan is merged, change the status of row 02 in `docs/superpowers/plans/2026-12-01-roadmap.md` from `[written](2026-12-01-02-environment-config.md)` to `done` and commit it with `docs: mark plan 02 as done`.

---

## Contract notes

Everything in "Plan 02" of the interface contract is implemented with the exact names and signatures. Deviations and additions:

- **`Project.id` changes** (Task 1): from `root.path` to `runDirectory.path`. Identical for projects without `workingDirectory`; required so two `projects:` entries of one repo do not collide. This is a Plan 01 type; the only Plan 01 call site that asserts on `id` (`ModelTests.testProjectIdentityIsRootPath`) keeps passing.
- **`DetectedProject`** also conforms to `Codable` (needed for the catalog disk cache) and `Identifiable`, and has a public memberwise `init`.
- **`PreferencesStore.value/set`** spell their generic constraint `<Value: Codable & Sendable>`, which is what `PreferenceKey<Value>` requires; call sites are identical to the contract's. Added `reset(_:)`, `lastSelection(forProject:)` and `setLastSelection(_:forProject:)`.
- **`PreferenceKey`** has a public `init(name:defaultValue:)` plus `init(_:default:)`, so plans written in parallel can declare keys with either form.
- **`LaunchdotConfig`** exposes `blocks: [ProjectBlock]` (the contract leaves the body open). Unknown keys are ignored so Plan 09 can decode `provider: command` fields from the same file: Plan 09 Task 10 adds `ProjectBlock.command: CommandProviderConfig?` (decoded only when `provider` is `command`) as a defaulted last parameter of `ProjectBlock.init`. A `provider: command` block already maps to `Project(provider: .command)` with a single `default` target here, so `ConfigLoader` needs no change from Plan 09.
- **`ProjectCatalog`** adds `configFailures: [ConfigFailure]` so the UI can show a broken `.launchdot.yml` instead of a silently missing project. Roots and added folders are canonicalized (`realpath`) at init; `Project.root` in entries is the canonical directory URL.
- **`EnvironmentStore`** adds `refreshIfStale()` (for the warm path of spec §11.6) next to the contract's `current()`, `refresh()` and `lastCaptureDuration`. Its public init is unchanged; a second internal init injects the capturer for tests.
- **`ShellEnvironmentCapture`** runs `$SHELL -ilc "printf '%s' '<marker>'; env -0"` instead of a bare `env`, so multi-line values and rc-file banners do not corrupt the result. Same signature as the contract.
- **`Provider`** (Plan 01) is not modified: `FlutterProvider: ProjectDetector` is a separate conformance in `Flutter/FlutterProvider+Detection.swift`, so no fake or call site needs an update.

## Self-review

**Spec coverage**
- §4.5 precedence file > detection > defaults, single block and `projects:` list, `fvm: auto`, `web.port`, targets with `flavor`/`entry`/`defines`: Task 7. App preferences keys owned by this plan (scan roots, explicitly added projects, scan depth, last selection): Task 11; display, shortcut, terminal and notification keys belong to plans 04, 05, 10 and use the same `PreferenceKey`.
- §4.6 scan roots, depth 4 default, skip list, `.launchdot.yml` folders, rescan on demand, FSEvents, drag-and-drop folder (`add(folder:)`): Tasks 8, 9, 10, 11 (`scanDepth` default 4).
- §4.3 auto-detection (pubspec with flutter dependency, `lib/main_<name>.dart`, `productFlavors`, default target, fvm via `.fvmrc`): Tasks 5 and 6.
- §9 environment capture (`$SHELL -ilc env`, 10 s timeout, fallback directories): Tasks 2, 3, 4.
- §11.7 environment cache keyed by rc mtimes (`.zshrc`, `.zprofile`, `.zshenv`, `.bash_profile`, `.profile`), used immediately, background rerun only on change or request, run never waits unless no cache: Task 4. Project discovery incremental, `.utility` QoS (`Task.detached(priority: .utility)`), no symlinks, disk-cached, FSEvents 2 s latency applied as diffs, full rescan only on demand: Tasks 8, 9, 10.
- Not in this plan by design: signposts around `environmentCapture`/`projectScan` (plan 11), the 10,000-folder scan performance test (plan 11), Diagnostics panel and `--fvm` SDK resolution in the daemon (plan 03).

**Placeholder scan:** no TBD/TODO or "similar to" steps; every code step carries complete code and every run step an expected result.

**Type consistency:** `ShellCaptureError` (`launchFailed`, `timedOut`, `markerMissing`), `ShellEnvironmentParser.parse`, `RCFileStamp`/`RCFileStamps.current(home:)`, `EnvironmentFallback.environment(base:home:)`, `EnvironmentStore.Capturer`, `GradleFlavorParser.flavorNames(in:)`, `FlutterProjectDetector.detect(at:)`/`targets(in:)`/`defaultTargetName`, `FVMResolver.hasConfig(near:)`/`configFileName`, `ConfigLoader.fileName`/`load(at:)`/`projects(from:root:)`, `ConfigError.invalid(path:reason:)`, `FolderResult`, `ConfigFailure(folder:message:)`, `ProjectScanner.scan(root:maxDepth:)`/`skippedFolderNames`, `ChangeEvent`, `PlannedRescan(folder:remainingDepth:)`, `WatchChangePlanner.plan(changes:roots:knownProjectFolders:maxDepth:)`, `ScanJob(folder:maxDepth:)`, `CatalogCacheFile(version:entries:)` are used with the same names and labels in every task and test. Test helpers `TempDirectory` (Task 1), `MarkerDetector` (Task 8) and the `flutterProject` / `flutterPubspec` / `dartOnlyPubspec` extension (defined in the Task 6 test file) are defined before the tasks that use them; tasks 7 and 8 rely on the Task 6 extension, so execute the tasks in order.
