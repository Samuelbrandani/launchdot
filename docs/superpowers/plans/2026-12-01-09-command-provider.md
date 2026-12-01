# Plan 09 — Command Provider and Presets Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Run any stack that has no machine protocol (Expo, React Native, Vite, or a custom command) from `.launchdot.yml`: list devices from a command, run the app inside a pseudo-terminal, flip to `running` on a regex, and send reload/restart/stop as keystrokes.

**Architecture:** `CommandProviderConfig` is the user-facing, all-optional config block; `resolved()` merges it over a built-in preset into a `ResolvedCommandConfig`. `CommandProvider` renders the run command (`{device}`, `{port}`), starts it through `ChildProcess` in pseudo-terminal mode (new `usePseudoTerminal` flag, backed by `openpty`), and wraps it in `CommandRunHandle`, an actor that cleans terminal escape codes, matches the `ready` regex and writes key bytes to the terminal master. Device listing runs the configured command(s) once and parses `simctl-json`, `adb-devices` or `lines` output with pure parsers. `CommandProvider` conforms to Plan 02's `ProjectDetector` by looking for `expo`, `react-native` or `vite` in `package.json`.

**Tech Stack:** Swift 5.10 tools, macOS 14+, Foundation (`Process`, `DispatchSource`), Darwin (`openpty`, `termios`, `killpg`), XCTest. No new third-party dependencies (Yams comes from Plan 02).

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §4.4 (and §4.2, §4.5, §9 for the pieces it touches). **Contract:** `docs/superpowers/plans/2026-12-01-interfaces.md`, section "Plan 09".

**Depends on:** Plan 01 (all tasks), Plan 02 (only Tasks 9 and 10: `ProjectDetector`, `DetectedProject`, `ConfigSource`, `ConfigLoader`, `LaunchdotConfig`, `ProjectBlock`). Tasks 1-8 compile against Plan 01 alone.

**Conventions for every task:**
- No comments in code. Names carry the meaning.
- Protocol and CLI strings that carry meaning live in typed enums (`DevicesFormat`, `CommandPreset`, `ChildProcessError`), never as bare literals in `switch`.
- Output of `simctl` and `package.json` are decoded into typed `Decodable` structs, never `[String: Any]`.
- Commit messages: Conventional Commits, English, no co-author lines.
- Every new file is in `LaunchdotCore`; tests are in `Tests/LaunchdotCoreTests`, run with `swift test --filter <Class>`.

---

## Contracts this plan fixes

**Public API (matches `interfaces.md`, plus additions).**

```swift
public enum DevicesFormat: String, Codable, Sendable { case simctlJSON = "simctl-json", adbDevices = "adb-devices", lines }
public enum CommandPreset: String, Codable, CaseIterable, Sendable { case expo, reactNative = "react-native", vite }
public struct CommandProviderConfig: Codable, Hashable, Sendable { }
public struct CommandProvider: Provider { public init(config: CommandProviderConfig, environment: [String: String]) }
extension CommandProvider: ProjectDetector
```

Additions beyond the contract (allowed: new members only, nothing renamed): `CommandKeys`, `KeySequence`, `ResolvedCommandConfig`, `PresetDetector`, `CommandProvider.listDevices(in:)`, `CommandProvider.devices()`, `CommandProvider.config`, `CommandProvider.provider(forRoot:block:environment:)`, `ProjectBlock.command`, `CommandRunHandle`, `ChildProcessError`, `ChildProcess.init(…, usePseudoTerminal:)`.

**Reload and restart report `.reloaded(.zero)`.** A keystroke has no measurable round trip, so `CommandRunHandle.hotReload()` and `hotRestart()` return `.zero` and emit `RunEvent.reloaded(.zero)`. `RunSession.lastReload` therefore becomes `.zero`. **UI rule for Plans 04 and 05:** `lastReload == .zero` means "keys sent, duration unknown" and is rendered as `sent`, never as `0ms`. Flutter always reports a positive duration, so the two cases never collide.

**Status mapping.** `CommandRunHandle` yields `.progress("Running <command>")` first (session goes `starting → building`), then `.started(url:)` when the `ready` regex matches a cleaned output line (`building → running`). With no `ready` pattern it yields `.started(url: nil)` immediately after spawning. When the regex has a first capture group and it parses as a URL, that URL becomes the session web URL (Vite `Local:`).

**Keys.** `keys.reload`, `keys.restart`, `keys.stop` are strings. `^X` (caret plus one ASCII character in `@A-Z[\]^_`, case-insensitive for letters, or `?`) is the control byte (`^C` is `0x03`, `^?` is `0x7F`); anything else is sent literally. An empty string means "not configured". A missing reload or restart key makes the call throw `CommandRunError.keyNotConfigured`. A missing stop key defaults to `^C`.

**Terminal behavior.** The child gets a real pseudo-terminal of 50 rows by 200 columns with `ECHO` cleared and everything else left at the system default (Launchdot does not put the terminal in raw mode; CLIs such as Expo and Vite do that themselves). Consequence: `^C` reaches the app as data only when the app is in raw mode (Expo, Vite, Metro all are). For an app that is not, `stop()` escalates after 3 s to SIGTERM and then SIGKILL, sent to the whole process group so `npx`/`node` grandchildren do not survive.

**Where config lives.** Config fields are flat in the same YAML block as `provider:`/`cwd:` (spec §4.4). `cwd` is already Plan 02's `Project.workingDirectory`; `CommandProvider.run` spawns in `project.runDirectory`.

**Preset verification status** (checked while writing this plan):

| Item | Source | Status |
|---|---|---|
| Expo terminal key `r` = reload app on all devices; no separate restart key (so restart is also `r`) | `docs.expo.dev/more/expo-cli` | verified |
| Expo `--device` flag on `run:ios` / `run:android` | Expo CLI | known, not re-verified |
| Expo ready text `Logs for your project will appear below` | spec §4.4 / Expo CLI output | not on the docs page; kept from the spec, overridable via `ready:` |
| Metro keys `r` (reload), `d` (dev menu), `j` (debugger) | React Native CLI output | `j` verified on reactnative.dev; `r`/`d` from CLI behavior |
| `run-ios --udid`, `run-android --deviceId`, `--no-packager`, ready text `Dev server ready` / `Welcome to Metro` | React Native Community CLI | from CLI knowledge, not verified against an installed CLI |
| Vite `Local:  http://…` line and shortcut `r` (restart server) | Vite CLI | from CLI behavior; Vite HMR itself is automatic, `r` restarts the dev server |

React Native preset design: `run-ios`/`run-android` exit after installing, and by default open Metro in a separate Terminal window. The preset runs them with `--no-packager` and then `exec`s `npx react-native start`, so the session lives in the Metro process and `r` reaches Metro. If a project's CLI prints something else, the user overrides `run`/`ready` in `.launchdot.yml`; the first manual run of each preset against a real project is the acceptance check for this table.

---

## File structure

```
Sources/LaunchdotCore/
  Process/PseudoTerminal.swift            openpty wrapper: slave for the child, master read/write
  Process/ChildProcess.swift              modified: usePseudoTerminal, group signalling
  Command/KeySequence.swift               "^C" -> 0x03 and friends
  Command/TerminalText.swift              strips ANSI/OSC sequences and \r redraws from a line
  Command/ShellQuoting.swift              POSIX single-quote escaping
  Command/CommandTemplate.swift           {device} and {port} substitution
  Command/CommandProviderConfig.swift     DevicesFormat, CommandPreset, CommandKeys, CommandProviderConfig
  Command/ResolvedCommandConfig.swift     merged config + resolved()
  Command/CommandPreset+Definition.swift  expo / react-native / vite defaults
  Command/DeviceListParser.swift          simctl-json, adb-devices, lines
  Command/ReadyMatcher.swift              ready regex, optional URL capture
  Command/CommandRunHandle.swift          RunHandle actor over a PTY child
  Command/CommandProvider.swift           Provider: run
  Command/CommandProvider+Devices.swift   devices(), listDevices(in:)
  Command/ShellCommand.swift              one-shot command output with timeout
  Command/DetectedProject+Command.swift   DetectedProject factory for command projects
  Command/PresetDetector.swift            package.json detection + ProjectDetector conformance
  Command/CommandProvider+Config.swift    provider for a project from its ProjectBlock or detection
  Config/LaunchdotConfig.swift            modified (Plan 02): ProjectBlock gains `command`
Tests/LaunchdotCoreTests/
  KeySequenceTests.swift
  TerminalTextTests.swift
  CommandTemplateTests.swift
  CommandProviderConfigTests.swift
  DeviceListParserTests.swift
  ChildProcessPseudoTerminalTests.swift
  ReadyMatcherTests.swift
  CommandProviderTests.swift
  CommandProviderDevicesTests.swift
  PresetDetectorTests.swift
  CommandConfigFileTests.swift
  Support/CommandFixtures.swift
  Fixtures/simctl-booted.json
  Fixtures/adb-devices.txt
  Fixtures/adb-devices-l.txt
  Fixtures/lines.txt
  Fixtures/fake-interactive.sh
```

---

### Task 1: KeySequence

Key notation from `.launchdot.yml` (`r`, `R`, `^C`) becomes the exact text written to the terminal.

**Files:**
- Create: `Sources/LaunchdotCore/Command/KeySequence.swift`
- Test: `Tests/LaunchdotCoreTests/KeySequenceTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/KeySequenceTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class KeySequenceTests: XCTestCase {
    func testPlainKeyIsLiteral() {
        XCTAssertEqual(KeySequence("r")?.bytes, [0x72])
        XCTAssertEqual(KeySequence("R")?.bytes, [0x52])
    }

    func testCaretCUsesControlByte() {
        XCTAssertEqual(KeySequence("^C")?.bytes, [0x03])
        XCTAssertEqual(KeySequence("^C")?.text, "\u{03}")
    }

    func testLowercaseControlLetter() {
        XCTAssertEqual(KeySequence("^d")?.bytes, [0x04])
    }

    func testOtherControlCharacters() {
        XCTAssertEqual(KeySequence("^[")?.bytes, [0x1B])
        XCTAssertEqual(KeySequence("^?")?.bytes, [0x7F])
        XCTAssertEqual(KeySequence("^M")?.bytes, [0x0D])
    }

    func testCaretWithoutControlMeaningStaysLiteral() {
        XCTAssertEqual(KeySequence("^")?.text, "^")
        XCTAssertEqual(KeySequence("^1")?.text, "^1")
        XCTAssertEqual(KeySequence("^ab")?.text, "^ab")
    }

    func testEmptyNotationIsNotAKey() {
        XCTAssertNil(KeySequence(""))
    }

    func testMultiCharacterNotationIsLiteral() {
        XCTAssertEqual(KeySequence("rr")?.text, "rr")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter KeySequenceTests`
Expected: build failure, `cannot find 'KeySequence' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Command/KeySequence.swift`:

```swift
public struct KeySequence: Hashable, Sendable {
    private static let controlPrefix: Character = "^"
    private static let controlMask: UInt32 = 0x1F
    private static let controlRange: ClosedRange<UInt32> = 0x40...0x5F
    private static let deleteCharacterMarker: UInt32 = 0x3F
    private static let deleteCharacter: UInt32 = 0x7F

    public let text: String

    public init?(_ notation: String) {
        guard !notation.isEmpty else { return nil }
        text = Self.decode(notation)
    }

    public var bytes: [UInt8] { Array(text.utf8) }

    private static func decode(_ notation: String) -> String {
        let characters = Array(notation)
        guard characters.count == 2,
              characters[0] == controlPrefix,
              characters[1].isASCII,
              let scalar = String(characters[1]).uppercased().unicodeScalars.first
        else { return notation }
        if scalar.value == deleteCharacterMarker {
            return String(UnicodeScalar(deleteCharacter)!)
        }
        guard controlRange.contains(scalar.value) else { return notation }
        return String(UnicodeScalar(scalar.value & controlMask)!)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter KeySequenceTests`
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Command/KeySequence.swift Tests/LaunchdotCoreTests/KeySequenceTests.swift
git commit -m "feat(command): add key notation with control bytes"
```

---

### Task 2: Terminal text cleaning, shell quoting and command templates

Under a terminal, tools emit colors, cursor movement and progress redraws (Vite colors the `Local:` URL). Lines are cleaned before they are logged or matched. `{device}` is shell-quoted only when it contains characters outside a safe set, so `--device {device}` and `"{device}"` both work for UUIDs and adb serials.

**Files:**
- Create: `Sources/LaunchdotCore/Command/TerminalText.swift`
- Create: `Sources/LaunchdotCore/Command/ShellQuoting.swift`
- Create: `Sources/LaunchdotCore/Command/CommandTemplate.swift`
- Test: `Tests/LaunchdotCoreTests/TerminalTextTests.swift`
- Test: `Tests/LaunchdotCoreTests/CommandTemplateTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/TerminalTextTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class TerminalTextTests: XCTestCase {
    func testPlainTextIsUnchanged() {
        XCTAssertEqual(TerminalText.clean("Logs for your project"), "Logs for your project")
    }

    func testStripsColorCodes() {
        XCTAssertEqual(TerminalText.clean("\u{1B}[32m➜\u{1B}[39m  \u{1B}[1mLocal\u{1B}[22m:   \u{1B}[36mhttp://localhost:\u{1B}[1m5173\u{1B}[22m/\u{1B}[39m"), "➜  Local:   http://localhost:5173/")
    }

    func testStripsCursorAndEraseSequences() {
        XCTAssertEqual(TerminalText.clean("\u{1B}[2K\u{1B}[1Gready"), "ready")
        XCTAssertEqual(TerminalText.clean("\u{1B}[?25l\u{1B}[?25h"), "")
    }

    func testStripsOperatingSystemCommands() {
        XCTAssertEqual(TerminalText.clean("\u{1B}]0;title\u{07}text"), "text")
        XCTAssertEqual(TerminalText.clean("\u{1B}]8;;http://x\u{1B}\\link"), "link")
    }

    func testKeepsOnlyTextAfterLastCarriageReturn() {
        XCTAssertEqual(TerminalText.clean("10%\r50%\r100%"), "100%")
    }

    func testEmptyStaysEmpty() {
        XCTAssertEqual(TerminalText.clean(""), "")
    }
}
```

`Tests/LaunchdotCoreTests/CommandTemplateTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class CommandTemplateTests: XCTestCase {
    private let iPhone = Device(id: "6F2C0A5E-1B7D-4C55-9A0B-3E8D7C1F2A10", name: "iPhone", platform: .ios, kind: .simulator)

    func testSubstitutesDeviceId() {
        XCTAssertEqual(
            CommandTemplate.render("npx expo run:ios --device {device}", device: iPhone, port: nil),
            "npx expo run:ios --device 6F2C0A5E-1B7D-4C55-9A0B-3E8D7C1F2A10"
        )
    }

    func testQuotesUnsafeDeviceId() {
        let odd = Device(id: "my phone's", name: "x", platform: .android, kind: .physical)
        XCTAssertEqual(CommandTemplate.render("run {device}", device: odd, port: nil), "run 'my phone'\\''s'")
    }

    func testSubstitutesPortWithDefault() {
        XCTAssertEqual(CommandTemplate.render("dev --port {port}", device: iPhone, port: 3000), "dev --port 3000")
        XCTAssertEqual(CommandTemplate.render("dev --port {port}", device: iPhone, port: nil), "dev --port 5173")
    }

    func testSubstitutesEveryOccurrence() {
        XCTAssertEqual(CommandTemplate.render("{device} {device}", device: Device(id: "a", name: "a", platform: .web, kind: .browser), port: nil), "a a")
    }

    func testShellQuotingEmptyAndSafe() {
        XCTAssertEqual(ShellQuoting.quote(""), "''")
        XCTAssertEqual(ShellQuoting.quote("emulator-5554"), "emulator-5554")
        XCTAssertEqual(ShellQuoting.quote("/Users/a b/x.sh"), "'/Users/a b/x.sh'")
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter "TerminalTextTests|CommandTemplateTests"`
Expected: build failure, `cannot find 'TerminalText' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Command/TerminalText.swift`:

```swift
import Foundation

public enum TerminalText {
    private static let escapeSequences: NSRegularExpression = {
        let controlSequence = "\u{1B}\\[[0-?]*[ -/]*[@-~]"
        let operatingSystemCommand = "\u{1B}\\][^\u{07}\u{1B}]*(?:\u{07}|\u{1B}\\\\)"
        let shortSequence = "\u{1B}[@-_]"
        return try! NSRegularExpression(pattern: "\(controlSequence)|\(operatingSystemCommand)|\(shortSequence)")
    }()

    private static let carriageReturn: Character = "\r"

    public static func clean(_ line: String) -> String {
        let range = NSRange(line.startIndex..., in: line)
        let stripped = escapeSequences.stringByReplacingMatches(in: line, range: range, withTemplate: "")
        guard stripped.contains(carriageReturn) else { return stripped }
        let redrawn = stripped.split(separator: carriageReturn, omittingEmptySubsequences: true).last
        return redrawn.map(String.init) ?? ""
    }
}
```

`Sources/LaunchdotCore/Command/ShellQuoting.swift`:

```swift
import Foundation

public enum ShellQuoting {
    private static let safeCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._:/@%+=,-")

    public static func quote(_ value: String) -> String {
        guard !value.isEmpty else { return "''" }
        if value.unicodeScalars.allSatisfy(safeCharacters.contains) {
            return value
        }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
```

`Sources/LaunchdotCore/Command/CommandTemplate.swift`:

```swift
import Foundation

public enum CommandTemplate {
    public static let defaultWebPort = 5173

    public static func render(_ template: String, device: Device, port: Int?) -> String {
        template
            .replacingOccurrences(of: "{device}", with: ShellQuoting.quote(device.id))
            .replacingOccurrences(of: "{port}", with: String(port ?? defaultWebPort))
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter "TerminalTextTests|CommandTemplateTests"`
Expected: `Executed 6 tests` and `Executed 5 tests`, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Command/TerminalText.swift Sources/LaunchdotCore/Command/ShellQuoting.swift Sources/LaunchdotCore/Command/CommandTemplate.swift Tests/LaunchdotCoreTests/TerminalTextTests.swift Tests/LaunchdotCoreTests/CommandTemplateTests.swift
git commit -m "feat(command): clean terminal output and render run command templates"
```

---

### Task 3: Config model, presets and merge

`CommandProviderConfig` is what the YAML block decodes into; every field is optional so a preset can fill the gaps. `resolved()` applies the precedence: explicit field, then preset, then built-in default. `devices` replaces the preset's device sources as a whole; `keys` merge key by key; `run` replaces all of the preset's per-platform run commands. A platform without a run command (for example `web` on the Expo preset) fails later in `run` with `noRunCommand`.

**Files:**
- Create: `Sources/LaunchdotCore/Command/CommandProviderConfig.swift`
- Create: `Sources/LaunchdotCore/Command/ResolvedCommandConfig.swift`
- Create: `Sources/LaunchdotCore/Command/CommandPreset+Definition.swift`
- Test: `Tests/LaunchdotCoreTests/CommandProviderConfigTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/CommandProviderConfigTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class CommandProviderConfigTests: XCTestCase {
    private func decode(_ json: String) throws -> CommandProviderConfig {
        try JSONDecoder().decode(CommandProviderConfig.self, from: Data(json.utf8))
    }

    func testDecodesFullBlockFromSpec() throws {
        let config = try decode("""
        {
          "provider": "command",
          "cwd": ".",
          "devices": "xcrun simctl list devices booted -j",
          "devicesFormat": "simctl-json",
          "run": "npx expo run:ios --device {device}",
          "keys": { "reload": "r", "restart": "R", "stop": "^C" },
          "ready": "Logs for your project will appear below"
        }
        """)
        XCTAssertNil(config.preset)
        XCTAssertEqual(config.devicesFormat, .simctlJSON)
        XCTAssertEqual(config.keys, CommandKeys(reload: "r", restart: "R", stop: "^C"))
        XCTAssertEqual(config.run, "npx expo run:ios --device {device}")
    }

    func testDecodesPresetOnly() throws {
        XCTAssertEqual(try decode(#"{"preset":"react-native"}"#).preset, .reactNative)
    }

    func testRejectsUnknownFormat() {
        XCTAssertThrowsError(try decode(#"{"devicesFormat":"xml"}"#))
    }

    func testExplicitConfigResolves() throws {
        let resolved = try CommandProviderConfig(
            devices: "xcrun simctl list devices booted -j",
            devicesFormat: .simctlJSON,
            run: "npx expo run:ios --device {device}",
            keys: CommandKeys(reload: "r", restart: "R", stop: "^C"),
            ready: "Logs for your project will appear below"
        ).resolved()
        XCTAssertEqual(resolved.deviceSources, [DeviceSource(command: "xcrun simctl list devices booted -j", format: .simctlJSON, platform: .ios)])
        XCTAssertEqual(resolved.run.command(for: .ios), "npx expo run:ios --device {device}")
        XCTAssertEqual(resolved.run.command(for: .android), "npx expo run:ios --device {device}")
        XCTAssertEqual(resolved.keys.reload?.bytes, [0x72])
        XCTAssertEqual(resolved.keys.restart?.bytes, [0x52])
        XCTAssertEqual(resolved.keys.stop.bytes, [0x03])
        XCTAssertEqual(resolved.readyPattern, "Logs for your project will appear below")
    }

    func testMissingRunWithoutPresetThrows() {
        XCTAssertThrowsError(try CommandProviderConfig().resolved()) { error in
            XCTAssertEqual(error as? CommandConfigError, .missingRunCommand)
        }
    }

    func testInvalidReadyPatternThrows() {
        XCTAssertThrowsError(try CommandProviderConfig(run: "x", ready: "([").resolved()) { error in
            XCTAssertEqual(error as? CommandConfigError, .invalidReadyPattern("(["))
        }
    }

    func testNoKeysMeansNoReloadAndDefaultStop() throws {
        let resolved = try CommandProviderConfig(run: "x").resolved()
        XCTAssertNil(resolved.keys.reload)
        XCTAssertNil(resolved.keys.restart)
        XCTAssertEqual(resolved.keys.stop.bytes, [0x03])
        XCTAssertEqual(resolved.deviceSources, [ResolvedCommandConfig.fallbackDeviceSource])
    }

    func testLinesFormatTakesPlatformOverride() throws {
        let resolved = try CommandProviderConfig(devices: "list-devices", devicesFormat: .lines, devicesPlatform: .web, run: "x").resolved()
        XCTAssertEqual(resolved.deviceSources.first?.platform, .web)
    }

    func testDevicesWithoutFormatDefaultToLines() throws {
        let resolved = try CommandProviderConfig(devices: "list-devices", run: "x").resolved()
        XCTAssertEqual(resolved.deviceSources.first?.format, .lines)
    }

    func testExpoPresetFillsEverything() throws {
        let resolved = try CommandProviderConfig(preset: .expo).resolved()
        XCTAssertEqual(resolved.deviceSources.map(\.format), [.simctlJSON, .adbDevices])
        XCTAssertEqual(resolved.run.command(for: .ios), "npx expo run:ios --device {device}")
        XCTAssertEqual(resolved.run.command(for: .android), "npx expo run:android --device {device}")
        XCTAssertNil(resolved.run.command(for: .web))
        XCTAssertEqual(resolved.keys.reload?.text, "r")
        XCTAssertEqual(resolved.keys.stop.bytes, [0x03])
        XCTAssertEqual(resolved.readyPattern, "Logs for your project will appear below")
    }

    func testReactNativePresetRunsMetroAfterInstall() throws {
        let resolved = try CommandProviderConfig(preset: .reactNative).resolved()
        XCTAssertEqual(resolved.run.command(for: .ios), "npx react-native run-ios --udid {device} --no-packager && exec npx react-native start")
        XCTAssertEqual(resolved.run.command(for: .android), "npx react-native run-android --deviceId {device} --no-packager && exec npx react-native start")
    }

    func testVitePresetUsesBrowserDevice() throws {
        let resolved = try CommandProviderConfig(preset: .vite).resolved()
        XCTAssertEqual(resolved.deviceSources, [DeviceSource(command: "printf 'browser\\tBrowser\\n'", format: .lines, platform: .web)])
        XCTAssertEqual(resolved.run.command(for: .web), "npm run dev -- --port {port}")
        XCTAssertEqual(resolved.readyPattern, "Local:\\s+(https?://\\S+)")
    }

    func testUserFieldsOverridePresetPerField() throws {
        let resolved = try CommandProviderConfig(
            preset: .expo,
            run: "npx expo run:ios --configuration Release --device {device}",
            keys: CommandKeys(restart: "R"),
            ready: "Waiting on"
        ).resolved()
        XCTAssertEqual(resolved.run.command(for: .android), "npx expo run:ios --configuration Release --device {device}")
        XCTAssertEqual(resolved.keys.reload?.text, "r")
        XCTAssertEqual(resolved.keys.restart?.text, "R")
        XCTAssertEqual(resolved.readyPattern, "Waiting on")
        XCTAssertEqual(resolved.deviceSources.count, 2)
    }

    func testUserDevicesReplacePresetSources() throws {
        let resolved = try CommandProviderConfig(preset: .expo, devices: "adb devices", devicesFormat: .adbDevices).resolved()
        XCTAssertEqual(resolved.deviceSources, [DeviceSource(command: "adb devices", format: .adbDevices, platform: .android)])
    }

    func testEmptyKeyStringDisablesPresetKey() throws {
        let resolved = try CommandProviderConfig(preset: .vite, keys: CommandKeys(reload: "")).resolved()
        XCTAssertNil(resolved.keys.reload)
        XCTAssertEqual(resolved.keys.restart?.text, "r")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter CommandProviderConfigTests`
Expected: build failure, `cannot find 'CommandProviderConfig' in scope`.

- [ ] **Step 3: Implement the config types**

`Sources/LaunchdotCore/Command/CommandProviderConfig.swift`:

```swift
import Foundation

public enum DevicesFormat: String, Codable, Sendable {
    case simctlJSON = "simctl-json"
    case adbDevices = "adb-devices"
    case lines
}

public enum CommandPreset: String, Codable, CaseIterable, Sendable {
    case expo
    case reactNative = "react-native"
    case vite
}

public struct CommandKeys: Codable, Hashable, Sendable {
    public var reload: String?
    public var restart: String?
    public var stop: String?

    public init(reload: String? = nil, restart: String? = nil, stop: String? = nil) {
        self.reload = reload
        self.restart = restart
        self.stop = stop
    }
}

public struct CommandProviderConfig: Codable, Hashable, Sendable {
    public var preset: CommandPreset?
    public var devices: String?
    public var devicesFormat: DevicesFormat?
    public var devicesPlatform: DevicePlatform?
    public var run: String?
    public var keys: CommandKeys?
    public var ready: String?

    public init(
        preset: CommandPreset? = nil,
        devices: String? = nil,
        devicesFormat: DevicesFormat? = nil,
        devicesPlatform: DevicePlatform? = nil,
        run: String? = nil,
        keys: CommandKeys? = nil,
        ready: String? = nil
    ) {
        self.preset = preset
        self.devices = devices
        self.devicesFormat = devicesFormat
        self.devicesPlatform = devicesPlatform
        self.run = run
        self.keys = keys
        self.ready = ready
    }
}
```

`Sources/LaunchdotCore/Command/ResolvedCommandConfig.swift`:

```swift
import Foundation

public enum CommandConfigError: Error, Equatable {
    case missingRunCommand
    case invalidReadyPattern(String)
}

public struct DeviceSource: Hashable, Sendable {
    public let command: String
    public let format: DevicesFormat
    public let platform: DevicePlatform

    public init(command: String, format: DevicesFormat, platform: DevicePlatform) {
        self.command = command
        self.format = format
        self.platform = platform
    }
}

public struct RunCommands: Hashable, Sendable {
    public let universal: String?
    public let perPlatform: [DevicePlatform: String]

    public init(universal: String? = nil, perPlatform: [DevicePlatform: String] = [:]) {
        self.universal = universal
        self.perPlatform = perPlatform
    }

    public func command(for platform: DevicePlatform) -> String? {
        perPlatform[platform] ?? universal
    }

    public var isEmpty: Bool { universal == nil && perPlatform.isEmpty }
}

public struct ResolvedKeys: Hashable, Sendable {
    public let reload: KeySequence?
    public let restart: KeySequence?
    public let stop: KeySequence
}

public struct ResolvedCommandConfig: Hashable, Sendable {
    public static let defaultStopKey = KeySequence("^C")!
    public static let fallbackDeviceSource = DeviceSource(
        command: "printf 'local\\tLocal\\n'",
        format: .lines,
        platform: .unknown
    )

    public let deviceSources: [DeviceSource]
    public let run: RunCommands
    public let keys: ResolvedKeys
    public let readyPattern: String?
}

extension CommandProviderConfig {
    public func resolved() throws -> ResolvedCommandConfig {
        let base = preset?.definition
        let run = self.run.map { RunCommands(universal: $0) } ?? base?.run ?? RunCommands()
        guard !run.isEmpty else { throw CommandConfigError.missingRunCommand }

        let readyPattern = ready ?? base?.readyPattern
        if let readyPattern {
            do {
                _ = try NSRegularExpression(pattern: readyPattern)
            } catch {
                throw CommandConfigError.invalidReadyPattern(readyPattern)
            }
        }

        return ResolvedCommandConfig(
            deviceSources: deviceSources(fallingBackTo: base),
            run: run,
            keys: ResolvedKeys(
                reload: (keys?.reload ?? base?.keys.reload).flatMap(KeySequence.init),
                restart: (keys?.restart ?? base?.keys.restart).flatMap(KeySequence.init),
                stop: (keys?.stop ?? base?.keys.stop).flatMap(KeySequence.init) ?? ResolvedCommandConfig.defaultStopKey
            ),
            readyPattern: readyPattern
        )
    }

    private func deviceSources(fallingBackTo base: PresetDefinition?) -> [DeviceSource] {
        if let devices {
            let format = devicesFormat ?? .lines
            return [DeviceSource(command: devices, format: format, platform: format.defaultPlatform(override: devicesPlatform))]
        }
        if let base {
            return base.deviceSources
        }
        return [ResolvedCommandConfig.fallbackDeviceSource]
    }
}

extension DevicesFormat {
    func defaultPlatform(override: DevicePlatform?) -> DevicePlatform {
        switch self {
        case .simctlJSON: return .ios
        case .adbDevices: return .android
        case .lines: return override ?? .unknown
        }
    }
}
```

`Sources/LaunchdotCore/Command/CommandPreset+Definition.swift`:

```swift
import Foundation

struct PresetDefinition: Sendable {
    struct Keys: Sendable {
        let reload: String
        let restart: String
        let stop: String
    }

    let dependencyName: String
    let deviceSources: [DeviceSource]
    let run: RunCommands
    let keys: Keys
    let readyPattern: String
}

extension CommandPreset {
    static let detectionOrder: [CommandPreset] = [.expo, .reactNative, .vite]

    private static let simulatorSource = DeviceSource(
        command: "xcrun simctl list devices booted -j",
        format: .simctlJSON,
        platform: .ios
    )
    private static let androidSource = DeviceSource(
        command: "adb devices -l",
        format: .adbDevices,
        platform: .android
    )
    private static let browserSource = DeviceSource(
        command: "printf 'browser\\tBrowser\\n'",
        format: .lines,
        platform: .web
    )

    var definition: PresetDefinition {
        switch self {
        case .expo:
            return PresetDefinition(
                dependencyName: "expo",
                deviceSources: [Self.simulatorSource, Self.androidSource],
                run: RunCommands(perPlatform: [
                    .ios: "npx expo run:ios --device {device}",
                    .android: "npx expo run:android --device {device}"
                ]),
                keys: PresetDefinition.Keys(reload: "r", restart: "r", stop: "^C"),
                readyPattern: "Logs for your project will appear below"
            )
        case .reactNative:
            return PresetDefinition(
                dependencyName: "react-native",
                deviceSources: [Self.simulatorSource, Self.androidSource],
                run: RunCommands(perPlatform: [
                    .ios: "npx react-native run-ios --udid {device} --no-packager && exec npx react-native start",
                    .android: "npx react-native run-android --deviceId {device} --no-packager && exec npx react-native start"
                ]),
                keys: PresetDefinition.Keys(reload: "r", restart: "r", stop: "^C"),
                readyPattern: "Dev server ready|Welcome to Metro"
            )
        case .vite:
            return PresetDefinition(
                dependencyName: "vite",
                deviceSources: [Self.browserSource],
                run: RunCommands(universal: "npm run dev -- --port {port}"),
                keys: PresetDefinition.Keys(reload: "r", restart: "r", stop: "^C"),
                readyPattern: "Local:\\s+(https?://\\S+)"
            )
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter CommandProviderConfigTests`
Expected: `Executed 15 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Command/CommandProviderConfig.swift Sources/LaunchdotCore/Command/ResolvedCommandConfig.swift Sources/LaunchdotCore/Command/CommandPreset+Definition.swift Tests/LaunchdotCoreTests/CommandProviderConfigTests.swift
git commit -m "feat(command): add command config with expo, react-native and vite presets"
```

---

### Task 4: Device list parsers

Rules: `simctl-json` keeps only `Booted`, available simulators of iOS runtimes (tvOS/watchOS are skipped; the spec's example command already filters on `booted`, the parser enforces it). `adb-devices` accepts the plain and the `-l` listing, ignores `* daemon …` noise and keeps only state `device` (so `unauthorized` and `offline` are dropped); emulator serials start with `emulator-`; the name is the `model:` token (underscores become spaces) when present. `lines` is `id<TAB>name`, a bare id is its own name, blank lines are skipped. `Device` has no `state` yet in Plan 01, and this plan does not use it.

**Files:**
- Create: `Sources/LaunchdotCore/Command/DeviceListParser.swift`
- Create: `Tests/LaunchdotCoreTests/Support/CommandFixtures.swift`
- Create: `Tests/LaunchdotCoreTests/Fixtures/simctl-booted.json`
- Create: `Tests/LaunchdotCoreTests/Fixtures/adb-devices.txt`
- Create: `Tests/LaunchdotCoreTests/Fixtures/adb-devices-l.txt`
- Create: `Tests/LaunchdotCoreTests/Fixtures/lines.txt`
- Test: `Tests/LaunchdotCoreTests/DeviceListParserTests.swift`

- [ ] **Step 1: Create the fixtures**

`Tests/LaunchdotCoreTests/Fixtures/simctl-booted.json`:

```json
{
  "devices" : {
    "com.apple.CoreSimulator.SimRuntime.iOS-18-2" : [
      {
        "dataPath" : "/Users/dev/Library/Developer/CoreSimulator/Devices/6F2C0A5E-1B7D-4C55-9A0B-3E8D7C1F2A10/data",
        "udid" : "6F2C0A5E-1B7D-4C55-9A0B-3E8D7C1F2A10",
        "isAvailable" : true,
        "deviceTypeIdentifier" : "com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro",
        "state" : "Booted",
        "name" : "iPhone 16 Pro"
      },
      {
        "udid" : "0B1D2C3E-4F50-4617-8A9B-ACBDCEDFE0F1",
        "isAvailable" : true,
        "state" : "Shutdown",
        "name" : "iPhone 16"
      }
    ],
    "com.apple.CoreSimulator.SimRuntime.tvOS-18-2" : [
      {
        "udid" : "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
        "isAvailable" : true,
        "state" : "Booted",
        "name" : "Apple TV 4K"
      }
    ],
    "com.apple.CoreSimulator.SimRuntime.iOS-17-5" : [
      {
        "udid" : "11111111-2222-3333-4444-555555555555",
        "isAvailable" : false,
        "state" : "Booted",
        "name" : "iPad Air (broken runtime)"
      },
      {
        "udid" : "99999999-8888-7777-6666-555555555555",
        "isAvailable" : true,
        "state" : "Booted",
        "name" : "iPad Air 11-inch"
      }
    ]
  }
}
```

`Tests/LaunchdotCoreTests/Fixtures/adb-devices.txt` (tab-separated, written with `printf` so the tabs are real):

```bash
printf 'List of devices attached\nemulator-5554\tdevice\nR58M123ABC\tdevice\n0123456789\tunauthorized\nZX1G22\toffline\n\n' > Tests/LaunchdotCoreTests/Fixtures/adb-devices.txt
```

`Tests/LaunchdotCoreTests/Fixtures/adb-devices-l.txt`:

```bash
printf '* daemon not running; starting now at tcp:5037\n* daemon started successfully\nList of devices attached\nemulator-5554          device product:sdk_gphone64_arm64 model:sdk_gphone64_arm64 device:emu64a transport_id:1\nR58M123ABC             device usb:1-1 product:panther model:Pixel_7 device:panther transport_id:2\n0123456789             unauthorized usb:1-2 transport_id:3\n\n' > Tests/LaunchdotCoreTests/Fixtures/adb-devices-l.txt
```

`Tests/LaunchdotCoreTests/Fixtures/lines.txt` (the third line is a bare id, the fourth has padding around a tab):

```bash
printf 'sim-1\tiPhone 17\n\nbrowser\n  chrome  \t  Chrome Dev  \n' > Tests/LaunchdotCoreTests/Fixtures/lines.txt
```

`Tests/LaunchdotCoreTests/Support/CommandFixtures.swift`:

```swift
import Foundation
import XCTest

enum CommandFixtures {
    static func url(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> URL {
        let base = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        return try XCTUnwrap(
            Bundle.module.url(forResource: base, withExtension: pathExtension, subdirectory: "Fixtures"),
            "Missing fixture \(name)",
            file: file,
            line: line
        )
    }

    static func text(_ name: String, file: StaticString = #filePath, line: UInt = #line) throws -> String {
        try String(contentsOf: url(name, file: file, line: line), encoding: .utf8)
    }
}
```

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/DeviceListParserTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class DeviceListParserTests: XCTestCase {
    func testSimctlKeepsOnlyBootedAvailableIOSSimulators() throws {
        let devices = try DeviceListParser.parse(try CommandFixtures.text("simctl-booted.json"), format: .simctlJSON, platform: .ios)
        XCTAssertEqual(devices, [
            Device(id: "99999999-8888-7777-6666-555555555555", name: "iPad Air 11-inch", platform: .ios, kind: .simulator),
            Device(id: "6F2C0A5E-1B7D-4C55-9A0B-3E8D7C1F2A10", name: "iPhone 16 Pro", platform: .ios, kind: .simulator)
        ])
    }

    func testSimctlEmptyDevicesIsEmptyList() throws {
        XCTAssertEqual(try DeviceListParser.parse(#"{"devices":{}}"#, format: .simctlJSON, platform: .ios), [])
    }

    func testSimctlInvalidJsonThrows() {
        XCTAssertThrowsError(try DeviceListParser.parse("not json", format: .simctlJSON, platform: .ios)) { error in
            XCTAssertEqual(error as? DeviceListError, .invalidSimctlJSON)
        }
    }

    func testAdbPlainListing() throws {
        let devices = try DeviceListParser.parse(try CommandFixtures.text("adb-devices.txt"), format: .adbDevices, platform: .android)
        XCTAssertEqual(devices, [
            Device(id: "emulator-5554", name: "emulator-5554", platform: .android, kind: .emulator),
            Device(id: "R58M123ABC", name: "R58M123ABC", platform: .android, kind: .physical)
        ])
    }

    func testAdbLongListingUsesModelAndSkipsDaemonNoise() throws {
        let devices = try DeviceListParser.parse(try CommandFixtures.text("adb-devices-l.txt"), format: .adbDevices, platform: .android)
        XCTAssertEqual(devices, [
            Device(id: "emulator-5554", name: "sdk gphone64 arm64", platform: .android, kind: .emulator),
            Device(id: "R58M123ABC", name: "Pixel 7", platform: .android, kind: .physical)
        ])
    }

    func testAdbHeaderOnlyIsEmpty() throws {
        XCTAssertEqual(try DeviceListParser.parse("List of devices attached\n\n", format: .adbDevices, platform: .android), [])
    }

    func testLinesFormatWithTabAndBareIds() throws {
        let devices = try DeviceListParser.parse(try CommandFixtures.text("lines.txt"), format: .lines, platform: .unknown)
        XCTAssertEqual(devices, [
            Device(id: "sim-1", name: "iPhone 17", platform: .unknown, kind: .physical),
            Device(id: "browser", name: "browser", platform: .unknown, kind: .physical),
            Device(id: "chrome", name: "Chrome Dev", platform: .unknown, kind: .physical)
        ])
    }

    func testLinesFormatOnWebPlatformProducesBrowsers() throws {
        let devices = try DeviceListParser.parse("browser\tBrowser\n", format: .lines, platform: .web)
        XCTAssertEqual(devices, [Device(id: "browser", name: "Browser", platform: .web, kind: .browser)])
    }

    func testLinesFormatEmptyOutput() throws {
        XCTAssertEqual(try DeviceListParser.parse("", format: .lines, platform: .unknown), [])
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter DeviceListParserTests`
Expected: build failure, `cannot find 'DeviceListParser' in scope`.

- [ ] **Step 4: Implement**

`Sources/LaunchdotCore/Command/DeviceListParser.swift`:

```swift
import Foundation

public enum DeviceListError: Error, Equatable {
    case invalidSimctlJSON
}

public enum DeviceListParser {
    public static func parse(_ output: String, format: DevicesFormat, platform: DevicePlatform) throws -> [Device] {
        switch format {
        case .simctlJSON: return try parseSimctl(output)
        case .adbDevices: return parseAdb(output)
        case .lines: return parseLines(output, platform: platform)
        }
    }

    private static let bootedState = "Booted"
    private static let iosRuntimePrefix = "iOS"
    private static let adbHeaderPrefix = "List of devices"
    private static let adbReadyState = "device"
    private static let adbModelPrefix = "model:"
    private static let adbEmulatorPrefix = "emulator-"

    private static func parseSimctl(_ output: String) throws -> [Device] {
        guard let list = try? JSONDecoder().decode(SimctlList.self, from: Data(output.utf8)) else {
            throw DeviceListError.invalidSimctlJSON
        }
        var devices: [Device] = []
        for runtime in list.devices.keys.sorted() where runtimeIsIOS(runtime) {
            for entry in list.devices[runtime] ?? [] where entry.state == bootedState && entry.isAvailable != false {
                devices.append(Device(id: entry.udid, name: entry.name, platform: .ios, kind: .simulator))
            }
        }
        return devices
    }

    private static func runtimeIsIOS(_ runtime: String) -> Bool {
        guard let last = runtime.split(separator: ".").last else { return false }
        return last.hasPrefix("\(iosRuntimePrefix)-")
    }

    private static func parseAdb(_ output: String) -> [Device] {
        output.split(whereSeparator: \.isNewline).compactMap { rawLine in
            let line = String(rawLine)
            guard !line.hasPrefix(adbHeaderPrefix), !line.hasPrefix("*") else { return nil }
            let fields = line.split(whereSeparator: { $0 == "\t" || $0 == " " }).map(String.init)
            guard fields.count >= 2, fields[1] == adbReadyState else { return nil }
            let serial = fields[0]
            let model = fields.dropFirst(2)
                .first { $0.hasPrefix(adbModelPrefix) }
                .map { String($0.dropFirst(adbModelPrefix.count)).replacingOccurrences(of: "_", with: " ") }
            return Device(
                id: serial,
                name: model ?? serial,
                platform: .android,
                kind: serial.hasPrefix(adbEmulatorPrefix) ? .emulator : .physical
            )
        }
    }

    private static func parseLines(_ output: String, platform: DevicePlatform) -> [Device] {
        let kind: DeviceKind = platform == .web ? .browser : .physical
        return output.split(whereSeparator: \.isNewline).compactMap { rawLine in
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            let columns = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            let id = columns[0].trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty else { return nil }
            let name = columns.count > 1 ? columns[1].trimmingCharacters(in: .whitespaces) : id
            return Device(id: id, name: name.isEmpty ? id : name, platform: platform, kind: kind)
        }
    }
}

private struct SimctlList: Decodable {
    let devices: [String: [SimctlEntry]]
}

private struct SimctlEntry: Decodable {
    let udid: String
    let name: String
    let state: String
    let isAvailable: Bool?
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter DeviceListParserTests`
Expected: `Executed 9 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Command/DeviceListParser.swift Tests/LaunchdotCoreTests/Support/CommandFixtures.swift Tests/LaunchdotCoreTests/Fixtures Tests/LaunchdotCoreTests/DeviceListParserTests.swift
git commit -m "feat(command): parse simctl, adb and line-based device lists"
```

---

### Task 5: Pseudo-terminal mode for ChildProcess

Interactive CLIs only read keys when stdin is a terminal, so reload keys need a PTY. What changes in `ChildProcess`, and nothing else:

- `init` gains `usePseudoTerminal: Bool = false` as a defaulted last parameter. Every Plan 01 call site compiles unchanged and keeps using pipes.
- In PTY mode the pipes are not attached. `start()` calls `openpty` (via `PseudoTerminal`), gives the slave to the child as stdin/stdout/stderr, closes the parent's slave copy after spawn (otherwise EOF never arrives) and reads the master with a `DispatchSource` read source. Reading is done with `read(2)` and any result of 0 or a non-retryable error is end of output; `FileHandle.availableData` is not used on the master because it raises an Objective-C exception on read errors.
- `write(_:)` writes to the master. Writing before `start()` throws `ChildProcessError.notStarted`; writing after the terminal closed throws `terminalClosed`.
- The terminal is created with a 50x200 window size (`TIOCSWINSZ` through `openpty`) and with `ECHO` cleared so keys sent by Launchdot are not echoed into the log. Raw mode is not set; the child decides.
- Signals: in PTY mode `terminate` signals the whole process group when the child leads its own group (checked once after spawn, `getpgid(pid) == pid`), and sends one last SIGTERM to the group after the leader exits, so `npx`/`node` grandchildren do not linger. `Foundation.Process` has no controlling terminal, so the terminal driver never turns `0x03` into SIGINT; the byte is delivered to the program, which is what raw-mode CLIs expect.
- Exit reporting is unchanged: `onExit` fires after output reached EOF, capped at 1 s.

Existing `ChildProcessTests` are not modified and must keep passing.

**Files:**
- Create: `Sources/LaunchdotCore/Process/PseudoTerminal.swift`
- Modify: `Sources/LaunchdotCore/Process/ChildProcess.swift` (Plan 01, Task 7)
- Test: `Tests/LaunchdotCoreTests/ChildProcessPseudoTerminalTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/ChildProcessPseudoTerminalTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ChildProcessPseudoTerminalTests: XCTestCase {
    private func terminalShell(_ script: String) -> ChildProcess {
        ChildProcess(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", script],
            workingDirectory: FileManager.default.temporaryDirectory,
            environment: ProcessInfo.processInfo.environment,
            usePseudoTerminal: true
        )
    }

    private func text(_ output: LockedValue<Data>) -> String {
        String(decoding: output.value, as: UTF8.self)
    }

    func testChildSeesATerminalWithTheConfiguredSize() async throws {
        let output = LockedValue(Data())
        let exitStatus = LockedValue<Int32?>(nil)
        let child = terminalShell("test -t 0 && test -t 1 && echo tty-yes; stty size")
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { status in exitStatus.mutate { $0 = status } }
        )
        try await eventually { exitStatus.value != nil }
        XCTAssertTrue(text(output).contains("tty-yes"))
        XCTAssertTrue(text(output).contains("50 200"))
    }

    func testWritesReachTheChildWithoutEcho() async throws {
        let output = LockedValue(Data())
        let exitStatus = LockedValue<Int32?>(nil)
        let child = terminalShell("read line; echo \"got $line\"")
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { status in exitStatus.mutate { $0 = status } }
        )
        try child.write("hello\n")
        try await eventually { exitStatus.value != nil }
        XCTAssertEqual(text(output), "got hello\r\n")
    }

    func testWriteBeforeStartThrows() {
        let child = terminalShell("true")
        XCTAssertThrowsError(try child.write("x")) { error in
            XCTAssertEqual(error as? ChildProcessError, .notStarted)
        }
    }

    func testTerminateEscalatesWhenTermIsIgnored() async throws {
        let exited = LockedValue(false)
        let child = terminalShell("trap '' TERM; sleep 30")
        try child.start(onOutput: { _ in }, onExit: { _ in exited.mutate { $0 = true } })
        try await Task.sleep(for: .milliseconds(200))
        await child.terminate(grace: .zero)
        try await eventually { exited.value }
        XCTAssertFalse(child.isRunning)
    }

    func testTerminateAlsoStopsBackgroundGrandchildren() async throws {
        let output = LockedValue(Data())
        let child = terminalShell("sleep 60 & echo grandchild=$!; wait")
        try child.start(onOutput: { data in output.mutate { $0.append(data) } }, onExit: { _ in })
        try await eventually { text(output).contains("grandchild=") && output.value.last == 0x0A }
        let digits = text(output).drop { !$0.isNumber }.prefix { $0.isNumber }
        let grandchild = try XCTUnwrap(Int32(digits))
        await child.terminate(grace: .zero)
        try await eventually { kill(grandchild, 0) == -1 }
    }

    func testPipeModeIsUnchangedByDefault() async throws {
        let output = LockedValue(Data())
        let exitStatus = LockedValue<Int32?>(nil)
        let child = ChildProcess(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "test -t 0 && echo tty || echo pipe"],
            workingDirectory: FileManager.default.temporaryDirectory,
            environment: ProcessInfo.processInfo.environment
        )
        try child.start(
            onOutput: { data in output.mutate { $0.append(data) } },
            onExit: { status in exitStatus.mutate { $0 = status } }
        )
        try await eventually { exitStatus.value != nil }
        XCTAssertEqual(text(output), "pipe\n")
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter ChildProcessPseudoTerminalTests`
Expected: build failure, `extra argument 'usePseudoTerminal' in call`.

- [ ] **Step 3: Create PseudoTerminal**

`Sources/LaunchdotCore/Process/PseudoTerminal.swift`:

```swift
import Foundation

public enum ChildProcessError: Error, Equatable {
    case notStarted
    case pseudoTerminalUnavailable(Int32)
    case terminalClosed
    case writeFailed(Int32)
}

final class PseudoTerminal: @unchecked Sendable {
    static let rows: UInt16 = 50
    static let columns: UInt16 = 200
    private static let readChunkSize = 65_536

    private let master: Int32
    private let slave: Int32
    private let lock = NSLock()
    private var masterIsOpen = true
    private var slaveIsOpen = true
    private var source: DispatchSourceRead?

    init() throws {
        var masterDescriptor: Int32 = 0
        var slaveDescriptor: Int32 = 0
        var size = winsize(ws_row: Self.rows, ws_col: Self.columns, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&masterDescriptor, &slaveDescriptor, nil, nil, &size) == 0 else {
            throw ChildProcessError.pseudoTerminalUnavailable(errno)
        }
        master = masterDescriptor
        slave = slaveDescriptor
        _ = fcntl(master, F_SETFD, FD_CLOEXEC)
        _ = fcntl(slave, F_SETFD, FD_CLOEXEC)
        var attributes = termios()
        if tcgetattr(slave, &attributes) == 0 {
            attributes.c_lflag &= ~tcflag_t(ECHO)
            _ = tcsetattr(slave, TCSANOW, &attributes)
        }
    }

    var slaveHandle: FileHandle {
        FileHandle(fileDescriptor: slave, closeOnDealloc: false)
    }

    func closeSlave() {
        lock.withLock {
            guard slaveIsOpen else { return }
            slaveIsOpen = false
            close(slave)
        }
    }

    func beginReading(
        onOutput: @escaping @Sendable (Data) -> Void,
        onEnd: @escaping @Sendable () -> Void
    ) {
        let descriptor = master
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.readChunkSize)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .global(qos: .utility))
        source.setEventHandler {
            let count = read(descriptor, buffer, Self.readChunkSize)
            if count > 0 {
                onOutput(Data(bytes: buffer, count: count))
                return
            }
            if count < 0 && (errno == EINTR || errno == EAGAIN) {
                return
            }
            source.cancel()
        }
        source.setCancelHandler { [weak self] in
            buffer.deallocate()
            self?.closeMaster()
            onEnd()
        }
        lock.withLock { self.source = source }
        source.resume()
    }

    func write(_ data: Data) throws {
        try lock.withLock {
            guard masterIsOpen else { throw ChildProcessError.terminalClosed }
            try data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                var offset = 0
                while offset < raw.count {
                    let written = Darwin.write(master, base + offset, raw.count - offset)
                    if written < 0 {
                        if errno == EINTR { continue }
                        throw ChildProcessError.writeFailed(errno)
                    }
                    offset += written
                }
            }
        }
    }

    func shutDown() {
        closeSlave()
        let pending = lock.withLock { source }
        if let pending {
            pending.cancel()
        } else {
            closeMaster()
        }
    }

    private func closeMaster() {
        lock.withLock {
            guard masterIsOpen else { return }
            masterIsOpen = false
            close(master)
        }
    }
}
```

- [ ] **Step 4: Replace ChildProcess with the extended version**

Replace the whole content of `Sources/LaunchdotCore/Process/ChildProcess.swift`. Compared with Plan 01 the differences are: the `usePseudoTerminal` parameter and the stored `usePseudoTerminal`, `terminal`, `ownsProcessGroup` properties; the PTY branch in `init`, `start` and `write`; `terminate` returning early when the process is not running and routing signals through `send(_:)` and `reapProcessGroup()`; and the private helpers at the bottom.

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
    private let usePseudoTerminal: Bool
    private var terminal: PseudoTerminal?
    private var ownsProcessGroup = false

    public init(
        executable: URL,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String],
        usePseudoTerminal: Bool = false
    ) {
        _ = Self.ignoreBrokenPipe
        self.usePseudoTerminal = usePseudoTerminal
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        process.environment = environment
        if !usePseudoTerminal {
            process.standardInput = inputPipe
            process.standardOutput = outputPipe
            process.standardError = outputPipe
        }
    }

    public var processIdentifier: Int32 { process.processIdentifier }

    public var isRunning: Bool { process.isRunning }

    public func start(
        onOutput: @escaping @Sendable (Data) -> Void,
        onExit: @escaping @Sendable (Int32) -> Void
    ) throws {
        let reachedEndOfOutput = DispatchSemaphore(value: 0)
        let pseudoTerminal = try makePseudoTerminalIfNeeded()
        if let pseudoTerminal {
            let slave = pseudoTerminal.slaveHandle
            process.standardInput = slave
            process.standardOutput = slave
            process.standardError = slave
            pseudoTerminal.beginReading(onOutput: onOutput, onEnd: { reachedEndOfOutput.signal() })
        } else {
            outputPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    reachedEndOfOutput.signal()
                } else {
                    onOutput(data)
                }
            }
        }
        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            DispatchQueue.global(qos: .utility).async {
                _ = reachedEndOfOutput.wait(timeout: .now() + Self.eofWaitAfterExit)
                onExit(status)
            }
        }
        do {
            try process.run()
        } catch {
            pseudoTerminal?.shutDown()
            throw error
        }
        if let pseudoTerminal {
            pseudoTerminal.closeSlave()
            let leadsOwnGroup = getpgid(process.processIdentifier) == process.processIdentifier
            writeLock.withLock { ownsProcessGroup = leadsOwnGroup }
        }
    }

    public func write(_ text: String) throws {
        try writeLock.withLock {
            if usePseudoTerminal {
                guard let terminal else { throw ChildProcessError.notStarted }
                try terminal.write(Data(text.utf8))
            } else {
                try inputPipe.fileHandleForWriting.write(contentsOf: Data(text.utf8))
            }
        }
    }

    public func terminate(grace: Duration) async {
        guard process.isRunning else { return }
        if await waitForExit(upTo: grace) {
            reapProcessGroup()
            return
        }
        send(SIGTERM)
        if await waitForExit(upTo: Self.termToKillDelay) {
            reapProcessGroup()
            return
        }
        send(SIGKILL)
        _ = await waitForExit(upTo: .seconds(1))
        reapProcessGroup()
    }

    private var leadsOwnGroup: Bool {
        writeLock.withLock { ownsProcessGroup }
    }

    private func send(_ signalNumber: Int32) {
        guard process.isRunning else { return }
        let identifier = process.processIdentifier
        if leadsOwnGroup {
            killpg(identifier, signalNumber)
        } else {
            kill(identifier, signalNumber)
        }
    }

    private func reapProcessGroup() {
        guard leadsOwnGroup else { return }
        killpg(process.processIdentifier, SIGTERM)
    }

    private func makePseudoTerminalIfNeeded() throws -> PseudoTerminal? {
        guard usePseudoTerminal else { return nil }
        let created = try PseudoTerminal()
        writeLock.withLock { terminal = created }
        return created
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

- [ ] **Step 5: Run the new and the existing process tests**

Run: `swift test --filter "ChildProcessPseudoTerminalTests|ChildProcessTests"`
Expected: `Executed 6 tests` and `Executed 5 tests`, 0 failures (the two escalation tests take about 2 s each).

- [ ] **Step 6: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/Process/PseudoTerminal.swift Sources/LaunchdotCore/Process/ChildProcess.swift Tests/LaunchdotCoreTests/ChildProcessPseudoTerminalTests.swift
git commit -m "feat(core): run child processes in a pseudo-terminal when asked"
```

---

### Task 6: Ready matcher

The `ready` regex is matched against each cleaned output line. If it has a first capture group, the captured text is parsed as the session web URL.

**Files:**
- Create: `Sources/LaunchdotCore/Command/ReadyMatcher.swift`
- Test: `Tests/LaunchdotCoreTests/ReadyMatcherTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/ReadyMatcherTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ReadyMatcherTests: XCTestCase {
    func testMatchesLiteralPhrase() throws {
        let matcher = try ReadyMatcher(pattern: "Logs for your project will appear below")
        XCTAssertEqual(matcher.match(in: "Logs for your project will appear below. Press Ctrl+C to exit."), ReadyMatch(url: nil))
        XCTAssertNil(matcher.match(in: "Building..."))
    }

    func testCapturesFirstGroupAsUrl() throws {
        let matcher = try ReadyMatcher(pattern: "Local:\\s+(https?://\\S+)")
        XCTAssertEqual(matcher.match(in: "➜  Local:   http://localhost:5173/"), ReadyMatch(url: URL(string: "http://localhost:5173/")))
    }

    func testAlternation() throws {
        let matcher = try ReadyMatcher(pattern: "Dev server ready|Welcome to Metro")
        XCTAssertNotNil(matcher.match(in: "Welcome to Metro v0.80"))
        XCTAssertNotNil(matcher.match(in: "Dev server ready. Press Ctrl+C to exit."))
    }

    func testCapturedGroupThatIsNotAUrlStillMatches() throws {
        let matcher = try ReadyMatcher(pattern: "port (\\d+)")
        XCTAssertEqual(matcher.match(in: "listening on port 8081"), ReadyMatch(url: URL(string: "8081")))
    }

    func testInvalidPatternThrows() {
        XCTAssertThrowsError(try ReadyMatcher(pattern: "(["))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ReadyMatcherTests`
Expected: build failure, `cannot find 'ReadyMatcher' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Command/ReadyMatcher.swift`:

```swift
import Foundation

struct ReadyMatch: Equatable, Sendable {
    let url: URL?
}

struct ReadyMatcher: @unchecked Sendable {
    private let expression: NSRegularExpression

    init(pattern: String) throws {
        expression = try NSRegularExpression(pattern: pattern)
    }

    func match(in line: String) -> ReadyMatch? {
        let range = NSRange(line.startIndex..., in: line)
        guard let result = expression.firstMatch(in: line, range: range) else { return nil }
        guard result.numberOfRanges > 1,
              let captured = Range(result.range(at: 1), in: line)
        else { return ReadyMatch(url: nil) }
        return ReadyMatch(url: URL(string: String(line[captured])))
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ReadyMatcherTests`
Expected: `Executed 5 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Command/ReadyMatcher.swift Tests/LaunchdotCoreTests/ReadyMatcherTests.swift
git commit -m "feat(command): match ready pattern and capture web url"
```

---

### Task 7: CommandRunHandle and CommandProvider.run

`CommandProvider.run` renders the command for the device's platform, spawns `/bin/sh -c <command>` in `project.runDirectory` with the captured environment plus `TERM=xterm-256color` (only if the environment has no `TERM`), in PTY mode, and returns a `CommandRunHandle`. The handle follows the status mapping in "Contracts this plan fixes". A non-zero exit that was not requested through `stop()` yields `.failed("Command exited with code N")` before `.exited(N)`.

The fixture `fake-interactive.sh` behaves like an Expo/Vite dev server: it requires a tty on stdin, switches the terminal to raw mode (`-isig -icanon -echo`) like libuv does, prints its arguments, a ready line (or a colored Vite `Local:` line in `vite` mode, or nothing in `silent` mode), then reads one byte at a time and answers `key:r`, `key:R`, and on `0x03` prints `key:ctrl-c` and exits 0. It reads with `dd` because bash's `read -n1` swallows `0x03`.

**Files:**
- Create: `Sources/LaunchdotCore/Command/CommandRunHandle.swift`
- Create: `Sources/LaunchdotCore/Command/CommandProvider.swift`
- Create: `Tests/LaunchdotCoreTests/Fixtures/fake-interactive.sh`
- Test: `Tests/LaunchdotCoreTests/CommandProviderTests.swift`

- [ ] **Step 1: Create the fake interactive script**

`Tests/LaunchdotCoreTests/Fixtures/fake-interactive.sh`:

```bash
#!/bin/bash
mode="$1"
if [ ! -t 0 ]; then
  echo "stdin is not a tty"
  exit 2
fi
stty -isig -icanon -echo min 1
echo "args: ${*:2}"
echo "Starting Metro Bundler"
sleep 0.2
case "$mode" in
  vite)
    printf '  \033[32m➜\033[39m  \033[1mLocal\033[22m:   \033[36mhttp://localhost:\033[1m5173\033[22m/\033[39m\n'
    ;;
  silent)
    ;;
  *)
    echo "Logs for your project will appear below. Press Ctrl+C to exit."
    ;;
esac
while true; do
  key=$(dd bs=1 count=1 2>/dev/null | od -An -tx1 | tr -d ' ')
  case "$key" in
    72) echo "key:r" ;;
    52) echo "key:R" ;;
    03) echo "key:ctrl-c"; exit 0 ;;
    "") exit 0 ;;
  esac
done
```

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/CommandProviderTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class CommandProviderTests: XCTestCase {
    private let environment = ProcessInfo.processInfo.environment
    private let project = Project(name: "demo", root: FileManager.default.temporaryDirectory, provider: .command)
    private let localDevice = Device(id: "sim-1", name: "Local", platform: .ios, kind: .simulator)

    private func fakeCommand(_ mode: String, arguments: String = "") throws -> String {
        let script = try CommandFixtures.url("fake-interactive.sh")
        return "/bin/bash \(ShellQuoting.quote(script.path)) \(mode) \(arguments)"
    }

    private func collect(_ iterator: inout AsyncStream<RunEvent>.Iterator, until stop: (RunEvent) -> Bool) async -> [RunEvent] {
        var collected: [RunEvent] = []
        while let event = await iterator.next() {
            collected.append(event)
            if stop(event) { break }
        }
        return collected
    }

    private func isStarted(_ event: RunEvent) -> Bool {
        if case .started = event { return true }
        return false
    }

    private func logs(_ events: [RunEvent]) -> [String] {
        events.compactMap { if case .log(let line) = $0 { return line } else { return nil } }
    }

    func testRunFlipsToRunningOnReadyThenReloadsRestartsAndStopsThroughKeys() async throws {
        let config = CommandProviderConfig(
            run: try fakeCommand("expo", arguments: "{device} {port}"),
            keys: CommandKeys(reload: "r", restart: "R", stop: "^C"),
            ready: "Logs for your project will appear below"
        )
        let handle = try await CommandProvider(config: config, environment: environment)
            .run(project: project, target: Target(name: "default"), device: localDevice)
        var events = handle.events.makeAsyncIterator()

        let startup = await collect(&events) { isStarted($0) }
        XCTAssertEqual(startup.first, .progress("Running \(try fakeCommand("expo", arguments: "sim-1 5173"))"))
        XCTAssertTrue(logs(startup).contains("args: sim-1 5173"))
        XCTAssertTrue(logs(startup).contains("Logs for your project will appear below. Press Ctrl+C to exit."))
        XCTAssertEqual(startup.last, .started(url: nil))

        let reload = try await handle.hotReload()
        XCTAssertEqual(reload, .zero)
        let afterReload = await collect(&events) { $0 == .log("key:r") }
        XCTAssertTrue(afterReload.contains(.reloaded(.zero)))

        let restart = try await handle.hotRestart()
        XCTAssertEqual(restart, .zero)
        _ = await collect(&events) { $0 == .log("key:R") }

        await handle.stop()
        let shutdown = await collect(&events) { _ in false }
        XCTAssertTrue(shutdown.contains(.log("key:ctrl-c")))
        XCTAssertFalse(shutdown.contains { if case .failed = $0 { return true } else { return false } })
        XCTAssertEqual(shutdown.last, .exited(0))
    }

    func testVitePresetCapturesWebUrlFromColoredOutput() async throws {
        let config = CommandProviderConfig(preset: .vite, run: try fakeCommand("vite"))
        let device = Device(id: "browser", name: "Browser", platform: .web, kind: .browser)
        let handle = try await CommandProvider(config: config, environment: environment)
            .run(project: project, target: Target(name: "default"), device: device)
        var events = handle.events.makeAsyncIterator()
        let startup = await collect(&events) { isStarted($0) }
        XCTAssertTrue(logs(startup).contains("  ➜  Local:   http://localhost:5173/"))
        XCTAssertEqual(startup.last, .started(url: URL(string: "http://localhost:5173/")))
        await handle.stop()
        _ = await collect(&events) { _ in false }
    }

    func testReloadBeforeReadyThrowsNotReady() async throws {
        let config = CommandProviderConfig(
            run: try fakeCommand("silent"),
            keys: CommandKeys(reload: "r"),
            ready: "this never appears"
        )
        let handle = try await CommandProvider(config: config, environment: environment)
            .run(project: project, target: Target(name: "default"), device: localDevice)
        do {
            _ = try await handle.hotReload()
            XCTFail("Expected hotReload to throw")
        } catch let error as CommandRunError {
            XCTAssertEqual(error, .notReady)
        }
        await handle.stop()
    }

    func testMissingKeyThrowsKeyNotConfigured() async throws {
        let config = CommandProviderConfig(run: try fakeCommand("expo"))
        let handle = try await CommandProvider(config: config, environment: environment)
            .run(project: project, target: Target(name: "default"), device: localDevice)
        var events = handle.events.makeAsyncIterator()
        _ = await collect(&events) { isStarted($0) }
        do {
            _ = try await handle.hotRestart()
            XCTFail("Expected hotRestart to throw")
        } catch let error as CommandRunError {
            XCTAssertEqual(error, .keyNotConfigured(.restart))
        }
        await handle.stop()
    }

    func testNonZeroExitBeforeStopReportsFailure() async throws {
        let config = CommandProviderConfig(run: "echo boom; exit 4")
        let handle = try await CommandProvider(config: config, environment: environment)
            .run(project: project, target: Target(name: "default"), device: localDevice)
        var events = handle.events.makeAsyncIterator()
        let all = await collect(&events) { _ in false }
        XCTAssertTrue(all.contains(.log("boom")))
        XCTAssertTrue(all.contains(.failed("Command exited with code 4")))
        XCTAssertEqual(all.last, .exited(4))
        do {
            _ = try await handle.hotReload()
            XCTFail("Expected hotReload to throw")
        } catch let error as CommandRunError {
            XCTAssertEqual(error, .notRunning)
        }
    }

    func testRunWithoutCommandForPlatformThrows() async {
        let provider = CommandProvider(config: CommandProviderConfig(preset: .expo), environment: environment)
        let browser = Device(id: "browser", name: "Browser", platform: .web, kind: .browser)
        do {
            _ = try await provider.run(project: project, target: Target(name: "default"), device: browser)
            XCTFail("Expected run to throw")
        } catch let error as CommandProviderError {
            XCTAssertEqual(error, .noRunCommand(.web))
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter CommandProviderTests`
Expected: build failure, `cannot find 'CommandProvider' in scope`.

- [ ] **Step 4: Implement the handle**

`Sources/LaunchdotCore/Command/CommandRunHandle.swift`:

```swift
import Foundation

public enum CommandKeyAction: String, Sendable {
    case reload
    case restart
}

public enum CommandRunError: Error, Equatable {
    case notRunning
    case notReady
    case keyNotConfigured(CommandKeyAction)
}

public actor CommandRunHandle: RunHandle {
    private enum ProcessOutput: Sendable {
        case data(Data)
        case exit(Int32)
    }

    private enum Phase {
        case building
        case running
        case exited
    }

    private static let gracefulStopTimeout: Duration = .seconds(3)

    public nonisolated let events: AsyncStream<RunEvent>
    private let eventContinuation: AsyncStream<RunEvent>.Continuation
    private let process: ChildProcess
    private let command: String
    private let keys: ResolvedKeys
    private let ready: ReadyMatcher?
    private var splitter = LineSplitter()
    private var phase = Phase.building
    private var stopRequested = false

    init(process: ChildProcess, command: String, keys: ResolvedKeys, readyPattern: String?) throws {
        self.process = process
        self.command = command
        self.keys = keys
        ready = try readyPattern.map(ReadyMatcher.init(pattern:))
        let (stream, continuation) = AsyncStream.makeStream(of: RunEvent.self, bufferingPolicy: .unbounded)
        events = stream
        eventContinuation = continuation
    }

    func start() throws {
        let (output, outputContinuation) = AsyncStream.makeStream(of: ProcessOutput.self, bufferingPolicy: .unbounded)
        eventContinuation.yield(.progress("Running \(command)"))
        try process.start(
            onOutput: { data in outputContinuation.yield(.data(data)) },
            onExit: { status in
                outputContinuation.yield(.exit(status))
                outputContinuation.finish()
            }
        )
        if ready == nil {
            phase = .running
            eventContinuation.yield(.started(url: nil))
        }
        Task {
            for await chunk in output {
                await self.consume(chunk)
            }
        }
    }

    public func hotReload() async throws -> Duration {
        try send(keys.reload, action: .reload)
    }

    public func hotRestart() async throws -> Duration {
        try send(keys.restart, action: .restart)
    }

    public func stop() async {
        stopRequested = true
        guard phase != .exited else { return }
        try? process.write(keys.stop.text)
        await process.terminate(grace: Self.gracefulStopTimeout)
    }

    private func send(_ key: KeySequence?, action: CommandKeyAction) throws -> Duration {
        switch phase {
        case .exited: throw CommandRunError.notRunning
        case .building: throw CommandRunError.notReady
        case .running: break
        }
        guard let key else { throw CommandRunError.keyNotConfigured(action) }
        try process.write(key.text)
        eventContinuation.yield(.reloaded(.zero))
        return .zero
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

    private func handle(line rawLine: String) {
        let line = TerminalText.clean(rawLine)
        if line.isEmpty && !rawLine.isEmpty { return }
        eventContinuation.yield(.log(line))
        guard phase == .building, let match = ready?.match(in: line) else { return }
        phase = .running
        eventContinuation.yield(.started(url: match.url))
    }

    private func finish(status: Int32) {
        phase = .exited
        if status != 0 && !stopRequested {
            eventContinuation.yield(.failed("Command exited with code \(status)"))
        }
        eventContinuation.yield(.exited(status))
        eventContinuation.finish()
    }
}
```

- [ ] **Step 5: Implement the provider**

`Sources/LaunchdotCore/Command/CommandProvider.swift`:

```swift
import Foundation

public enum CommandProviderError: Error, Equatable {
    case noRunCommand(DevicePlatform)
    case deviceCommandFailed(command: String, status: Int32)
    case deviceCommandTimedOut(command: String)
}

public struct CommandProvider: Provider {
    private static let shell = URL(fileURLWithPath: "/bin/sh")
    private static let terminalTypeKey = "TERM"
    private static let terminalType = "xterm-256color"

    public let kind: ProviderKind = .command
    public let config: CommandProviderConfig
    let environment: [String: String]

    public init(config: CommandProviderConfig, environment: [String: String]) {
        self.config = config
        self.environment = environment
    }

    public func run(project: Project, target: Target, device: Device) async throws -> any RunHandle {
        let resolved = try config.resolved()
        guard let template = resolved.run.command(for: device.platform) else {
            throw CommandProviderError.noRunCommand(device.platform)
        }
        let command = CommandTemplate.render(template, device: device, port: target.webPort)
        let process = ChildProcess(
            executable: Self.shell,
            arguments: ["-c", command],
            workingDirectory: project.runDirectory,
            environment: environment.merging([Self.terminalTypeKey: Self.terminalType]) { current, _ in current },
            usePseudoTerminal: true
        )
        let handle = try CommandRunHandle(
            process: process,
            command: command,
            keys: resolved.keys,
            readyPattern: resolved.readyPattern
        )
        try await handle.start()
        return handle
    }
}
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter CommandProviderTests`
Expected: `Executed 6 tests, with 0 failures` (about 7 s; the PTY tests wait on the fake script).

- [ ] **Step 7: Commit**

```bash
git add Sources/LaunchdotCore/Command/CommandRunHandle.swift Sources/LaunchdotCore/Command/CommandProvider.swift Tests/LaunchdotCoreTests/Fixtures/fake-interactive.sh Tests/LaunchdotCoreTests/CommandProviderTests.swift
git commit -m "feat(command): run commands in a pseudo-terminal and send reload keys"
```

---

### Task 8: Device listing: ShellCommand, listDevices and devices()

`listDevices(in:)` runs every device source of the resolved config through `/bin/sh -c` (15 s timeout, stderr discarded, so adb's `* daemon started` noise never reaches the parser), parses each with its format and concatenates the results in source order. Failures throw `CommandProviderError.deviceCommandFailed` or `.deviceCommandTimedOut`. `devices()` is the spec's `Provider.devices()` shape: a stream that yields one list and finishes. There is deliberately no polling (spec §11.6: never poll devices without a reason); callers refresh by asking again. `devices()` has no project, so it runs in the home directory and yields `[]` when the command fails; project-aware callers (picker, CLI, MCP) use `listDevices(in:)` with `project.runDirectory` and see the error.

**Files:**
- Create: `Sources/LaunchdotCore/Command/ShellCommand.swift`
- Create: `Sources/LaunchdotCore/Command/CommandProvider+Devices.swift`
- Test: `Tests/LaunchdotCoreTests/CommandProviderDevicesTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/CommandProviderDevicesTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class CommandProviderDevicesTests: XCTestCase {
    private let environment = ProcessInfo.processInfo.environment

    func testListDevicesRunsEverySourceAndMergesResults() async throws {
        let lines = try CommandFixtures.url("lines.txt")
        let config = CommandProviderConfig(
            devices: "cat \(ShellQuoting.quote(lines.path))",
            devicesFormat: .lines,
            devicesPlatform: .web,
            run: "true"
        )
        let devices = try await CommandProvider(config: config, environment: environment)
            .listDevices(in: FileManager.default.temporaryDirectory)
        XCTAssertEqual(devices.map(\.id), ["sim-1", "browser", "chrome"])
        XCTAssertTrue(devices.allSatisfy { $0.platform == .web && $0.kind == .browser })
    }

    func testListDevicesReportsFailingCommand() async {
        let config = CommandProviderConfig(devices: "exit 7", run: "true")
        do {
            _ = try await CommandProvider(config: config, environment: environment)
                .listDevices(in: FileManager.default.temporaryDirectory)
            XCTFail("Expected listDevices to throw")
        } catch let error as CommandProviderError {
            XCTAssertEqual(error, .deviceCommandFailed(command: "exit 7", status: 7))
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testDevicesStreamYieldsOnceThenFinishes() async throws {
        let config = CommandProviderConfig(devices: "printf 'a\\tAlpha\\n'", devicesFormat: .lines, run: "true")
        var iterator = CommandProvider(config: config, environment: environment).devices().makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertEqual(first?.map(\.id), ["a"])
        let second = await iterator.next()
        XCTAssertNil(second)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter CommandProviderDevicesTests`
Expected: build failure, `value of type 'CommandProvider' has no member 'listDevices'`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Command/ShellCommand.swift`:

```swift
import Foundation

enum ShellCommandError: Error, Equatable {
    case timedOut
    case failed(status: Int32)
}

enum ShellCommand {
    private static let shell = URL(fileURLWithPath: "/bin/sh")
    private static let eofWait: DispatchTimeInterval = .seconds(1)

    static func output(
        of command: String,
        in directory: URL,
        environment: [String: String],
        timeout: Duration
    ) async throws -> String {
        let process = Process()
        let pipe = Pipe()
        let collected = LockedData()
        let reachedEndOfOutput = DispatchSemaphore(value: 0)
        let didTimeOut = LockedFlag()

        process.executableURL = shell
        process.arguments = ["-c", command]
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                reachedEndOfOutput.signal()
            } else {
                collected.append(data)
            }
        }

        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { finished in
                DispatchQueue.global(qos: .utility).async {
                    _ = reachedEndOfOutput.wait(timeout: .now() + eofWait)
                    continuation.resume(returning: finished.terminationStatus)
                }
            }
            do {
                try process.run()
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(throwing: error)
                return
            }
            let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds) {
                if process.isRunning {
                    didTimeOut.set()
                    process.terminate()
                }
            }
        }

        if didTimeOut.value { throw ShellCommandError.timedOut }
        guard status == 0 else { throw ShellCommandError.failed(status: status) }
        return String(decoding: collected.value, as: UTF8.self)
    }
}

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.withLock { data.append(chunk) }
    }

    var value: Data { lock.withLock { data } }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func set() {
        lock.withLock { flag = true }
    }

    var value: Bool { lock.withLock { flag } }
}
```

`Sources/LaunchdotCore/Command/CommandProvider+Devices.swift`:

```swift
import Foundation

extension CommandProvider {
    private static let deviceCommandTimeout: Duration = .seconds(15)

    public func devices() -> AsyncStream<[Device]> {
        let provider = self
        return AsyncStream { continuation in
            let task = Task {
                let home = FileManager.default.homeDirectoryForCurrentUser
                let devices = (try? await provider.listDevices(in: home)) ?? []
                continuation.yield(devices)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func listDevices(in directory: URL) async throws -> [Device] {
        let sources = try config.resolved().deviceSources
        var devices: [Device] = []
        for source in sources {
            let output: String
            do {
                output = try await ShellCommand.output(
                    of: source.command,
                    in: directory,
                    environment: environment,
                    timeout: Self.deviceCommandTimeout
                )
            } catch ShellCommandError.timedOut {
                throw CommandProviderError.deviceCommandTimedOut(command: source.command)
            } catch ShellCommandError.failed(let status) {
                throw CommandProviderError.deviceCommandFailed(command: source.command, status: status)
            }
            devices += try DeviceListParser.parse(output, format: source.format, platform: source.platform)
        }
        return devices
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter CommandProviderDevicesTests`
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Command/ShellCommand.swift Sources/LaunchdotCore/Command/CommandProvider+Devices.swift Tests/LaunchdotCoreTests/CommandProviderDevicesTests.swift
git commit -m "feat(command): list devices from configured commands"
```

---

### Task 9: ProjectDetector conformance

**Requires Plan 02** (`ProjectDetector`, `DetectedProject`, `ConfigSource`). Detection reads `package.json` into a typed manifest and looks at the names in `dependencies` and `devDependencies`. Order of precedence: `expo`, then `react-native`, then `vite` (Expo projects also depend on `react-native`). A detected project is `Project(provider: .command)` named after `package.json`'s `name` (folder name when absent), with a single `default` target and `ConfigSource.detected`. `CommandProvider.detect(at:)` ignores the instance's own config, so one `CommandProvider(config: CommandProviderConfig(), environment: env)` in the `detectors:` list of `ProjectCatalog` is enough to find command projects. Plan 02 gives `.launchdot.yml` precedence over detection, so no extra rule is needed here. This plan does not touch the app: Plan 04's `AppDelegate.rebuildCatalog()` registers only `FlutterProvider`, and `AppModel` builds every run through a single provider factory, so adding the detector and routing `provider: command` projects to `CommandProvider.provider(forRoot:block:environment:)` at run time is app wiring outside plans 01–12 (listed as an open item in the roadmap).

**Files:**
- Create: `Sources/LaunchdotCore/Command/DetectedProject+Command.swift`
- Create: `Sources/LaunchdotCore/Command/PresetDetector.swift`
- Test: `Tests/LaunchdotCoreTests/PresetDetectorTests.swift`

- [ ] **Step 1: Check the Plan 02 types exist**

Run: `grep -rn "protocol ProjectDetector\|struct DetectedProject\|enum ConfigSource" Sources/LaunchdotCore`
Expected: three matches. If one is missing, Plan 02 is not merged yet; stop and finish Plan 02 first.

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/PresetDetectorTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class PresetDetectorTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("preset-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func writeManifest(_ json: String) throws {
        try json.write(to: directory.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
    }

    func testExpoWinsOverReactNative() throws {
        try writeManifest(#"{"name":"mobile","dependencies":{"expo":"~52.0.0","react-native":"0.76.0"}}"#)
        XCTAssertEqual(PresetDetector.preset(at: directory), .expo)
    }

    func testReactNativeInDependencies() throws {
        try writeManifest(#"{"dependencies":{"react-native":"0.76.0"}}"#)
        XCTAssertEqual(PresetDetector.preset(at: directory), .reactNative)
    }

    func testViteInDevDependencies() throws {
        try writeManifest(#"{"name":"site","devDependencies":{"vite":"^5.4.0"}}"#)
        XCTAssertEqual(PresetDetector.preset(at: directory), .vite)
    }

    func testUnrelatedPackageIsNotDetected() throws {
        try writeManifest(#"{"name":"lib","dependencies":{"lodash":"4.17.21"}}"#)
        XCTAssertNil(PresetDetector.preset(at: directory))
    }

    func testMissingOrBrokenManifestIsNotDetected() throws {
        XCTAssertNil(PresetDetector.preset(at: directory))
        try writeManifest("{ nope")
        XCTAssertNil(PresetDetector.preset(at: directory))
    }

    func testProviderDetectReturnsCommandProject() async throws {
        try writeManifest(#"{"name":"site","devDependencies":{"vite":"^5.4.0"}}"#)
        let provider = CommandProvider(config: CommandProviderConfig(), environment: [:])
        let detected = await provider.detect(at: directory)
        XCTAssertEqual(detected?.project.name, "site")
        XCTAssertEqual(detected?.project.provider, .command)
        XCTAssertEqual(detected?.project.root, directory)
        XCTAssertEqual(detected?.targets, [Target(name: "default")])
        XCTAssertEqual(detected?.source, .detected)
    }

    func testProjectNameFallsBackToFolderName() async throws {
        try writeManifest(#"{"dependencies":{"expo":"~52.0.0"}}"#)
        let provider = CommandProvider(config: CommandProviderConfig(), environment: [:])
        let detected = await provider.detect(at: directory)
        XCTAssertEqual(detected?.project.name, directory.lastPathComponent)
    }

    func testProviderDetectIgnoresNonMatchingFolder() async {
        let provider = CommandProvider(config: CommandProviderConfig(), environment: [:])
        let detected = await provider.detect(at: directory)
        XCTAssertNil(detected)
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter PresetDetectorTests`
Expected: build failure, `cannot find 'PresetDetector' in scope`.

- [ ] **Step 4: Implement**

`Sources/LaunchdotCore/Command/DetectedProject+Command.swift`:

```swift
import Foundation

extension DetectedProject {
    static let commandDefaultTargetName = "default"

    static func command(name: String, root: URL, workingDirectory: String? = nil, source: ConfigSource) -> DetectedProject {
        DetectedProject(
            project: Project(name: name, root: root, workingDirectory: workingDirectory, provider: .command),
            targets: [Target(name: commandDefaultTargetName)],
            source: source
        )
    }
}
```

`Sources/LaunchdotCore/Command/PresetDetector.swift`:

```swift
import Foundation

public enum PresetDetector {
    private static let manifestFileName = "package.json"

    public static func preset(at root: URL) -> CommandPreset? {
        guard let manifest = manifest(at: root) else { return nil }
        let dependencies = manifest.dependencyNames
        return CommandPreset.detectionOrder.first { dependencies.contains($0.definition.dependencyName) }
    }

    public static func detect(at root: URL) -> DetectedProject? {
        guard let manifest = manifest(at: root), preset(at: root) != nil else { return nil }
        let name = manifest.name ?? root.lastPathComponent
        return .command(name: name, root: root, source: .detected)
    }

    private static func manifest(at root: URL) -> PackageManifest? {
        let url = root.appendingPathComponent(manifestFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(PackageManifest.self, from: data)
    }
}

extension CommandProvider: ProjectDetector {
    public func detect(at root: URL) async -> DetectedProject? {
        PresetDetector.detect(at: root)
    }
}

struct PackageManifest: Decodable {
    let name: String?
    let dependencies: [String: String]?
    let devDependencies: [String: String]?

    var dependencyNames: Set<String> {
        Set((dependencies ?? [:]).keys).union((devDependencies ?? [:]).keys)
    }
}
```

If Plan 02 declared `DetectedProject` with an explicit `public init` taking different argument labels, adapt only the call inside `DetectedProject.command(...)`; nothing else in this plan constructs a `DetectedProject`.

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter PresetDetectorTests`
Expected: `Executed 8 tests, with 0 failures`.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Command/DetectedProject+Command.swift Sources/LaunchdotCore/Command/PresetDetector.swift Tests/LaunchdotCoreTests/PresetDetectorTests.swift
git commit -m "feat(command): detect expo, react-native and vite projects"
```

---

### Task 10: Plug the command block into ProjectBlock

**Requires Plan 02.** Plan 02 owns the config types in `Sources/LaunchdotCore/Config/LaunchdotConfig.swift`: `LaunchdotConfig` holds `blocks: [ProjectBlock]` (one block for a single-project file, one per entry of `projects:`), and `ProjectBlock` decodes `name`, `provider`, `cwd`, `fvm`, `web` and `targets` in an explicit `init(from:)`. The command keys sit flat in the same block as `provider:` and `cwd:` (spec §4.4), so this task adds exactly one stored property to `ProjectBlock`, decoded from the same decoder:

```swift
public let command: CommandProviderConfig?
```

It is non-nil if and only if the block's `provider` is `command`. Flutter keys (`targets`, `web`, `fvm`) are ignored by `CommandProviderConfig` because its synthesized decoding only reads its own keys, and the command keys are ignored by `ProjectBlock`'s own `CodingKeys` for the same reason. A `projects:` entry is a `ProjectBlock` too, so each entry gets its own `command`.

No change to `ConfigLoader` is needed: Plan 02's `ConfigLoader.detectedProject(from:root:)` already maps a block with `provider: command` to `Project(provider: .command)` with the normalized `cwd`, a single `default` target and `ConfigSource.file`. The test below pins that behavior.

**Files:**
- Modify: `Sources/LaunchdotCore/Config/LaunchdotConfig.swift` (Plan 02, `ProjectBlock` only)
- Create: `Sources/LaunchdotCore/Command/CommandProvider+Config.swift`
- Test: `Tests/LaunchdotCoreTests/CommandConfigFileTests.swift`

- [ ] **Step 1: Confirm Plan 02's config shape**

Run: `grep -n "public struct ProjectBlock\|public let provider: ProviderKind?\|provider = try container.decodeIfPresent(ProviderKind.self, forKey: .provider)\|public let blocks: \[ProjectBlock\]\|config.blocks.map" Sources/LaunchdotCore/Config/LaunchdotConfig.swift Sources/LaunchdotCore/Config/ConfigLoader.swift`
Expected: five matches: `public struct ProjectBlock`, `public let provider: ProviderKind?`, the `provider = try container.decodeIfPresent(...)` line inside `ProjectBlock.init(from:)`, `public let blocks: [ProjectBlock]` in `LaunchdotConfig.swift`, and `config.blocks.map { detectedProject(from: $0, root: root) }` in `ConfigLoader.swift`. If any is missing, Plan 02 is not merged; stop and finish Plan 02 first.

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/CommandConfigFileTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class CommandConfigFileTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("config-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ name: String, _ content: String) throws {
        try content.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    func testCommandBlockDecodesFromYaml() throws {
        try write(ConfigLoader.fileName, """
        provider: command
        preset: expo
        devices: "xcrun simctl list devices booted -j"
        devicesFormat: simctl-json
        keys:
          restart: R
          stop: "^C"
        ready: "Logs for your project will appear below"
        """)
        let config = try XCTUnwrap(try ConfigLoader.load(at: root))
        let command = try XCTUnwrap(config.blocks.first?.command)
        XCTAssertEqual(command.preset, .expo)
        XCTAssertEqual(command.devicesFormat, .simctlJSON)
        XCTAssertEqual(command.keys, CommandKeys(reload: nil, restart: "R", stop: "^C"))
        XCTAssertEqual(command.ready, "Logs for your project will appear below")
    }

    func testEachProjectsEntryGetsItsOwnCommand() throws {
        try write(ConfigLoader.fileName, """
        projects:
          - name: web
            provider: command
            preset: vite
          - name: app
            provider: flutter
            cwd: packages/app
        """)
        let config = try XCTUnwrap(try ConfigLoader.load(at: root))
        XCTAssertEqual(config.blocks.count, 2)
        XCTAssertEqual(config.blocks[0].command?.preset, .vite)
        XCTAssertNil(config.blocks[1].command)
    }

    func testCommandBlockBecomesACommandProject() throws {
        try write(ConfigLoader.fileName, "provider: command\npreset: vite\n")
        let config = try XCTUnwrap(try ConfigLoader.load(at: root))
        let projects = ConfigLoader.projects(from: config, root: root)
        XCTAssertEqual(projects.count, 1)
        XCTAssertEqual(projects.first?.project.provider, .command)
        XCTAssertEqual(projects.first?.targets, [Target(name: "default")])
        XCTAssertEqual(projects.first?.source, .file)
    }

    func testFlutterBlockHasNoCommand() throws {
        try write(ConfigLoader.fileName, "provider: flutter\ncwd: packages/app\n")
        let config = try XCTUnwrap(try ConfigLoader.load(at: root))
        XCTAssertNil(config.blocks.first?.command)
    }

    func testProviderComesFromConfigWhenPresent() throws {
        try write(ConfigLoader.fileName, "provider: command\npreset: expo\n")
        let config = try ConfigLoader.load(at: root)
        let provider = CommandProvider.provider(forRoot: root, block: config?.blocks.first, environment: [:])
        XCTAssertEqual(provider?.config.preset, .expo)
    }

    func testProviderFallsBackToDetectionWithoutConfig() throws {
        try write("package.json", #"{"devDependencies":{"vite":"^5.4.0"}}"#)
        let provider = CommandProvider.provider(forRoot: root, block: nil, environment: [:])
        XCTAssertEqual(provider?.config, CommandProviderConfig(preset: .vite))
    }

    func testNonCommandConfigNeverFallsBackToDetection() throws {
        try write(ConfigLoader.fileName, "provider: flutter\n")
        try write("package.json", #"{"devDependencies":{"vite":"^5.4.0"}}"#)
        let config = try ConfigLoader.load(at: root)
        XCTAssertNil(CommandProvider.provider(forRoot: root, block: config?.blocks.first, environment: [:]))
    }

    func testNoConfigAndNoManifestMeansNoProvider() {
        XCTAssertNil(CommandProvider.provider(forRoot: root, block: nil, environment: [:]))
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter CommandConfigFileTests`
Expected: build failure, `value of type 'ProjectBlock' has no member 'command'`.

- [ ] **Step 4: Add the `command` field to ProjectBlock**

In `Sources/LaunchdotCore/Config/LaunchdotConfig.swift`, replace Plan 02's `ProjectBlock` with this version. The only differences are the `command` property, the defaulted `command:` parameter of the memberwise initializer and the last line of `init(from:)`:

```swift
public struct ProjectBlock: Decodable, Equatable, Sendable {
    public let name: String?
    public let provider: ProviderKind?
    public let cwd: String?
    public let fvm: FVMSetting?
    public let web: WebBlock?
    public let targets: [NamedTargetBlock]
    public let command: CommandProviderConfig?

    private enum CodingKeys: String, CodingKey {
        case name, provider, cwd, fvm, web, targets
    }

    public init(
        name: String? = nil,
        provider: ProviderKind? = nil,
        cwd: String? = nil,
        fvm: FVMSetting? = nil,
        web: WebBlock? = nil,
        targets: [NamedTargetBlock] = [],
        command: CommandProviderConfig? = nil
    ) {
        self.name = name
        self.provider = provider
        self.cwd = cwd
        self.fvm = fvm
        self.web = web
        self.targets = targets
        self.command = command
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        provider = try container.decodeIfPresent(ProviderKind.self, forKey: .provider)
        cwd = try container.decodeIfPresent(String.self, forKey: .cwd)
        fvm = try container.decodeIfPresent(FVMSetting.self, forKey: .fvm)
        web = try container.decodeIfPresent(WebBlock.self, forKey: .web)
        targets = try container.decodeIfPresent(TargetBlockList.self, forKey: .targets)?.entries ?? []
        command = provider == .command ? try CommandProviderConfig(from: decoder) : nil
    }
}
```

`CommandProviderConfig(from:)` opens its own keyed container on the same decoder, so it reads the flat keys (`preset`, `devices`, `devicesFormat`, `devicesPlatform`, `run`, `keys`, `ready`) without interfering with Plan 02's keys. Every existing `ProjectBlock(...)` call in Plan 02's code and tests keeps compiling because `command:` is last and defaulted.

- [ ] **Step 5: Add the provider lookup**

`Sources/LaunchdotCore/Command/CommandProvider+Config.swift`:

```swift
import Foundation

extension CommandProvider {
    public static func provider(forRoot root: URL, block: ProjectBlock?, environment: [String: String]) -> CommandProvider? {
        if let block {
            return block.command.map { CommandProvider(config: $0, environment: environment) }
        }
        guard let preset = PresetDetector.preset(at: root) else { return nil }
        return CommandProvider(config: CommandProviderConfig(preset: preset), environment: environment)
    }
}
```

A block that exists but is not `provider: command` never falls back to detection, so a Flutter project that also has a `package.json` is not claimed by this provider. For a `projects:` list, pass the entry's own `ProjectBlock`; with no `.launchdot.yml`, pass `nil`.

- [ ] **Step 6: Run the test to verify it passes**

Run: `swift test --filter CommandConfigFileTests`
Expected: `Executed 8 tests, with 0 failures`.

- [ ] **Step 7: Run the whole suite, including every Plan 01 and Plan 02 test**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 8: Commit**

```bash
git add Sources/LaunchdotCore/Config/LaunchdotConfig.swift Sources/LaunchdotCore/Command/CommandProvider+Config.swift Tests/LaunchdotCoreTests/CommandConfigFileTests.swift
git commit -m "feat(command): read command provider block from .launchdot.yml"
```

---

- [ ] **Step 9: Mark the plan done in the roadmap**

In `docs/superpowers/plans/2026-12-01-roadmap.md`, change the status of row 09 from `[written](2026-12-01-09-command-provider.md)` to `done`, then:

```bash
git add docs/superpowers/plans/2026-12-01-roadmap.md
git commit -m "docs: mark plan 09 as done"
```

---

## Manual acceptance (after the automated suite)

Not part of CI; run once per preset against a real project, because the preset strings come from CLI behavior that is not pinned by a test:

1. Expo project with a booted simulator: `.launchdot.yml` with `provider: command` and `preset: expo`, run from the dot. Expected: status goes `building` then `running` when `Logs for your project will appear below` prints; reload sends `r` and the pill shows `sent`; stop ends the session without a `failed` state.
2. React Native project: same with `preset: react-native`; confirm no separate Terminal window opens for Metro and `r` reloads the app.
3. Vite project: `preset: vite`; confirm the session shows the `Local:` URL as its web URL and "open in browser" works.

If an output phrase differs, fix the preset default in `CommandPreset+Definition.swift` and its row in `CommandProviderConfigTests`.

## Self-review

**Spec coverage (§4.4).**

| Requirement | Task |
|---|---|
| `provider: command`, `cwd`, `devices`, `devicesFormat`, `run`, `keys`, `ready` keys | 3, 10 |
| `devices` formats `simctl-json`, `adb-devices`, `lines` (`id<TAB>name`) | 4 |
| `{device}` substitution in `run` | 2, 7 |
| Reload/restart send configured keys to a PTY; duration unknown, shown as "sent" | 5, 7 (contract in "Contracts this plan fixes": `.reloaded(.zero)`) |
| `^C` means byte 0x03 | 1 |
| `ready` regex flips building to running | 6, 7 |
| Presets `expo`, `react-native`, `vite` via `preset:` filling the fields | 3 |
| Vite: browser device, `Local:` URL captured as web URL | 3, 6, 7 |
| `ProjectDetector` conformance from `package.json` | 9 |
| `.launchdot.yml` integration (`ProjectBlock.command`) | 10 |
| `ChildProcess` PTY via `openpty`, raw mode untouched, window size set, existing tests pass | 5 |
| Fake interactive script under a PTY echoing on `r` | 7 |

**Placeholder scan.** No TBD/TODO. Task 10 edits Plan 02's `ProjectBlock` with its complete replacement, checked against Plan 02's code by the grep in its Step 1.

**Type consistency.** `CommandKeys` (config strings) vs `ResolvedKeys` (`KeySequence`); `ResolvedCommandConfig.deviceSources` is `[DeviceSource]` and is the only thing `listDevices` reads; `CommandRunHandle.init(process:command:keys:readyPattern:)` is called with those exact labels in `CommandProvider.run`; `CommandKeyAction` has `reload` and `restart` only (stop is handled inside `stop()`); `DetectedProject.command(name:root:workingDirectory:source:)` is used in Task 9 (Task 10 relies on Plan 02's own mapping of `provider: command`); `CommandProvider.provider(forRoot:block:environment:)` takes Plan 02's `ProjectBlock`; `CommandProvider.config` is public and `environment` is internal so the `+Devices` extension compiles.

**Known limits (stated, not hidden).** `^C` only interrupts programs that put the terminal in raw mode; others are stopped by SIGTERM/SIGKILL after 3 s. Reload on Vite is `r` = restart the dev server (HMR is automatic). Device listing for Expo/React Native only shows booted simulators and connected adb devices; booting is Plan 06. ANSI colors are stripped from the log, so error highlighting in the log view (Plan 05) works from text, not color.
