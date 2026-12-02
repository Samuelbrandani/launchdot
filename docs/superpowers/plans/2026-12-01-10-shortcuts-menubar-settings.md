# Plan 10 — Shortcuts, Menu Bar Item and Settings Window Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Global hotkeys (Carbon, no Accessibility permission), an optional menu bar item that mirrors the aggregate moon phase, the rule that the dot and the menu bar item can never both be disabled, and a Settings window with General, Projects, Display, Shortcuts, Notifications, Updates and Diagnostics tabs.

**Architecture:** Everything that can be decided without AppKit is a pure type in `LaunchdotCore` and is unit-tested: `Shortcut` encoding and formatting, shortcut validation, `HotkeyRegistry` (conflict detection and failure surfacing over an injected `HotkeyRegistrar`), `ChromeVisibility` (the "never both off" constraint), `UpdateChannel`, `ScanSettings`, and `ToolDiagnostics` (a pure function over an environment dictionary and a file-existence checker), and `MemoryWarningSetting` (percent ↔ fraction mapping for Plan 07's memory warning threshold). `LaunchdotUI` holds the thin AppKit shell: `CarbonHotkeyRegistrar` (the only code that touches `RegisterEventHotKey`), `HotkeyManager`, `StatusItemController`, and the Settings window. The Settings window is an `NSWindowController` hosting a SwiftUI `TabView`, not a SwiftUI `Settings` scene, because Launchdot is an accessory (no Dock icon, no main menu) AppKit app composed in `AppDelegate`: the `Settings` scene lives in a SwiftUI `App` lifecycle, has no supported programmatic "open" entry point outside the standard app menu, and does not reliably come to the front for accessory apps. An `NSWindow` can be opened from a menu item, a hotkey or a notification and activated explicitly.

**Tech Stack:** Swift 5.10 tools, macOS 14+, Carbon (`RegisterEventHotKey`, `InstallEventHandler`), AppKit (`NSStatusItem`, `NSWindowController`, `NSOpenPanel`), SwiftUI (`TabView`, `Form`), Combine (`@Published` for settings models), Observation (`withObservationTracking` for the status item), XCTest.

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §3.3 (global shortcut), §3.4 (menu bar icon), §4.5 (preferences), §9 (diagnostics), §11.3 (no continuous animation at rest).

**Depends on:** Plan 01 (`RunSession`, `SessionStore`, `RunStatus`), Plan 02 (`PreferencesStore`, `PreferenceKey`, `CorePreferences`, `ProjectCatalog`, `DetectedProject`, `EnvironmentStore`), Plan 04 (`AppModel`, `MoonPhase`, `DotPresentation`, `DotPanelController`, `DisplaySettingsView`, `Notification.Name.launchdotOpenSettings`, the app delegate composition root with `runLastSelection()` and `rebuildCatalog()`, the `LaunchdotUI` and `LaunchdotUITests` targets), Plan 05 (`SessionPreferences`, `NotificationKind`, `TerminalApp`), Plan 06 (`ToolLocator`/`ExternalTool`, reused by `ToolDiagnostics`), Plan 07 (`ProcessPreferences.memoryWarningFraction`). Execution order: 01 → 02 → (03, 04, 09) → 05 → 07 → 06 → **10** → 08 → 11 → 12.

**Landed ahead of Plan 08.** Plan 10 ran before Plan 08, so it carries work the original order gave to Plan 08 and some changes found during review. Plan 08 was amended to match (it skips its Tasks 9 and 14 and wires `startControlSurface()` after `ChromeAssembly`). What landed under this plan beyond the tasks below:
- `Sources/LaunchdotCore/Control/CLIInstaller.swift` and `Tests/LaunchdotCoreTests/Control/CLIInstallerTests.swift` (Plan 08 Task 9, code as Plan 08 writes it).
- `Sources/LaunchdotUI/Settings/CLIInstallSection.swift` (Plan 08 Task 14), mounted in the General tab as `CLIInstallSection(installer: .standard(), searchPath:)`.
- `Sources/LaunchdotUI/Chrome/ObservationLoop.swift`: the cancellable `withObservationTracking` loop the status item uses, so a removed item stops observing the moon phase. Tested in `Tests/LaunchdotUITests/ObservationLoopTests.swift`.
- `AppCommands.canRunLast` and `AppCommands.canReloadActive`: the status item menu disables Run Last and Reload Active Session when there is nothing to act on. `canRunLast` defers to `AppModel.canRunLast`, which uses the same guard as `AppModel.runLast()` (stored project, target and device all present, or a resolved selection), so a stored selection whose device is gone does not enable a no-op item. Tested in `Tests/LaunchdotUITests/AppCommandsTests.swift`.
- `HotkeyManager.suspend()`/`resume()`: global hotkeys are unregistered while the Shortcuts tab records a combination, so recording an existing binding does not fire it. An internal `init(preferences:commands:registrar:)` takes any `HotkeyRegistrar` (the public initializers forward a `CarbonHotkeyRegistrar`), so `Tests/LaunchdotUITests/HotkeyManagerTests.swift` covers suspend, apply while suspended, resume and ignored presses with a fake registrar.
- `ToolDiagnostics` resolves tools through Plan 06's `ToolLocator` instead of its own `PATH` walk, so Diagnostics reports the same path the device actions use.
- `Tests/LaunchdotUITests/ShortcutModifiersMappingTests.swift`: the `NSEvent.ModifierFlags` → `ShortcutModifiers` mapping of the recorder.
- `ChromeAssembly` shows the dot once at launch before applying visibility (so `DotPanelController` installs its model hooks and starts its display coordinator even in menu-bar-only mode) and resets the presentation to `.rest` before hiding the dot.

**Conventions for every task:**
- No comments in code. Names carry the meaning.
- Magic strings (preference names, notification names) live in typed enums or `static let` constants. No `switch` over bare strings.
- Preference values are typed `Codable` models. No `[String: Any]`.
- Commit messages: Conventional Commits, English, no co-author lines.
- Pure logic goes in `LaunchdotCore` with tests under `Tests/LaunchdotCoreTests/`. AppKit/SwiftUI code in `LaunchdotUI`/`App` gets a manual checklist (Task 14), no UI automation.

**Assumptions about other plans (all consistent with the interface contract):**
- `PreferenceKey` has a public memberwise initializer `PreferenceKey(name:defaultValue:)` (Plan 04's `DisplayPreferences` defines keys from another module the same way).
- `RunSession` is `Identifiable` with `id: UUID` and `AppModel.activeSessionID: RunSession.ID?` (Plan 01 declares this).
- `DisplaySettingsView` is constructed as `DisplaySettingsView(model: AppModel)` (Plan 04 Task 13 Step 6).
- `DotPanelController` exposes `show()`, `hide()` and `setPresentation(_:)` (Plan 04 Task 15).
- `AppModel` exposes `activeSession`, `reloadActive()`, `restartActive()` and `runLast()` (Plan 04 Task 11); `AppCommands` delegates to them so a shortcut acts on the same session as the pill.
- Plan 04 defines `Notification.Name.launchdotOpenSettings` in `Sources/LaunchdotUI/AppNotifications.swift` and its panel footer's "Settings…" button posts it. This plan only observes it (Task 13) and never redefines it, so Plan 04 needs no type dependency on the Settings window.
- The composition root is Plan 04's `Sources/App/AppDelegate.swift` (stored `preferences`, `environmentStore`, `catalog`, `model`, `dotPanel`; methods `runLastSelection()` and `rebuildCatalog()`). `rebuildCatalog()` replaces the delegate's `catalog`, so everything in this plan that needs the catalog takes a `@MainActor () -> ProjectCatalog` closure instead of an instance.
- The Updates tab renders only the channel picker bound to `UpdatePreferences.channel`. Plan 12 runs after this plan and replaces the content of `UpdatesSettingsView.swift` with its Sparkle-aware version (same type name and initializer), adds `SettingsDependencies.updates` and appends `updates:` after the last `ChromeAssembly(` argument.

**Public API (matches the interface contract, with additions):**

```swift
public struct Shortcut: Codable, Hashable, Sendable { public let keyCode: UInt32; public let modifiers: UInt32 }
public enum ShortcutAction: String, Codable, CaseIterable, Sendable { case openPanel, reloadActive, restartActive, runLast }
public enum ShortcutPreferences { public static let bindings: PreferenceKey<[ShortcutAction: Shortcut]> }
@MainActor public final class HotkeyManager { public init(model: AppModel); public func apply(_ bindings: [ShortcutAction: Shortcut]) }
@MainActor public final class StatusItemController { public init(model: AppModel) }
public enum ChromePreferences { public static let showDot: PreferenceKey<Bool>; public static let showStatusItem: PreferenceKey<Bool> }
public enum UpdateChannel: String, Codable, CaseIterable, Sendable { case stable, beta }
public enum UpdatePreferences { public static let channel: PreferenceKey<UpdateChannel> }
```

Additions (all in `LaunchdotCore` unless noted): `ShortcutModifiers`, `KeyCode`, `ShortcutFormatter`, `HotkeyRegistrar`, `HotkeyRegistry`, `HotkeyIssue`, `ChromeVisibility`, `ScanSettings`, `Tool`, `ToolFeature`, `ToolReport`, `FileChecking`, `FileManagerChecker`, `ToolDiagnostics`, `MemoryWarningSetting`. In `LaunchdotUI`: `AppCommands`, `ChromeSettings`, `HotkeyManager.init(model:commands:)`, `HotkeyManager.issues`, `StatusItemController.init(model:commands:)`, `SettingsWindowController`, `SettingsDependencies`, `MoonGlyph`. In `App`: `ChromeAssembly`.

**Location note:** the contract lists `Shortcut`, `ShortcutAction`, `ShortcutPreferences` and `ChromePreferences` under "LaunchdotUI + App". They are pure value types with no AppKit dependency, so they live in `LaunchdotCore` to be covered by `swift test --filter` in the Core test target. `LaunchdotUI` imports `LaunchdotCore`, so every call site in the contract keeps compiling; only a consumer that imports `LaunchdotUI` alone would need an added `import LaunchdotCore`.

---

## File structure

```
Sources/LaunchdotCore/
  Shortcuts/Shortcut.swift                Shortcut, ShortcutModifiers, KeyCode, ShortcutAction, ShortcutPreferences
  Shortcuts/ShortcutFormatter.swift       key labels, display string, global-binding validity
  Shortcuts/HotkeyRegistry.swift          HotkeyRegistrar, HotkeyIssue, HotkeyRegistry
  Preferences/ChromePreferences.swift     ChromeVisibility (never both off), ChromePreferences keys
  Preferences/UpdatePreferences.swift     UpdateChannel, UpdatePreferences
  Preferences/ScanSettings.swift          scan root add/remove, depth clamp
  Preferences/MemoryWarningSetting.swift  memory warning percent <-> fraction (Plan 07 preference)
  Diagnostics/ToolDiagnostics.swift       Tool, ToolFeature, ToolReport, FileChecking, ToolDiagnostics
Sources/LaunchdotUI/
  Chrome/AppCommands.swift                what a shortcut or menu item does
  Chrome/ChromeSettings.swift             observable owner of ChromeVisibility
  Chrome/CarbonHotkeyRegistrar.swift      RegisterEventHotKey + InstallEventHandler
  Chrome/HotkeyManager.swift              registry + Carbon + dispatch
  Chrome/MoonGlyph.swift                  MoonPhase → glyph (pure)
  Chrome/MoonStatusImage.swift            glyph → NSImage
  Chrome/StatusItemController.swift       NSStatusItem and its menu
  Settings/PreferenceField.swift          write-through ObservableObject over a PreferenceKey
  Settings/SettingsDependencies.swift     what the window needs from the composition root
  Settings/SettingsWindowController.swift NSWindowController hosting SettingsView
  Settings/SettingsView.swift             SettingsTab and the TabView (tabs added task by task)
  Settings/GeneralSettingsView.swift      dot/menu bar toggles, scan roots, depth, terminal, memory warning
  Settings/ProjectsSettingsView.swift     project list, add folder, rescan
  Settings/ShortcutsSettingsView.swift    per-action recorder rows
  Settings/ShortcutRecorderView.swift     NSViewRepresentable key recorder
  Settings/NotificationsSettingsView.swift
  Settings/UpdatesSettingsView.swift      channel picker (content replaced by Plan 12)
  Settings/DiagnosticsSettingsView.swift
Sources/App/
  ChromeAssembly.swift                    wires hotkeys, status item, settings, dot visibility
  AppDelegate.swift                       modify (Plan 04): create ChromeAssembly instead of dotPanel.show()
Tests/LaunchdotCoreTests/
  ShortcutTests.swift
  ShortcutFormatterTests.swift
  HotkeyRegistryTests.swift
  ChromePreferencesTests.swift
  UpdatePreferencesTests.swift
  ScanSettingsTests.swift
  MemoryWarningSettingTests.swift
  ToolDiagnosticsTests.swift
Tests/LaunchdotUITests/
  MoonGlyphTests.swift
```

---

### Task 1: Shortcut model, actions and preference key

Spec §3.3: default `⌥⌘L` opens the panel; reload, restart and run-last exist and are unassigned by default.

**Files:**
- Create: `Sources/LaunchdotCore/Shortcuts/Shortcut.swift`
- Test: `Tests/LaunchdotCoreTests/ShortcutTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/ShortcutTests.swift`:

```swift
import Carbon.HIToolbox
import XCTest
@testable import LaunchdotCore

final class ShortcutTests: XCTestCase {
    func testModifierMasksMatchCarbon() {
        XCTAssertEqual(ShortcutModifiers.command.rawValue, UInt32(cmdKey))
        XCTAssertEqual(ShortcutModifiers.shift.rawValue, UInt32(shiftKey))
        XCTAssertEqual(ShortcutModifiers.option.rawValue, UInt32(optionKey))
        XCTAssertEqual(ShortcutModifiers.control.rawValue, UInt32(controlKey))
    }

    func testDefaultOpenPanelIsOptionCommandL() {
        let shortcut = Shortcut.defaultOpenPanel
        XCTAssertEqual(shortcut.keyCode, UInt32(kVK_ANSI_L))
        XCTAssertEqual(shortcut.modifierSet, [.command, .option])
    }

    func testDefaultBindingsOnlyAssignOpenPanel() {
        let defaults = ShortcutPreferences.bindings.defaultValue
        XCTAssertEqual(defaults, [.openPanel: .defaultOpenPanel])
        XCTAssertNil(defaults[.reloadActive])
        XCTAssertNil(defaults[.restartActive])
        XCTAssertNil(defaults[.runLast])
    }

    func testBindingsRoundTripThroughJSON() throws {
        let bindings: [ShortcutAction: Shortcut] = [
            .openPanel: .defaultOpenPanel,
            .reloadActive: Shortcut(keyCode: 15, modifiers: [.command, .shift])
        ]
        let data = try JSONEncoder().encode(bindings)
        let decoded = try JSONDecoder().decode([ShortcutAction: Shortcut].self, from: data)
        XCTAssertEqual(decoded, bindings)
    }

    func testBindingsPersistThroughPreferencesStore() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.value(for: ShortcutPreferences.bindings), [.openPanel: .defaultOpenPanel])

        let custom: [ShortcutAction: Shortcut] = [.runLast: Shortcut(keyCode: 15, modifiers: [.control, .option])]
        store.set(custom, for: ShortcutPreferences.bindings)
        XCTAssertEqual(store.value(for: ShortcutPreferences.bindings), custom)
    }

    func testHotkeyIDsAreUniqueAndReversible() {
        let ids = ShortcutAction.allCases.map(\.hotkeyID)
        XCTAssertEqual(Set(ids).count, ShortcutAction.allCases.count)
        for action in ShortcutAction.allCases {
            XCTAssertEqual(ShortcutAction(hotkeyID: action.hotkeyID), action)
        }
        XCTAssertNil(ShortcutAction(hotkeyID: 999))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ShortcutTests`
Expected: build failure, `cannot find 'ShortcutModifiers' in scope`.

- [ ] **Step 3: Implement the model**

`Sources/LaunchdotCore/Shortcuts/Shortcut.swift`:

```swift
import Foundation

public struct ShortcutModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let command = ShortcutModifiers(rawValue: 1 << 8)
    public static let shift = ShortcutModifiers(rawValue: 1 << 9)
    public static let option = ShortcutModifiers(rawValue: 1 << 11)
    public static let control = ShortcutModifiers(rawValue: 1 << 12)
}

public enum KeyCode {
    public static let l: UInt32 = 37
    public static let delete: UInt32 = 51
    public static let escape: UInt32 = 53
    public static let forwardDelete: UInt32 = 117
}

public struct Shortcut: Codable, Hashable, Sendable {
    public let keyCode: UInt32
    public let modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public init(keyCode: UInt32, modifiers: ShortcutModifiers) {
        self.init(keyCode: keyCode, modifiers: modifiers.rawValue)
    }

    public var modifierSet: ShortcutModifiers {
        ShortcutModifiers(rawValue: modifiers)
    }

    public static let defaultOpenPanel = Shortcut(keyCode: KeyCode.l, modifiers: [.command, .option])
}

public enum ShortcutAction: String, Codable, CaseIterable, Sendable {
    case openPanel
    case reloadActive
    case restartActive
    case runLast

    public var hotkeyID: UInt32 {
        switch self {
        case .openPanel: 1
        case .reloadActive: 2
        case .restartActive: 3
        case .runLast: 4
        }
    }

    public init?(hotkeyID: UInt32) {
        guard let match = Self.allCases.first(where: { $0.hotkeyID == hotkeyID }) else { return nil }
        self = match
    }

    public var title: String {
        switch self {
        case .openPanel: "Open panel"
        case .reloadActive: "Hot reload active session"
        case .restartActive: "Hot restart active session"
        case .runLast: "Run last"
        }
    }
}

private enum ShortcutPreferenceName: String {
    case bindings = "shortcuts.bindings"
}

public enum ShortcutPreferences {
    public static let bindings = PreferenceKey<[ShortcutAction: Shortcut]>(
        name: ShortcutPreferenceName.bindings.rawValue,
        defaultValue: [.openPanel: .defaultOpenPanel]
    )
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ShortcutTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Shortcuts/Shortcut.swift Tests/LaunchdotCoreTests/ShortcutTests.swift
git commit -m "feat(core): add shortcut model, actions and preference key"
```

---

### Task 2: Shortcut formatting and validation

A global hotkey without ⌘, ⌥ or ⌃ would hijack plain typing, so a binding must carry at least one of them (function keys are exempt). Formatting renders `⌥⌘L`-style strings for the recorder and the menu.

**Files:**
- Create: `Sources/LaunchdotCore/Shortcuts/ShortcutFormatter.swift`
- Test: `Tests/LaunchdotCoreTests/ShortcutFormatterTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/ShortcutFormatterTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ShortcutFormatterTests: XCTestCase {
    func testFormatsDefaultShortcut() {
        XCTAssertEqual(ShortcutFormatter.string(for: .defaultOpenPanel), "⌥⌘L")
    }

    func testModifierOrderIsControlOptionShiftCommand() {
        let shortcut = Shortcut(keyCode: 99, modifiers: [.command, .shift, .option, .control])
        XCTAssertEqual(ShortcutFormatter.string(for: shortcut), "⌃⌥⇧⌘F3")
    }

    func testNamedKeys() {
        XCTAssertEqual(ShortcutFormatter.string(for: Shortcut(keyCode: 49, modifiers: [.command])), "⌘Space")
        XCTAssertEqual(ShortcutFormatter.string(for: Shortcut(keyCode: 126, modifiers: [.option])), "⌥↑")
    }

    func testUnknownKeyFallsBackToCode() {
        XCTAssertEqual(ShortcutFormatter.string(for: Shortcut(keyCode: 200, modifiers: [.command])), "⌘Key 200")
    }

    func testShiftAloneIsInvalid() {
        XCTAssertFalse(Shortcut(keyCode: KeyCode.l, modifiers: [.shift]).isValidGlobalBinding)
    }

    func testCommandOptionOrControlMakesBindingValid() {
        XCTAssertTrue(Shortcut(keyCode: KeyCode.l, modifiers: [.command]).isValidGlobalBinding)
        XCTAssertTrue(Shortcut(keyCode: KeyCode.l, modifiers: [.option]).isValidGlobalBinding)
        XCTAssertTrue(Shortcut(keyCode: KeyCode.l, modifiers: [.control]).isValidGlobalBinding)
    }

    func testFunctionKeyWithoutModifiersIsValid() {
        XCTAssertTrue(Shortcut(keyCode: 111, modifiers: 0).isValidGlobalBinding)
    }

    func testPlainLetterIsInvalid() {
        XCTAssertFalse(Shortcut(keyCode: KeyCode.l, modifiers: 0).isValidGlobalBinding)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ShortcutFormatterTests`
Expected: build failure, `cannot find 'ShortcutFormatter' in scope`.

- [ ] **Step 3: Implement the formatter**

`Sources/LaunchdotCore/Shortcuts/ShortcutFormatter.swift`:

```swift
import Foundation

enum KeyLabel {
    static let functionKeyCodes: Set<UInt32> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]

    static let labels: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        36: "Return", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space", 50: "`", 51: "Delete", 53: "Esc",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]

    static func label(for keyCode: UInt32) -> String? {
        labels[keyCode]
    }

    static func isFunctionKey(_ keyCode: UInt32) -> Bool {
        functionKeyCodes.contains(keyCode)
    }
}

public enum ShortcutFormatter {
    public static func string(for shortcut: Shortcut) -> String {
        let key = KeyLabel.label(for: shortcut.keyCode) ?? "Key \(shortcut.keyCode)"
        return symbols(for: shortcut.modifierSet) + key
    }

    static func symbols(for modifiers: ShortcutModifiers) -> String {
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        return result
    }
}

extension Shortcut {
    public var isValidGlobalBinding: Bool {
        let anchors: ShortcutModifiers = [.command, .option, .control]
        return !modifierSet.isDisjoint(with: anchors) || KeyLabel.isFunctionKey(keyCode)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ShortcutFormatterTests`
Expected: `Executed 8 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Shortcuts/ShortcutFormatter.swift Tests/LaunchdotCoreTests/ShortcutFormatterTests.swift
git commit -m "feat(core): format and validate global shortcuts"
```

---

### Task 3: HotkeyRegistry — conflict detection and registration failures

`RegisterEventHotKey` is hidden behind `HotkeyRegistrar` so the policy (skip invalid, skip duplicates, surface OS failures) is tested with a fake. Registration failure is the conflict signal from the system: `eventHotKeyExistsErr` (-9878) means another registration already owns the combination.

**Files:**
- Create: `Sources/LaunchdotCore/Shortcuts/HotkeyRegistry.swift`
- Test: `Tests/LaunchdotCoreTests/HotkeyRegistryTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/HotkeyRegistryTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

@MainActor
private final class FakeRegistrar: HotkeyRegistrar {
    var registered: [UInt32: Shortcut] = [:]
    var failures: [UInt32: Int32] = [:]
    var unregisteredIDs: [UInt32] = []

    func register(id: UInt32, shortcut: Shortcut) -> Int32 {
        if let status = failures[id] { return status }
        registered[id] = shortcut
        return 0
    }

    func unregister(id: UInt32) {
        registered[id] = nil
        unregisteredIDs.append(id)
    }
}

@MainActor
final class HotkeyRegistryTests: XCTestCase {
    private let open = Shortcut.defaultOpenPanel
    private let reload = Shortcut(keyCode: 15, modifiers: [.command, .option])

    func testRegistersEachValidBinding() {
        let registrar = FakeRegistrar()
        let registry = HotkeyRegistry(registrar: registrar)
        let issues = registry.apply([.openPanel: open, .reloadActive: reload])
        XCTAssertTrue(issues.isEmpty)
        XCTAssertEqual(registrar.registered[ShortcutAction.openPanel.hotkeyID], open)
        XCTAssertEqual(registrar.registered[ShortcutAction.reloadActive.hotkeyID], reload)
    }

    func testDuplicateShortcutIsReportedAndSkipped() {
        let registrar = FakeRegistrar()
        let registry = HotkeyRegistry(registrar: registrar)
        let issues = registry.apply([.openPanel: open, .runLast: open])
        XCTAssertEqual(issues, [.runLast: .duplicate(of: .openPanel)])
        XCTAssertEqual(registrar.registered.count, 1)
        XCTAssertNotNil(registrar.registered[ShortcutAction.openPanel.hotkeyID])
    }

    func testInvalidShortcutIsReported() {
        let registrar = FakeRegistrar()
        let registry = HotkeyRegistry(registrar: registrar)
        let bare = Shortcut(keyCode: KeyCode.l, modifiers: 0)
        let issues = registry.apply([.restartActive: bare])
        XCTAssertEqual(issues, [.restartActive: .invalid])
        XCTAssertTrue(registrar.registered.isEmpty)
    }

    func testRegistrationFailureIsSurfaced() {
        let registrar = FakeRegistrar()
        registrar.failures[ShortcutAction.openPanel.hotkeyID] = HotkeyIssue.hotKeyExistsStatus
        let registry = HotkeyRegistry(registrar: registrar)
        let issues = registry.apply([.openPanel: open])
        XCTAssertEqual(issues, [.openPanel: .registrationFailed(status: HotkeyIssue.hotKeyExistsStatus)])
    }

    func testApplyReplacesPreviousRegistrations() {
        let registrar = FakeRegistrar()
        let registry = HotkeyRegistry(registrar: registrar)
        _ = registry.apply([.openPanel: open, .reloadActive: reload])
        _ = registry.apply([.openPanel: open])
        XCTAssertEqual(registrar.registered.count, 1)
        XCTAssertNil(registrar.registered[ShortcutAction.reloadActive.hotkeyID])
        XCTAssertTrue(registrar.unregisteredIDs.contains(ShortcutAction.reloadActive.hotkeyID))
    }

    func testIssueMessages() {
        XCTAssertEqual(HotkeyIssue.invalid.message, "Use at least one of ⌘, ⌥ or ⌃, or a function key.")
        XCTAssertEqual(HotkeyIssue.duplicate(of: .openPanel).message, "Already used by “Open panel”.")
        XCTAssertEqual(
            HotkeyIssue.registrationFailed(status: HotkeyIssue.hotKeyExistsStatus).message,
            "Already in use by another app or the system."
        )
        XCTAssertEqual(HotkeyIssue.registrationFailed(status: -50).message, "Could not register (error -50).")
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter HotkeyRegistryTests`
Expected: build failure, `cannot find type 'HotkeyRegistrar' in scope`.

- [ ] **Step 3: Implement the registry**

`Sources/LaunchdotCore/Shortcuts/HotkeyRegistry.swift`:

```swift
import Foundation

public enum HotkeyIssue: Equatable, Sendable {
    case invalid
    case duplicate(of: ShortcutAction)
    case registrationFailed(status: Int32)

    public static let hotKeyExistsStatus: Int32 = -9878

    public var message: String {
        switch self {
        case .invalid:
            "Use at least one of ⌘, ⌥ or ⌃, or a function key."
        case .duplicate(let other):
            "Already used by “\(other.title)”."
        case .registrationFailed(let status):
            status == Self.hotKeyExistsStatus
                ? "Already in use by another app or the system."
                : "Could not register (error \(status))."
        }
    }
}

@MainActor
public protocol HotkeyRegistrar: AnyObject {
    func register(id: UInt32, shortcut: Shortcut) -> Int32
    func unregister(id: UInt32)
}

@MainActor
public final class HotkeyRegistry {
    private let registrar: any HotkeyRegistrar
    private var registeredIDs: [UInt32] = []

    public init(registrar: any HotkeyRegistrar) {
        self.registrar = registrar
    }

    public func apply(_ bindings: [ShortcutAction: Shortcut]) -> [ShortcutAction: HotkeyIssue] {
        for id in registeredIDs {
            registrar.unregister(id: id)
        }
        registeredIDs.removeAll()

        var issues: [ShortcutAction: HotkeyIssue] = [:]
        var owners: [Shortcut: ShortcutAction] = [:]

        for action in ShortcutAction.allCases {
            guard let shortcut = bindings[action] else { continue }
            guard shortcut.isValidGlobalBinding else {
                issues[action] = .invalid
                continue
            }
            if let owner = owners[shortcut] {
                issues[action] = .duplicate(of: owner)
                continue
            }
            let status = registrar.register(id: action.hotkeyID, shortcut: shortcut)
            guard status == 0 else {
                issues[action] = .registrationFailed(status: status)
                continue
            }
            owners[shortcut] = action
            registeredIDs.append(action.hotkeyID)
        }
        return issues
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter HotkeyRegistryTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Shortcuts/HotkeyRegistry.swift Tests/LaunchdotCoreTests/HotkeyRegistryTests.swift
git commit -m "feat(core): detect shortcut conflicts and surface registration failures"
```

---

### Task 4: ChromePreferences — the dot and the status item can never both be off

Spec §3.4: "Either the dot or the menu bar icon can be disabled, never both." The rule lives in a pure `ChromeVisibility` value; persisted invalid state (hand-edited defaults) is repaired on read.

**Files:**
- Create: `Sources/LaunchdotCore/Preferences/ChromePreferences.swift`
- Test: `Tests/LaunchdotCoreTests/ChromePreferencesTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/ChromePreferencesTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ChromePreferencesTests: XCTestCase {
    private func makeStore() throws -> (PreferencesStore, () -> Void) {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        return (PreferencesStore(defaults: defaults), { defaults.removePersistentDomain(forName: suite) })
    }

    func testDefaultsShowDotOnly() throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        XCTAssertEqual(ChromePreferences.read(from: store), ChromeVisibility(showDot: true, showStatusItem: false))
    }

    func testBothDisabledNormalizesToDotVisible() {
        let visibility = ChromeVisibility(showDot: false, showStatusItem: false)
        XCTAssertTrue(visibility.showDot)
        XCTAssertFalse(visibility.showStatusItem)
    }

    func testCannotHideDotWhenStatusItemHidden() {
        let visibility = ChromeVisibility(showDot: true, showStatusItem: false)
        XCTAssertNil(visibility.settingShowDot(false))
        XCTAssertFalse(visibility.canToggleDot)
    }

    func testCannotHideStatusItemWhenDotHidden() {
        let visibility = ChromeVisibility(showDot: false, showStatusItem: true)
        XCTAssertNil(visibility.settingShowStatusItem(false))
        XCTAssertFalse(visibility.canToggleStatusItem)
    }

    func testCanHideDotWhenStatusItemVisible() {
        let visibility = ChromeVisibility(showDot: true, showStatusItem: true)
        XCTAssertEqual(visibility.settingShowDot(false), ChromeVisibility(showDot: false, showStatusItem: true))
        XCTAssertEqual(visibility.settingShowStatusItem(false), ChromeVisibility(showDot: true, showStatusItem: false))
        XCTAssertTrue(visibility.canToggleDot)
        XCTAssertTrue(visibility.canToggleStatusItem)
    }

    func testWriteThenReadRoundTrips() throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        let visibility = ChromeVisibility(showDot: false, showStatusItem: true)
        ChromePreferences.write(visibility, to: store)
        XCTAssertEqual(ChromePreferences.read(from: store), visibility)
    }

    func testPersistedInvalidStateIsRepairedOnRead() throws {
        let (store, cleanup) = try makeStore()
        defer { cleanup() }
        store.set(false, for: ChromePreferences.showDot)
        store.set(false, for: ChromePreferences.showStatusItem)
        XCTAssertEqual(ChromePreferences.read(from: store), ChromeVisibility(showDot: true, showStatusItem: false))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ChromePreferencesTests`
Expected: build failure, `cannot find 'ChromeVisibility' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Preferences/ChromePreferences.swift`:

```swift
import Foundation

public struct ChromeVisibility: Equatable, Sendable {
    public let showDot: Bool
    public let showStatusItem: Bool

    public init(showDot: Bool, showStatusItem: Bool) {
        let bothOff = !showDot && !showStatusItem
        self.showDot = bothOff ? true : showDot
        self.showStatusItem = showStatusItem
    }

    public var canToggleDot: Bool {
        showDot ? showStatusItem : true
    }

    public var canToggleStatusItem: Bool {
        showStatusItem ? showDot : true
    }

    public func settingShowDot(_ value: Bool) -> ChromeVisibility? {
        guard value || showStatusItem else { return nil }
        return ChromeVisibility(showDot: value, showStatusItem: showStatusItem)
    }

    public func settingShowStatusItem(_ value: Bool) -> ChromeVisibility? {
        guard value || showDot else { return nil }
        return ChromeVisibility(showDot: showDot, showStatusItem: value)
    }
}

private enum ChromePreferenceName: String {
    case showDot = "chrome.showDot"
    case showStatusItem = "chrome.showStatusItem"
}

public enum ChromePreferences {
    public static let showDot = PreferenceKey<Bool>(name: ChromePreferenceName.showDot.rawValue, defaultValue: true)
    public static let showStatusItem = PreferenceKey<Bool>(name: ChromePreferenceName.showStatusItem.rawValue, defaultValue: false)

    public static func read(from store: PreferencesStore) -> ChromeVisibility {
        ChromeVisibility(
            showDot: store.value(for: showDot),
            showStatusItem: store.value(for: showStatusItem)
        )
    }

    public static func write(_ visibility: ChromeVisibility, to store: PreferencesStore) {
        store.set(visibility.showDot, for: showDot)
        store.set(visibility.showStatusItem, for: showStatusItem)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ChromePreferencesTests`
Expected: `Executed 7 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Preferences/ChromePreferences.swift Tests/LaunchdotCoreTests/ChromePreferencesTests.swift
git commit -m "feat(core): enforce that the dot and menu bar item are never both disabled"
```

---

### Task 5: UpdatePreferences and ScanSettings

`UpdatePreferences.channel` is defined here for Plan 12 (Sparkle) to consume. `ScanSettings` holds the pure rules behind the General tab: root add/remove with path normalisation and the depth range (default 4 comes from `CorePreferences.scanDepth`).

**Files:**
- Create: `Sources/LaunchdotCore/Preferences/UpdatePreferences.swift`
- Create: `Sources/LaunchdotCore/Preferences/ScanSettings.swift`
- Test: `Tests/LaunchdotCoreTests/UpdatePreferencesTests.swift`
- Test: `Tests/LaunchdotCoreTests/ScanSettingsTests.swift`

- [ ] **Step 1: Write the failing tests**

`Tests/LaunchdotCoreTests/UpdatePreferencesTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class UpdatePreferencesTests: XCTestCase {
    func testChannelDefaultsToStable() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(defaults: defaults)
        XCTAssertEqual(store.value(for: UpdatePreferences.channel), .stable)
    }

    func testChannelPersistsBeta() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferencesStore(defaults: defaults)
        store.set(UpdateChannel.beta, for: UpdatePreferences.channel)
        XCTAssertEqual(store.value(for: UpdatePreferences.channel), .beta)
        XCTAssertEqual(UpdateChannel.allCases, [.stable, .beta])
    }
}
```

`Tests/LaunchdotCoreTests/ScanSettingsTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class ScanSettingsTests: XCTestCase {
    func testClampDepth() {
        XCTAssertEqual(ScanSettings.clampDepth(0), 1)
        XCTAssertEqual(ScanSettings.clampDepth(4), 4)
        XCTAssertEqual(ScanSettings.clampDepth(99), 8)
    }

    func testAddingAppendsNewRoot() {
        let roots = [URL(fileURLWithPath: "/tmp/a")]
        let result = ScanSettings.adding(URL(fileURLWithPath: "/tmp/b"), to: roots)
        XCTAssertEqual(result.map(\.path), ["/tmp/a", "/tmp/b"])
    }

    func testAddingStandardizesAndDeduplicates() {
        let roots = [URL(fileURLWithPath: "/tmp/a")]
        let sameWithTrailingSlash = ScanSettings.adding(URL(fileURLWithPath: "/tmp/a/"), to: roots)
        XCTAssertEqual(sameWithTrailingSlash.map(\.path), ["/tmp/a"])
        let dotted = ScanSettings.adding(URL(fileURLWithPath: "/tmp/x/../b"), to: roots)
        XCTAssertEqual(dotted.map(\.path), ["/tmp/a", "/tmp/b"])
    }

    func testRemovingMatchesByPath() {
        let roots = [URL(fileURLWithPath: "/tmp/a"), URL(fileURLWithPath: "/tmp/b")]
        let result = ScanSettings.removing(URL(fileURLWithPath: "/tmp/a/"), from: roots)
        XCTAssertEqual(result.map(\.path), ["/tmp/b"])
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `swift test --filter "UpdatePreferencesTests|ScanSettingsTests"`
Expected: build failure, `cannot find 'UpdatePreferences' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Preferences/UpdatePreferences.swift`:

```swift
import Foundation

public enum UpdateChannel: String, Codable, CaseIterable, Sendable {
    case stable
    case beta
}

private enum UpdatePreferenceName: String {
    case channel = "updates.channel"
}

public enum UpdatePreferences {
    public static let channel = PreferenceKey<UpdateChannel>(
        name: UpdatePreferenceName.channel.rawValue,
        defaultValue: .stable
    )
}
```

`Sources/LaunchdotCore/Preferences/ScanSettings.swift`:

```swift
import Foundation

public enum ScanSettings {
    public static let depthRange = 1...8

    public static func clampDepth(_ depth: Int) -> Int {
        min(max(depth, depthRange.lowerBound), depthRange.upperBound)
    }

    public static func adding(_ url: URL, to urls: [URL]) -> [URL] {
        let normalized = url.standardizedFileURL
        guard !urls.contains(where: { $0.standardizedFileURL.path == normalized.path }) else { return urls }
        return urls + [normalized]
    }

    public static func removing(_ url: URL, from urls: [URL]) -> [URL] {
        let path = url.standardizedFileURL.path
        return urls.filter { $0.standardizedFileURL.path != path }
    }
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `swift test --filter "UpdatePreferencesTests|ScanSettingsTests"`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotCore/Preferences/UpdatePreferences.swift Sources/LaunchdotCore/Preferences/ScanSettings.swift Tests/LaunchdotCoreTests/UpdatePreferencesTests.swift Tests/LaunchdotCoreTests/ScanSettingsTests.swift
git commit -m "feat(core): add update channel preference and scan root rules"
```

---

### Task 6: ToolDiagnostics

Spec §9: the Diagnostics panel checks `flutter`, `fvm`, `adb`, `emulator`, `avdmanager`, `xcrun`, `bundletool` and reports what is missing and which features that disables. It is a pure function over the captured environment and a file-existence checker. Android tools are also searched under `ANDROID_HOME` / `ANDROID_SDK_ROOT` because they are routinely not on `PATH`.

**Files:**
- Create: `Sources/LaunchdotCore/Diagnostics/ToolDiagnostics.swift`
- Test: `Tests/LaunchdotCoreTests/ToolDiagnosticsTests.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/ToolDiagnosticsTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

private struct FakeFiles: FileChecking {
    let executables: Set<String>

    func isExecutableFile(atPath path: String) -> Bool {
        executables.contains(path)
    }
}

final class ToolDiagnosticsTests: XCTestCase {
    private func report(_ tool: Tool, in reports: [ToolReport]) -> ToolReport? {
        reports.first { $0.tool == tool }
    }

    func testFindsToolOnPath() {
        let files = FakeFiles(executables: ["/opt/homebrew/bin/flutter"])
        let reports = ToolDiagnostics.evaluate(environment: ["PATH": "/usr/bin:/opt/homebrew/bin"], files: files)
        XCTAssertEqual(report(.flutter, in: reports)?.resolvedPath, "/opt/homebrew/bin/flutter")
        XCTAssertEqual(report(.flutter, in: reports)?.isAvailable, true)
        XCTAssertEqual(report(.flutter, in: reports)?.disabledFeatures, [])
    }

    func testReportsMissingToolWithDisabledFeatures() {
        let reports = ToolDiagnostics.evaluate(environment: ["PATH": "/usr/bin"], files: FakeFiles(executables: []))
        let bundletool = report(.bundletool, in: reports)
        XCTAssertNil(bundletool?.resolvedPath)
        XCTAssertEqual(bundletool?.isAvailable, false)
        XCTAssertEqual(bundletool?.disabledFeatures, [.aabInstall])
        XCTAssertEqual(report(.adb, in: reports)?.disabledFeatures, [.androidDeviceActions, .androidInstall])
        XCTAssertEqual(report(.flutter, in: reports)?.disabledFeatures, [.runFlutterProjects, .flutterDevices])
    }

    func testFindsAndroidToolsUnderSDKRoot() {
        let files = FakeFiles(executables: [
            "/sdk/platform-tools/adb",
            "/sdk/emulator/emulator",
            "/sdk/cmdline-tools/latest/bin/avdmanager"
        ])
        let reports = ToolDiagnostics.evaluate(environment: ["PATH": "/usr/bin", "ANDROID_HOME": "/sdk"], files: files)
        XCTAssertEqual(report(.adb, in: reports)?.resolvedPath, "/sdk/platform-tools/adb")
        XCTAssertEqual(report(.emulator, in: reports)?.resolvedPath, "/sdk/emulator/emulator")
        XCTAssertEqual(report(.avdmanager, in: reports)?.resolvedPath, "/sdk/cmdline-tools/latest/bin/avdmanager")
    }

    func testFirstPathEntryWins() {
        let files = FakeFiles(executables: ["/a/fvm", "/b/fvm"])
        let reports = ToolDiagnostics.evaluate(environment: ["PATH": "/a:/b"], files: files)
        XCTAssertEqual(report(.fvm, in: reports)?.resolvedPath, "/a/fvm")
    }

    func testXcrunFallsBackToSystemLocation() {
        let files = FakeFiles(executables: ["/usr/bin/xcrun"])
        let reports = ToolDiagnostics.evaluate(environment: [:], files: files)
        XCTAssertEqual(report(.xcrun, in: reports)?.resolvedPath, "/usr/bin/xcrun")
    }

    func testAllToolsCoveredInDeclaredOrder() {
        let reports = ToolDiagnostics.evaluate(environment: [:], files: FakeFiles(executables: []))
        XCTAssertEqual(reports.map(\.tool), [.flutter, .fvm, .adb, .emulator, .avdmanager, .xcrun, .bundletool])
    }

    func testDisabledFeaturesAggregatesUniqueInOrder() {
        let reports = ToolDiagnostics.evaluate(environment: [:], files: FakeFiles(executables: ["/usr/bin/xcrun"]))
        let disabled = ToolDiagnostics.disabledFeatures(in: reports)
        XCTAssertEqual(disabled, [
            .runFlutterProjects,
            .flutterDevices,
            .fvmPinnedSDK,
            .androidDeviceActions,
            .androidInstall,
            .androidEmulatorBoot,
            .androidEmulatorManagement,
            .aabInstall,
        ])
    }

    func testFileManagerCheckerRejectsDirectoriesAndNonExecutables() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let directory = root.appendingPathComponent("flutter", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let plain = root.appendingPathComponent("plain")
        try Data().write(to: plain)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plain.path)

        let executable = root.appendingPathComponent("tool")
        try Data().write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let checker = FileManagerChecker()
        XCTAssertFalse(checker.isExecutableFile(atPath: directory.path))
        XCTAssertFalse(checker.isExecutableFile(atPath: plain.path))
        XCTAssertTrue(checker.isExecutableFile(atPath: executable.path))
        XCTAssertFalse(checker.isExecutableFile(atPath: root.appendingPathComponent("missing").path))
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter ToolDiagnosticsTests`
Expected: build failure, `cannot find 'ToolDiagnostics' in scope`.

- [ ] **Step 3: Implement**

`Sources/LaunchdotCore/Diagnostics/ToolDiagnostics.swift`:

```swift
import Foundation

public enum Tool: String, CaseIterable, Hashable, Sendable {
    case flutter
    case fvm
    case adb
    case emulator
    case avdmanager
    case xcrun
    case bundletool

    public var title: String { rawValue }

    public var disables: [ToolFeature] {
        switch self {
        case .flutter: [.runFlutterProjects, .flutterDevices]
        case .fvm: [.fvmPinnedSDK]
        case .adb: [.androidDeviceActions, .androidInstall]
        case .emulator: [.androidEmulatorBoot]
        case .avdmanager: [.androidEmulatorManagement]
        case .xcrun: [.iosSimulators, .iosDeviceInstall]
        case .bundletool: [.aabInstall]
        }
    }
}

public enum ToolFeature: String, CaseIterable, Hashable, Sendable {
    case runFlutterProjects
    case flutterDevices
    case fvmPinnedSDK
    case androidDeviceActions
    case androidInstall
    case androidEmulatorBoot
    case androidEmulatorManagement
    case iosSimulators
    case iosDeviceInstall
    case aabInstall

    public var title: String {
        switch self {
        case .runFlutterProjects: "Run Flutter projects"
        case .flutterDevices: "Flutter device discovery"
        case .fvmPinnedSDK: "Projects pinned with .fvmrc"
        case .androidDeviceActions: "Android screenshot, recording, deep link and network actions"
        case .androidInstall: "Install .apk on Android devices"
        case .androidEmulatorBoot: "Boot, cold boot and wipe Android emulators"
        case .androidEmulatorManagement: "Create and delete Android emulators"
        case .iosSimulators: "iOS simulator control"
        case .iosDeviceInstall: "Install on iOS simulators and devices"
        case .aabInstall: "Install .aab builds"
        }
    }
}

public struct ToolReport: Equatable, Sendable {
    public let tool: Tool
    public let resolvedPath: String?

    public init(tool: Tool, resolvedPath: String?) {
        self.tool = tool
        self.resolvedPath = resolvedPath
    }

    public var isAvailable: Bool { resolvedPath != nil }

    public var disabledFeatures: [ToolFeature] {
        isAvailable ? [] : tool.disables
    }
}

public protocol FileChecking: Sendable {
    func isExecutableFile(atPath path: String) -> Bool
}

public struct FileManagerChecker: FileChecking {
    public init() {}

    public func isExecutableFile(atPath path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: path)
    }
}

private enum DiagnosticsEnvironmentKey: String {
    case path = "PATH"
    case androidHome = "ANDROID_HOME"
    case androidSDKRoot = "ANDROID_SDK_ROOT"
}

public enum ToolDiagnostics {
    public static func evaluate(environment: [String: String], files: any FileChecking) -> [ToolReport] {
        Tool.allCases.map { tool in
            ToolReport(tool: tool, resolvedPath: resolve(tool, environment: environment, files: files))
        }
    }

    public static func disabledFeatures(in reports: [ToolReport]) -> [ToolFeature] {
        var seen = Set<ToolFeature>()
        var ordered: [ToolFeature] = []
        for feature in reports.flatMap(\.disabledFeatures) where seen.insert(feature).inserted {
            ordered.append(feature)
        }
        return ordered
    }

    private static func resolve(_ tool: Tool, environment: [String: String], files: any FileChecking) -> String? {
        let pathDirectories = (environment[DiagnosticsEnvironmentKey.path.rawValue] ?? "")
            .split(separator: ":")
            .map(String.init)
        let fromPath = pathDirectories.map { "\($0)/\(tool.rawValue)" }
        let candidates = fromPath + fallbackCandidates(for: tool, environment: environment)
        return candidates.first { files.isExecutableFile(atPath: $0) }
    }

    private static func fallbackCandidates(for tool: Tool, environment: [String: String]) -> [String] {
        let sdkRoots = [DiagnosticsEnvironmentKey.androidHome, .androidSDKRoot]
            .compactMap { environment[$0.rawValue] }
            .filter { !$0.isEmpty }
        switch tool {
        case .adb:
            return sdkRoots.map { "\($0)/platform-tools/adb" }
        case .emulator:
            return sdkRoots.map { "\($0)/emulator/emulator" }
        case .avdmanager:
            return sdkRoots.flatMap { ["\($0)/cmdline-tools/latest/bin/avdmanager", "\($0)/tools/bin/avdmanager"] }
        case .xcrun:
            return ["/usr/bin/xcrun"]
        case .flutter, .fvm, .bundletool:
            return []
        }
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter ToolDiagnosticsTests`
Expected: `Executed 8 tests, with 0 failures`.

- [ ] **Step 5: Run the whole suite**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Diagnostics Tests/LaunchdotCoreTests/ToolDiagnosticsTests.swift
git commit -m "feat(core): add tool diagnostics over the captured environment"
```

---

### Task 7: Chrome commands, Carbon registrar and HotkeyManager

`AppCommands` is what a shortcut, a menu item or the Settings window triggers. It acts on Plan 04's `AppModel.activeSession` through `reloadActive()`/`restartActive()`, the same entry points the pill uses, so errors land in `AppModel.lastErrorMessage`. It does not define `Notification.Name.launchdotOpenSettings`: Plan 04 owns that name. `CarbonHotkeyRegistrar` is the only code that touches Carbon. The event handler is a C callback, so it carries `self` through `Unmanaged` in the `userData` pointer and hops to the main actor with `MainActor.assumeIsolated` (the application event target delivers hot key events on the main thread). `HotkeyManager` keeps the contract signature `init(model:)` and adds `init(model:commands:)` so one shared `AppCommands` serves the hotkeys, the status item and the settings window.

**Files:**
- Create: `Sources/LaunchdotUI/Chrome/ChromeSettings.swift`
- Create: `Sources/LaunchdotUI/Chrome/AppCommands.swift`
- Create: `Sources/LaunchdotUI/Chrome/CarbonHotkeyRegistrar.swift`
- Create: `Sources/LaunchdotUI/Chrome/HotkeyManager.swift`

- [ ] **Step 1: Write ChromeSettings**

`Sources/LaunchdotUI/Chrome/ChromeSettings.swift`:

```swift
import Combine
import LaunchdotCore

@MainActor
public final class ChromeSettings: ObservableObject {
    @Published public private(set) var visibility: ChromeVisibility
    private let preferences: PreferencesStore

    public init(preferences: PreferencesStore) {
        self.preferences = preferences
        visibility = ChromePreferences.read(from: preferences)
    }

    @discardableResult
    public func setShowDot(_ value: Bool) -> Bool {
        guard let next = visibility.settingShowDot(value) else { return false }
        commit(next)
        return true
    }

    @discardableResult
    public func setShowStatusItem(_ value: Bool) -> Bool {
        guard let next = visibility.settingShowStatusItem(value) else { return false }
        commit(next)
        return true
    }

    public func toggleDot() {
        setShowDot(!visibility.showDot)
    }

    private func commit(_ next: ChromeVisibility) {
        guard next != visibility else { return }
        visibility = next
        ChromePreferences.write(next, to: preferences)
    }
}
```

- [ ] **Step 2: Write AppCommands**

`Sources/LaunchdotUI/Chrome/AppCommands.swift`:

```swift
import Foundation
import LaunchdotCore

@MainActor
public final class AppCommands {
    public let model: AppModel
    public let chrome: ChromeSettings
    public var openPanelHandler: @MainActor () -> Void
    public var runLastHandler: (@MainActor () async -> Void)?
    public var openSettingsHandler: (@MainActor () -> Void)?

    public init(model: AppModel) {
        self.model = model
        chrome = ChromeSettings(preferences: model.preferences)
        openPanelHandler = { [unowned model] in
            model.presentation = .panel
        }
    }

    public var activeSession: RunSession? {
        model.activeSession
    }

    public var canRunLast: Bool {
        runLastHandler != nil
    }

    public func perform(_ action: ShortcutAction) {
        switch action {
        case .openPanel: openPanel()
        case .reloadActive: reloadActive()
        case .restartActive: restartActive()
        case .runLast: runLast()
        }
    }

    public func openPanel() {
        openPanelHandler()
    }

    public func reloadActive() {
        guard activeSession != nil else { return }
        let model = model
        Task { await model.reloadActive() }
    }

    public func restartActive() {
        guard activeSession != nil else { return }
        let model = model
        Task { await model.restartActive() }
    }

    public func runLast() {
        guard let handler = runLastHandler else { return }
        Task { await handler() }
    }

    public func openSettings() {
        openSettingsHandler?()
    }
}
```

- [ ] **Step 3: Write CarbonHotkeyRegistrar**

`Sources/LaunchdotUI/Chrome/CarbonHotkeyRegistrar.swift`:

```swift
import Carbon.HIToolbox
import LaunchdotCore

@MainActor
final class CarbonHotkeyRegistrar: HotkeyRegistrar {
    private static let signature = OSType(0x4C44_4F54)

    private var references: [UInt32: EventHotKeyRef] = [:]
    private var handlerReference: EventHandlerRef?
    var onPressed: ((UInt32) -> Void)?

    init() {
        installHandler()
    }

    func register(id: UInt32, shortcut: Shortcut) -> Int32 {
        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            OptionBits(0),
            &reference
        )
        if status == noErr, let reference {
            references[id] = reference
        }
        return status
    }

    func unregister(id: UInt32) {
        guard let reference = references.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(reference)
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return status }
                let pressedID = hotKeyID.id
                MainActor.assumeIsolated {
                    let registrar = Unmanaged<CarbonHotkeyRegistrar>.fromOpaque(userData).takeUnretainedValue()
                    registrar.onPressed?(pressedID)
                }
                return OSStatus(noErr)
            },
            1,
            &eventType,
            userData,
            &handlerReference
        )
    }
}
```

- [ ] **Step 4: Write HotkeyManager**

`Sources/LaunchdotUI/Chrome/HotkeyManager.swift`:

```swift
import LaunchdotCore
import Observation

@MainActor
@Observable
public final class HotkeyManager {
    public private(set) var issues: [ShortcutAction: HotkeyIssue] = [:]
    private let commands: AppCommands
    private let registry: HotkeyRegistry

    public convenience init(model: AppModel) {
        self.init(model: model, commands: AppCommands(model: model))
    }

    public init(model: AppModel, commands: AppCommands) {
        self.commands = commands
        let registrar = CarbonHotkeyRegistrar()
        registry = HotkeyRegistry(registrar: registrar)
        registrar.onPressed = { [weak self] hotkeyID in
            self?.handle(hotkeyID: hotkeyID)
        }
        apply(model.preferences.value(for: ShortcutPreferences.bindings))
    }

    public func apply(_ bindings: [ShortcutAction: Shortcut]) {
        issues = registry.apply(bindings)
    }

    private func handle(hotkeyID: UInt32) {
        guard let action = ShortcutAction(hotkeyID: hotkeyID) else { return }
        commands.perform(action)
    }
}
```

The registrar is retained by the registry (`HotkeyRegistry` stores `any HotkeyRegistrar`), so the Carbon `userData` pointer stays valid for the lifetime of the manager.

- [ ] **Step 5: Build**

Run: `swift build`
Expected: `Build complete!` with no errors.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotUI/Chrome
git commit -m "feat(ui): register global hotkeys through Carbon and route them to app commands"
```

---

### Task 8: MoonGlyph and StatusItemController

Spec §3.4 and §11.3: the status item mirrors the aggregate moon phase with no continuous animation. The glyph is a function of `MoonPhase` (waxing progress is deliberately ignored, so the image changes only when the phase category changes), and the item redraws only when the glyph changes, driven by `withObservationTracking`, never by a timer. The idle glyph is the brand half moon template image; running is a full disc; building is a crescent; failed is a non-template red disc (Eclipse `#B8322F`).

**Files:**
- Create: `Sources/LaunchdotUI/Chrome/MoonGlyph.swift`
- Create: `Sources/LaunchdotUI/Chrome/MoonStatusImage.swift`
- Create: `Sources/LaunchdotUI/Chrome/StatusItemController.swift`
- Test: `Tests/LaunchdotUITests/MoonGlyphTests.swift`

- [ ] **Step 1: Confirm the UI test target exists**

Run: `grep -n "LaunchdotUITests" Package.swift`
Expected: a line declaring `.testTarget(name: "LaunchdotUITests", ...)`. It is created by Plan 04. If absent, add to `Package.swift` targets: `.testTarget(name: "LaunchdotUITests", dependencies: ["LaunchdotUI", "LaunchdotCore"])`.

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotUITests/MoonGlyphTests.swift`:

```swift
import XCTest
import LaunchdotCore
@testable import LaunchdotUI

final class MoonGlyphTests: XCTestCase {
    func testNewMoonMapsToHalfMoon() {
        XCTAssertEqual(MoonGlyph(phase: .new), .halfMoon)
    }

    func testWaxingIgnoresProgress() {
        XCTAssertEqual(MoonGlyph(phase: .waxing(progress: nil)), .crescent)
        XCTAssertEqual(MoonGlyph(phase: .waxing(progress: 0.7)), .crescent)
    }

    func testFullMoonMapsToDisc() {
        XCTAssertEqual(MoonGlyph(phase: .full), .disc)
    }

    func testBloodMoonMapsToAlert() {
        XCTAssertEqual(MoonGlyph(phase: .blood), .alert)
    }

    func testOnlyAlertIsNotATemplate() {
        XCTAssertTrue(MoonGlyph.halfMoon.isTemplate)
        XCTAssertTrue(MoonGlyph.crescent.isTemplate)
        XCTAssertTrue(MoonGlyph.disc.isTemplate)
        XCTAssertFalse(MoonGlyph.alert.isTemplate)
    }

    func testFailedSessionDrivesAlertGlyph() {
        let phase = MoonPhase.aggregate([.running, .failed])
        XCTAssertEqual(MoonGlyph(phase: phase), .alert)
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `swift test --filter MoonGlyphTests`
Expected: build failure, `cannot find 'MoonGlyph' in scope`.

- [ ] **Step 4: Implement MoonGlyph**

`Sources/LaunchdotUI/Chrome/MoonGlyph.swift`:

```swift
enum MoonGlyph: Equatable {
    case halfMoon
    case crescent
    case disc
    case alert

    init(phase: MoonPhase) {
        switch phase {
        case .new: self = .halfMoon
        case .waxing: self = .crescent
        case .full: self = .disc
        case .blood: self = .alert
        }
    }

    var isTemplate: Bool {
        self != .alert
    }
}
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `swift test --filter MoonGlyphTests`
Expected: `Executed 6 tests, with 0 failures`.

- [ ] **Step 6: Implement the image renderer**

`Sources/LaunchdotUI/Chrome/MoonStatusImage.swift`:

```swift
import AppKit

enum MoonStatusImage {
    private static let side: CGFloat = 18
    private static let eclipse = NSColor(red: 0xB8 / 255, green: 0x32 / 255, blue: 0x2F / 255, alpha: 1)

    static func image(for glyph: MoonGlyph) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return true }
            let circle = rect.insetBy(dx: 2, dy: 2)
            let ink = glyph == .alert ? eclipse : NSColor.black
            context.setFillColor(ink.cgColor)
            context.setStrokeColor(ink.cgColor)
            context.setLineWidth(1.4)

            switch glyph {
            case .halfMoon:
                context.strokeEllipse(in: circle)
                context.saveGState()
                context.clip(to: CGRect(x: circle.minX, y: circle.minY, width: circle.width / 2, height: circle.height))
                context.fillEllipse(in: circle)
                context.restoreGState()
            case .crescent:
                context.strokeEllipse(in: circle)
                context.saveGState()
                context.addEllipse(in: circle)
                context.clip()
                context.addRect(rect)
                context.addEllipse(in: circle.offsetBy(dx: circle.width * 0.35, dy: 0))
                context.clip(using: .evenOdd)
                context.fill(rect)
                context.restoreGState()
            case .disc, .alert:
                context.fillEllipse(in: circle)
            }
            return true
        }
        image.isTemplate = glyph.isTemplate
        return image
    }
}
```

- [ ] **Step 7: Implement StatusItemController**

`Sources/LaunchdotUI/Chrome/StatusItemController.swift`:

```swift
import AppKit
import Combine
import LaunchdotCore
import Observation

@MainActor
public final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let commands: AppCommands
    private var statusItem: NSStatusItem?
    private var renderedGlyph: MoonGlyph?
    private var isTracking = false
    private var cancellable: AnyCancellable?

    private let runLastItem = NSMenuItem()
    private let reloadItem = NSMenuItem()
    private let toggleDotItem = NSMenuItem()

    public convenience init(model: AppModel) {
        self.init(model: model, commands: AppCommands(model: model))
    }

    public init(model: AppModel, commands: AppCommands) {
        self.model = model
        self.commands = commands
        super.init()
        apply(commands.chrome.visibility)
        cancellable = commands.chrome.$visibility.sink { [weak self] visibility in
            self?.apply(visibility)
        }
    }

    private func apply(_ visibility: ChromeVisibility) {
        if visibility.showStatusItem {
            installIfNeeded()
        } else {
            remove()
        }
    }

    private func installIfNeeded() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.menu = makeMenu()
        statusItem = item
        renderedGlyph = nil
        isTracking = true
        trackPhase()
    }

    private func remove() {
        isTracking = false
        guard let item = statusItem else { return }
        NSStatusBar.system.removeStatusItem(item)
        statusItem = nil
        renderedGlyph = nil
    }

    private func trackPhase() {
        guard isTracking else { return }
        let phase = withObservationTracking {
            MoonPhase.aggregate(model.sessions.sessions.map(\.status))
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackPhase() }
        }
        render(phase)
    }

    private func render(_ phase: MoonPhase) {
        let glyph = MoonGlyph(phase: phase)
        guard glyph != renderedGlyph else { return }
        renderedGlyph = glyph
        statusItem?.button?.image = MoonStatusImage.image(for: glyph)
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        menu.addItem(configure(NSMenuItem(), title: "Open Panel", action: #selector(openPanel)))
        runLastItem.title = "Run Last"
        configure(runLastItem, action: #selector(runLast))
        menu.addItem(runLastItem)
        reloadItem.title = "Reload Active Session"
        configure(reloadItem, action: #selector(reloadActive))
        menu.addItem(reloadItem)
        menu.addItem(.separator())
        configure(toggleDotItem, action: #selector(toggleDot))
        menu.addItem(toggleDotItem)
        menu.addItem(.separator())
        menu.addItem(configure(NSMenuItem(), title: "Settings…", action: #selector(openSettings)))
        let quit = NSMenuItem(title: "Quit Launchdot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
    }

    @discardableResult
    private func configure(_ item: NSMenuItem, title: String? = nil, action: Selector) -> NSMenuItem {
        if let title { item.title = title }
        item.action = action
        item.target = self
        return item
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        runLastItem.isEnabled = commands.canRunLast
        reloadItem.isEnabled = commands.activeSession != nil
        toggleDotItem.title = commands.chrome.visibility.showDot ? "Hide Dot" : "Show Dot"
        toggleDotItem.isEnabled = commands.chrome.visibility.canToggleDot
        for item in menu.items where item.action == #selector(openPanel) || item.action == #selector(openSettings) {
            item.isEnabled = true
        }
    }

    @objc private func openPanel() { commands.openPanel() }
    @objc private func runLast() { commands.runLast() }
    @objc private func reloadActive() { commands.reloadActive() }
    @objc private func toggleDot() { commands.chrome.toggleDot() }
    @objc private func openSettings() { commands.openSettings() }
}
```

- [ ] **Step 8: Build**

Run: `swift build`
Expected: `Build complete!`.

- [ ] **Step 9: Commit**

```bash
git add Sources/LaunchdotUI/Chrome/MoonGlyph.swift Sources/LaunchdotUI/Chrome/MoonStatusImage.swift Sources/LaunchdotUI/Chrome/StatusItemController.swift Tests/LaunchdotUITests/MoonGlyphTests.swift
git commit -m "feat(ui): add menu bar status item mirroring the aggregate moon phase"
```

---

### Task 9: Settings window shell with the Display tab

Settings is an `NSWindowController` hosting a SwiftUI `TabView` (rationale in the plan header). `PreferenceField` is the write-through bridge between a `PreferenceKey` and SwiftUI bindings; it is a Combine `ObservableObject` so `didSet` write-through is reliable.

The shell starts with the only tab whose view already exists, Display (Plan 04's `DisplaySettingsView(model:)`). Tasks 10, 11 and 12 each add their tab views and then replace `SettingsView.swift` with a version listing one more group of tabs, so `swift build` and `swift test` are green at the end of every task.

**Files:**
- Create: `Sources/LaunchdotUI/Settings/PreferenceField.swift`
- Create: `Sources/LaunchdotUI/Settings/SettingsDependencies.swift`
- Create: `Sources/LaunchdotUI/Settings/SettingsView.swift`
- Create: `Sources/LaunchdotUI/Settings/SettingsWindowController.swift`

- [ ] **Step 1: Write PreferenceField**

`Sources/LaunchdotUI/Settings/PreferenceField.swift`:

```swift
import Combine
import LaunchdotCore

@MainActor
final class PreferenceField<Value: Codable & Sendable>: ObservableObject {
    @Published var value: Value {
        didSet { preferences.set(value, for: key) }
    }

    private let preferences: PreferencesStore
    private let key: PreferenceKey<Value>

    init(preferences: PreferencesStore, key: PreferenceKey<Value>) {
        self.preferences = preferences
        self.key = key
        value = preferences.value(for: key)
    }
}
```

- [ ] **Step 2: Write SettingsDependencies**

`Sources/LaunchdotUI/Settings/SettingsDependencies.swift`:

```swift
import LaunchdotCore

@MainActor
public struct SettingsDependencies {
    public let model: AppModel
    public let commands: AppCommands
    public let hotkeys: HotkeyManager
    public let catalog: @MainActor () -> ProjectCatalog
    public let environment: EnvironmentStore
    public let scanConfigurationChanged: @MainActor () -> Void

    public init(
        model: AppModel,
        commands: AppCommands,
        hotkeys: HotkeyManager,
        catalog: @escaping @MainActor () -> ProjectCatalog,
        environment: EnvironmentStore,
        scanConfigurationChanged: @escaping @MainActor () -> Void
    ) {
        self.model = model
        self.commands = commands
        self.hotkeys = hotkeys
        self.catalog = catalog
        self.environment = environment
        self.scanConfigurationChanged = scanConfigurationChanged
    }
}
```

`scanConfigurationChanged` is called after scan roots or depth change. `ProjectCatalog` takes its roots and depth at initialization (Plan 02 contract), so the app delegate implements this callback with Plan 04's `rebuildCatalog()`, which replaces its `catalog`. That is why `catalog` is a closure: every read returns the catalog that is current at that moment.

- [ ] **Step 3: Write SettingsView with the Display tab**

`Sources/LaunchdotUI/Settings/SettingsView.swift`:

```swift
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case display

    var id: String { rawValue }

    var title: String {
        switch self {
        case .display: "Display"
        }
    }

    var symbol: String {
        switch self {
        case .display: "display"
        }
    }
}

struct SettingsView: View {
    let dependencies: SettingsDependencies
    @State private var selection: SettingsTab = .display

    var body: some View {
        TabView(selection: $selection) {
            ForEach(SettingsTab.allCases) { tab in
                content(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .frame(width: 640, height: 480)
    }

    @ViewBuilder
    private func content(for tab: SettingsTab) -> some View {
        switch tab {
        case .display: DisplaySettingsView(model: dependencies.model)
        }
    }
}
```

- [ ] **Step 4: Write SettingsWindowController**

`Sources/LaunchdotUI/Settings/SettingsWindowController.swift`:

```swift
import AppKit
import SwiftUI

@MainActor
public final class SettingsWindowController: NSWindowController {
    public init(dependencies: SettingsDependencies) {
        let hosting = NSHostingController(rootView: SettingsView(dependencies: dependencies))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Launchdot Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public func show() {
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
```

- [ ] **Step 5: Build and run the whole suite**

Run: `swift build`
Expected: `Build complete!`.

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotUI/Settings
git commit -m "feat(ui): add settings window shell with the display tab"
```

---

### Task 10: General and Projects tabs and the memory warning threshold

General: dot / menu bar toggles (greyed out when the constraint forbids switching off), scan roots (add/remove), scan depth, terminal app, the memory warning threshold of Plan 07 (`ProcessPreferences.memoryWarningFraction`, default 0.5) shown as a percentage from 10 % to 90 % in steps of 5, and Plan 08's `CLIInstallSection(installer: .standard(), searchPath:)` (Plan 08 Task 14, in `Sources/LaunchdotUI/Settings/CLIInstallSection.swift`), mounted once the `PATH` of Plan 02's `EnvironmentStore.current()` is known. Projects: the catalog's detected projects, add folder, rescan. The percent ↔ fraction mapping is pure and tested in Core.

**Files:**
- Create: `Sources/LaunchdotCore/Preferences/MemoryWarningSetting.swift`
- Test: `Tests/LaunchdotCoreTests/MemoryWarningSettingTests.swift`
- Create: `Sources/LaunchdotUI/Settings/GeneralSettingsView.swift`
- Create: `Sources/LaunchdotUI/Settings/ProjectsSettingsView.swift`
- Modify: `Sources/LaunchdotUI/Settings/SettingsView.swift`

- [ ] **Step 1: Write the failing test**

`Tests/LaunchdotCoreTests/MemoryWarningSettingTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class MemoryWarningSettingTests: XCTestCase {
    func testPercentFromFractionRoundsAndClamps() {
        XCTAssertEqual(MemoryWarningSetting.percent(fromFraction: ProcessPreferences.defaultMemoryWarningFraction), 50)
        XCTAssertEqual(MemoryWarningSetting.percent(fromFraction: 0.333), 33)
        XCTAssertEqual(MemoryWarningSetting.percent(fromFraction: 0.01), 10)
        XCTAssertEqual(MemoryWarningSetting.percent(fromFraction: 0.95), 90)
    }

    func testFractionFromPercentClamps() {
        XCTAssertEqual(MemoryWarningSetting.fraction(fromPercent: 25), 0.25, accuracy: 0.000_1)
        XCTAssertEqual(MemoryWarningSetting.fraction(fromPercent: 5), 0.10, accuracy: 0.000_1)
        XCTAssertEqual(MemoryWarningSetting.fraction(fromPercent: 100), 0.90, accuracy: 0.000_1)
    }

    func testRangeAndStep() {
        XCTAssertEqual(MemoryWarningSetting.percentRange, 10...90)
        XCTAssertEqual(MemoryWarningSetting.percentStep, 5)
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `swift test --filter MemoryWarningSettingTests`
Expected: build failure, `cannot find 'MemoryWarningSetting' in scope`.

- [ ] **Step 3: Implement MemoryWarningSetting**

`Sources/LaunchdotCore/Preferences/MemoryWarningSetting.swift`:

```swift
import Foundation

public enum MemoryWarningSetting {
    public static let percentRange = 10...90
    public static let percentStep = 5

    public static func percent(fromFraction fraction: Double) -> Int {
        clamp(Int((fraction * 100).rounded()))
    }

    public static func fraction(fromPercent percent: Int) -> Double {
        Double(clamp(percent)) / 100
    }

    private static func clamp(_ percent: Int) -> Int {
        min(max(percent, percentRange.lowerBound), percentRange.upperBound)
    }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `swift test --filter MemoryWarningSettingTests`
Expected: `Executed 3 tests, with 0 failures`.

- [ ] **Step 5: Write GeneralSettingsView**

`Sources/LaunchdotUI/Settings/GeneralSettingsView.swift`:

```swift
import AppKit
import LaunchdotCore
import SwiftUI

enum FolderPicker {
    @MainActor
    static func pick(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = message
        panel.prompt = "Add"
        return panel.runModal() == .OK ? panel.url : nil
    }
}

extension TerminalApp {
    var title: String {
        switch self {
        case .terminal: "Terminal"
        case .iterm: "iTerm"
        case .ghostty: "Ghostty"
        case .xirp: "Xirp"
        }
    }
}

@MainActor
final class GeneralSettingsModel: ObservableObject {
    @Published private(set) var roots: [URL]
    @Published private(set) var depth: Int
    private let preferences: PreferencesStore
    private let onScanConfigurationChanged: @MainActor () -> Void

    init(preferences: PreferencesStore, onScanConfigurationChanged: @escaping @MainActor () -> Void) {
        self.preferences = preferences
        self.onScanConfigurationChanged = onScanConfigurationChanged
        roots = preferences.value(for: CorePreferences.scanRoots)
        depth = ScanSettings.clampDepth(preferences.value(for: CorePreferences.scanDepth))
    }

    func addRoot(_ url: URL) {
        commitRoots(ScanSettings.adding(url, to: roots))
    }

    func removeRoot(_ url: URL) {
        commitRoots(ScanSettings.removing(url, from: roots))
    }

    func setDepth(_ value: Int) {
        let clamped = ScanSettings.clampDepth(value)
        guard clamped != depth else { return }
        depth = clamped
        preferences.set(clamped, for: CorePreferences.scanDepth)
        onScanConfigurationChanged()
    }

    private func commitRoots(_ next: [URL]) {
        guard next != roots else { return }
        roots = next
        preferences.set(next, for: CorePreferences.scanRoots)
        onScanConfigurationChanged()
    }
}

private enum ShellVariable: String {
    case path = "PATH"
}

struct GeneralSettingsView: View {
    private let environment: EnvironmentStore
    @State private var searchPath: String?
    @StateObject private var model: GeneralSettingsModel
    @StateObject private var terminal: PreferenceField<TerminalApp>
    @StateObject private var memoryWarning: PreferenceField<Double>
    @ObservedObject private var chrome: ChromeSettings

    init(dependencies: SettingsDependencies) {
        let preferences = dependencies.model.preferences
        environment = dependencies.environment
        _model = StateObject(wrappedValue: GeneralSettingsModel(
            preferences: preferences,
            onScanConfigurationChanged: dependencies.scanConfigurationChanged
        ))
        _terminal = StateObject(wrappedValue: PreferenceField(preferences: preferences, key: SessionPreferences.terminalApp))
        _memoryWarning = StateObject(wrappedValue: PreferenceField(
            preferences: preferences,
            key: ProcessPreferences.memoryWarningFraction
        ))
        chrome = dependencies.commands.chrome
    }

    var body: some View {
        Form {
            Section("Dot and menu bar") {
                Toggle("Show the dot", isOn: Binding(
                    get: { chrome.visibility.showDot },
                    set: { chrome.setShowDot($0) }
                ))
                .disabled(!chrome.visibility.canToggleDot)
                Toggle("Show the menu bar icon", isOn: Binding(
                    get: { chrome.visibility.showStatusItem },
                    set: { chrome.setShowStatusItem($0) }
                ))
                .disabled(!chrome.visibility.canToggleStatusItem)
                Text("The dot and the menu bar icon cannot both be turned off.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Project discovery") {
                ForEach(model.roots, id: \.path) { root in
                    HStack {
                        Text(root.path).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Remove") { model.removeRoot(root) }
                    }
                }
                Button("Add Scan Root…") {
                    if let url = FolderPicker.pick(message: "Choose a folder that contains your projects") {
                        model.addRoot(url)
                    }
                }
                Stepper(
                    "Scan depth: \(model.depth)",
                    value: Binding(get: { model.depth }, set: { model.setDepth($0) }),
                    in: ScanSettings.depthRange
                )
            }

            Section("Terminal") {
                Picker("Open logs in", selection: $terminal.value) {
                    ForEach(TerminalApp.allCases, id: \.self) { app in
                        Text(app.title).tag(app)
                    }
                }
            }

            Section("Memory") {
                Stepper(
                    "Warn above \(MemoryWarningSetting.percent(fromFraction: memoryWarning.value))% of physical memory",
                    value: Binding(
                        get: { MemoryWarningSetting.percent(fromFraction: memoryWarning.value) },
                        set: { memoryWarning.value = MemoryWarningSetting.fraction(fromPercent: $0) }
                    ),
                    in: MemoryWarningSetting.percentRange,
                    step: MemoryWarningSetting.percentStep
                )
                Text("Counts Flutter tools, emulators and simulators. The warning appears in the Processes section.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let searchPath {
                CLIInstallSection(installer: .standard(), searchPath: searchPath)
            }
        }
        .formStyle(.grouped)
        .task {
            searchPath = await environment.current()[ShellVariable.path.rawValue] ?? ""
        }
    }
}
```

- [ ] **Step 6: Write ProjectsSettingsView**

`Sources/LaunchdotUI/Settings/ProjectsSettingsView.swift`:

```swift
import LaunchdotCore
import SwiftUI

@MainActor
final class ProjectsSettingsModel: ObservableObject {
    @Published private(set) var entries: [DetectedProject] = []
    @Published private(set) var isScanning = false
    private let catalog: @MainActor () -> ProjectCatalog
    private let preferences: PreferencesStore
    private var listener: Task<Void, Never>?

    init(catalog: @escaping @MainActor () -> ProjectCatalog, preferences: PreferencesStore) {
        self.catalog = catalog
        self.preferences = preferences
    }

    func start() {
        listener?.cancel()
        let catalog = catalog()
        listener = Task {
            entries = await catalog.entries
            for await list in await catalog.updates() {
                entries = list
            }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    func rescan() {
        guard !isScanning else { return }
        isScanning = true
        let catalog = catalog()
        Task {
            await catalog.scan()
            isScanning = false
        }
    }

    func addFolder(_ url: URL) {
        let current = preferences.value(for: CorePreferences.extraProjects)
        preferences.set(ScanSettings.adding(url, to: current), for: CorePreferences.extraProjects)
        let catalog = catalog()
        Task {
            await catalog.add(folder: url)
        }
    }
}

struct ProjectsSettingsView: View {
    @StateObject private var model: ProjectsSettingsModel

    init(dependencies: SettingsDependencies) {
        _model = StateObject(wrappedValue: ProjectsSettingsModel(
            catalog: dependencies.catalog,
            preferences: dependencies.model.preferences
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            List(model.entries, id: \.project.id) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.project.name).font(.headline)
                    Text(entry.project.root.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("\(entry.targets.count) target\(entry.targets.count == 1 ? "" : "s") · \(entry.source.rawValue)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Add Folder…") {
                    if let url = FolderPicker.pick(message: "Choose a project folder") {
                        model.addFolder(url)
                    }
                }
                Button("Rescan") { model.rescan() }
                    .disabled(model.isScanning)
                if model.isScanning {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Text("\(model.entries.count) projects").foregroundStyle(.secondary)
            }
        }
        .padding()
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }
}
```

- [ ] **Step 7: Add the General and Projects tabs to SettingsView**

Replace the whole content of `Sources/LaunchdotUI/Settings/SettingsView.swift` (Task 9) with:

```swift
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case projects
    case display

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .projects: "Projects"
        case .display: "Display"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .projects: "folder"
        case .display: "display"
        }
    }
}

struct SettingsView: View {
    let dependencies: SettingsDependencies
    @State private var selection: SettingsTab = .general

    var body: some View {
        TabView(selection: $selection) {
            ForEach(SettingsTab.allCases) { tab in
                content(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .frame(width: 640, height: 480)
    }

    @ViewBuilder
    private func content(for tab: SettingsTab) -> some View {
        switch tab {
        case .general: GeneralSettingsView(dependencies: dependencies)
        case .projects: ProjectsSettingsView(dependencies: dependencies)
        case .display: DisplaySettingsView(model: dependencies.model)
        }
    }
}
```

- [ ] **Step 8: Build and run the whole suite**

Run: `swift build`
Expected: `Build complete!`.

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 9: Commit**

```bash
git add Sources/LaunchdotCore/Preferences/MemoryWarningSetting.swift Tests/LaunchdotCoreTests/MemoryWarningSettingTests.swift Sources/LaunchdotUI/Settings
git commit -m "feat(ui): add general and projects settings tabs with the memory warning threshold"
```

---

### Task 11: Shortcuts tab and recorder

The recorder is an `NSView` that becomes first responder on click, shows "Type shortcut", and captures the next key combination. Escape cancels; Delete clears the binding; combinations that fail `isValidGlobalBinding` beep and keep recording. Conflicts and registration failures come from `HotkeyManager.issues` and are shown under the row in red.

**Files:**
- Create: `Sources/LaunchdotUI/Settings/ShortcutRecorderView.swift`
- Create: `Sources/LaunchdotUI/Settings/ShortcutsSettingsView.swift`
- Modify: `Sources/LaunchdotUI/Settings/SettingsView.swift`

- [ ] **Step 1: Write the recorder**

`Sources/LaunchdotUI/Settings/ShortcutRecorderView.swift`:

```swift
import AppKit
import LaunchdotCore
import SwiftUI

extension ShortcutModifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        var result: ShortcutModifiers = []
        if flags.contains(.command) { result.insert(.command) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.control) { result.insert(.control) }
        self = result
    }
}

final class RecorderControl: NSView {
    var shortcut: Shortcut? {
        didSet { needsDisplay = true }
    }
    var onChange: ((Shortcut?) -> Void)?
    private var isRecording = false {
        didSet { needsDisplay = true }
    }

    override var acceptsFirstResponder: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: 150, height: 24)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording = true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else { return false }
        handle(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        handle(event)
    }

    private func finishRecording() {
        isRecording = false
        window?.makeFirstResponder(nil)
    }

    private func handle(_ event: NSEvent) {
        let code = UInt32(event.keyCode)
        if code == KeyCode.escape {
            finishRecording()
            return
        }
        if code == KeyCode.delete || code == KeyCode.forwardDelete {
            onChange?(nil)
            finishRecording()
            return
        }
        let candidate = Shortcut(keyCode: code, modifiers: ShortcutModifiers(event.modifierFlags))
        guard candidate.isValidGlobalBinding else {
            NSSound.beep()
            return
        }
        onChange?(candidate)
        finishRecording()
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = isRecording ? 2 : 1
        path.stroke()

        let text: String
        let color: NSColor
        if isRecording {
            text = "Type shortcut"
            color = .secondaryLabelColor
        } else if let shortcut {
            text = ShortcutFormatter.string(for: shortcut)
            color = .labelColor
        } else {
            text = "Not set"
            color = .tertiaryLabelColor
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: color
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let origin = NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2)
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }
}

struct ShortcutRecorderView: NSViewRepresentable {
    let shortcut: Shortcut?
    let onChange: (Shortcut?) -> Void

    func makeNSView(context: Context) -> RecorderControl {
        let control = RecorderControl()
        control.shortcut = shortcut
        control.onChange = onChange
        return control
    }

    func updateNSView(_ control: RecorderControl, context: Context) {
        control.shortcut = shortcut
        control.onChange = onChange
    }
}
```

- [ ] **Step 2: Write the Shortcuts tab**

`Sources/LaunchdotUI/Settings/ShortcutsSettingsView.swift`:

```swift
import LaunchdotCore
import SwiftUI

@MainActor
final class ShortcutsSettingsModel: ObservableObject {
    @Published private(set) var bindings: [ShortcutAction: Shortcut]
    let hotkeys: HotkeyManager
    private let preferences: PreferencesStore

    init(preferences: PreferencesStore, hotkeys: HotkeyManager) {
        self.preferences = preferences
        self.hotkeys = hotkeys
        bindings = preferences.value(for: ShortcutPreferences.bindings)
    }

    func set(_ shortcut: Shortcut?, for action: ShortcutAction) {
        var next = bindings
        next[action] = shortcut
        commit(next)
    }

    func resetToDefaults() {
        commit(ShortcutPreferences.bindings.defaultValue)
    }

    private func commit(_ next: [ShortcutAction: Shortcut]) {
        bindings = next
        preferences.set(next, for: ShortcutPreferences.bindings)
        hotkeys.apply(next)
    }
}

struct ShortcutsSettingsView: View {
    @StateObject private var model: ShortcutsSettingsModel

    init(dependencies: SettingsDependencies) {
        _model = StateObject(wrappedValue: ShortcutsSettingsModel(
            preferences: dependencies.model.preferences,
            hotkeys: dependencies.hotkeys
        ))
    }

    var body: some View {
        Form {
            Section("Global shortcuts") {
                ForEach(ShortcutAction.allCases, id: \.self) { action in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(action.title)
                            Spacer()
                            ShortcutRecorderView(shortcut: model.bindings[action]) { model.set($0, for: action) }
                                .frame(width: 150, height: 24)
                            Button("Clear") { model.set(nil, for: action) }
                                .disabled(model.bindings[action] == nil)
                        }
                        if let issue = model.hotkeys.issues[action] {
                            Text(issue.message)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
            }
            Section {
                Button("Restore Defaults") { model.resetToDefaults() }
                Text("Click a field and press the combination. Delete clears it, Escape cancels. A shortcut needs ⌘, ⌥ or ⌃, or a function key.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
```

- [ ] **Step 3: Add the Shortcuts tab to SettingsView**

Replace the whole content of `Sources/LaunchdotUI/Settings/SettingsView.swift` (Task 10) with:

```swift
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case projects
    case display
    case shortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .projects: "Projects"
        case .display: "Display"
        case .shortcuts: "Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .projects: "folder"
        case .display: "display"
        case .shortcuts: "keyboard"
        }
    }
}

struct SettingsView: View {
    let dependencies: SettingsDependencies
    @State private var selection: SettingsTab = .general

    var body: some View {
        TabView(selection: $selection) {
            ForEach(SettingsTab.allCases) { tab in
                content(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .frame(width: 640, height: 480)
    }

    @ViewBuilder
    private func content(for tab: SettingsTab) -> some View {
        switch tab {
        case .general: GeneralSettingsView(dependencies: dependencies)
        case .projects: ProjectsSettingsView(dependencies: dependencies)
        case .display: DisplaySettingsView(model: dependencies.model)
        case .shortcuts: ShortcutsSettingsView(dependencies: dependencies)
        }
    }
}
```

- [ ] **Step 4: Build and run the whole suite**

Run: `swift build`
Expected: `Build complete!`.

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 5: Commit**

```bash
git add Sources/LaunchdotUI/Settings
git commit -m "feat(ui): add shortcuts settings tab with a key recorder"
```

---

### Task 12: Notifications, Updates and Diagnostics tabs

Notifications: one toggle per `NotificationKind` (Plan 05 key `SessionPreferences.enabledNotifications`). Updates: only the channel picker bound to `UpdatePreferences.channel`. Plan 12 runs after this plan and replaces the whole content of `UpdatesSettingsView.swift` with its Sparkle-aware version (same `UpdatesSettingsView(dependencies:)` initializer, so `SettingsView` keeps compiling); this plan references no Plan 12 type. Diagnostics: `ToolDiagnostics.evaluate` over the captured environment, with a recheck and a "reload shell environment" action.

**Files:**
- Create: `Sources/LaunchdotUI/Settings/NotificationsSettingsView.swift`
- Create: `Sources/LaunchdotUI/Settings/UpdatesSettingsView.swift`
- Create: `Sources/LaunchdotUI/Settings/DiagnosticsSettingsView.swift`
- Modify: `Sources/LaunchdotUI/Settings/SettingsView.swift`

- [ ] **Step 1: Write NotificationsSettingsView**

`Sources/LaunchdotUI/Settings/NotificationsSettingsView.swift`:

```swift
import LaunchdotCore
import SwiftUI

extension NotificationKind {
    var title: String {
        switch self {
        case .buildFinished: "Build finished (panel closed)"
        case .buildFailed: "Build failed"
        case .sessionExited: "Session exited unexpectedly"
        case .deviceDisconnected: "Device disconnected during a session"
        }
    }
}

struct NotificationsSettingsView: View {
    @StateObject private var enabled: PreferenceField<Set<NotificationKind>>

    init(dependencies: SettingsDependencies) {
        _enabled = StateObject(wrappedValue: PreferenceField(
            preferences: dependencies.model.preferences,
            key: SessionPreferences.enabledNotifications
        ))
    }

    var body: some View {
        Form {
            Section("Notify me when") {
                ForEach(NotificationKind.allCases, id: \.self) { kind in
                    Toggle(kind.title, isOn: binding(for: kind))
                }
            }
        }
        .formStyle(.grouped)
    }

    private func binding(for kind: NotificationKind) -> Binding<Bool> {
        Binding(
            get: { enabled.value.contains(kind) },
            set: { isOn in
                if isOn {
                    enabled.value.insert(kind)
                } else {
                    enabled.value.remove(kind)
                }
            }
        )
    }
}
```

- [ ] **Step 2: Write UpdatesSettingsView**

`Sources/LaunchdotUI/Settings/UpdatesSettingsView.swift`:

```swift
import LaunchdotCore
import SwiftUI

extension UpdateChannel {
    var title: String {
        switch self {
        case .stable: "Stable"
        case .beta: "Beta"
        }
    }

    var explanation: String {
        switch self {
        case .stable: "Tested releases only."
        case .beta: "Early builds with new features. May be less stable."
        }
    }
}

struct UpdatesSettingsView: View {
    @StateObject private var channel: PreferenceField<UpdateChannel>

    init(dependencies: SettingsDependencies) {
        _channel = StateObject(wrappedValue: PreferenceField(
            preferences: dependencies.model.preferences,
            key: UpdatePreferences.channel
        ))
    }

    var body: some View {
        Form {
            Section("Update channel") {
                Picker("Receive", selection: $channel.value) {
                    ForEach(UpdateChannel.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.radioGroup)
                Text(channel.value.explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
```

- [ ] **Step 3: Write DiagnosticsSettingsView**

`Sources/LaunchdotUI/Settings/DiagnosticsSettingsView.swift`:

```swift
import LaunchdotCore
import SwiftUI

@MainActor
final class DiagnosticsModel: ObservableObject {
    @Published private(set) var reports: [ToolReport] = []
    @Published private(set) var isRefreshing = false
    private let environment: EnvironmentStore

    init(environment: EnvironmentStore) {
        self.environment = environment
    }

    func evaluate() {
        Task {
            let captured = await environment.current()
            reports = ToolDiagnostics.evaluate(environment: captured, files: FileManagerChecker())
        }
    }

    func recapture() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            try? await environment.refresh()
            let captured = await environment.current()
            reports = ToolDiagnostics.evaluate(environment: captured, files: FileManagerChecker())
            isRefreshing = false
        }
    }
}

struct DiagnosticsSettingsView: View {
    @StateObject private var model: DiagnosticsModel

    init(dependencies: SettingsDependencies) {
        _model = StateObject(wrappedValue: DiagnosticsModel(environment: dependencies.environment))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            List(model.reports, id: \.tool) { report in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: report.isAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(report.isAvailable ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(report.tool.title).font(.system(.headline, design: .monospaced))
                        if let path = report.resolvedPath {
                            Text(path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else {
                            Text("Not found. Disables:")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ForEach(report.disabledFeatures, id: \.self) { feature in
                                Text("• \(feature.title)").font(.caption)
                            }
                        }
                    }
                }
            }
            HStack {
                Button("Recheck") { model.evaluate() }
                Button("Reload Shell Environment") { model.recapture() }
                    .disabled(model.isRefreshing)
                if model.isRefreshing {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .padding()
        .onAppear { model.evaluate() }
    }
}
```

- [ ] **Step 4: Add the remaining tabs to SettingsView**

Replace the whole content of `Sources/LaunchdotUI/Settings/SettingsView.swift` (Task 11) with the final version:

```swift
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case projects
    case display
    case shortcuts
    case notifications
    case updates
    case diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .projects: "Projects"
        case .display: "Display"
        case .shortcuts: "Shortcuts"
        case .notifications: "Notifications"
        case .updates: "Updates"
        case .diagnostics: "Diagnostics"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .projects: "folder"
        case .display: "display"
        case .shortcuts: "keyboard"
        case .notifications: "bell"
        case .updates: "arrow.down.circle"
        case .diagnostics: "stethoscope"
        }
    }
}

struct SettingsView: View {
    let dependencies: SettingsDependencies
    @State private var selection: SettingsTab = .general

    var body: some View {
        TabView(selection: $selection) {
            ForEach(SettingsTab.allCases) { tab in
                content(for: tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .frame(width: 640, height: 480)
    }

    @ViewBuilder
    private func content(for tab: SettingsTab) -> some View {
        switch tab {
        case .general: GeneralSettingsView(dependencies: dependencies)
        case .projects: ProjectsSettingsView(dependencies: dependencies)
        case .display: DisplaySettingsView(model: dependencies.model)
        case .shortcuts: ShortcutsSettingsView(dependencies: dependencies)
        case .notifications: NotificationsSettingsView(dependencies: dependencies)
        case .updates: UpdatesSettingsView(dependencies: dependencies)
        case .diagnostics: DiagnosticsSettingsView(dependencies: dependencies)
        }
    }
}
```

- [ ] **Step 5: Build and run the whole suite**

Run: `swift build`
Expected: `Build complete!`.

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotUI/Settings
git commit -m "feat(ui): add notifications, updates and diagnostics settings tabs"
```

---

### Task 13: Composition — ChromeAssembly

`ChromeAssembly` is the single object the app delegate creates. It builds one shared `AppCommands`, the hotkey manager, the status item and the settings window, applies dot visibility through Plan 04's `DotPanelController.show()`/`hide()`, opens the panel with `setPresentation(.panel)`, re-hides a temporarily shown dot when the panel closes, and opens Settings when Plan 04's panel footer posts `Notification.Name.launchdotOpenSettings`. The app delegate passes Plan 04's `runLastSelection()` and `rebuildCatalog()` as the run-last and scan-configuration callbacks.

**Files:**
- Create: `Sources/App/ChromeAssembly.swift`
- Modify: `Sources/App/AppDelegate.swift` (Plan 04, as left by Plans 05, 07 and 06)

- [ ] **Step 1: Check the Plan 04 names this task uses**

Run: `grep -rn "launchdotOpenSettings" Sources/LaunchdotUI`
Expected: a match in `Sources/LaunchdotUI/AppNotifications.swift` (the definition) and one in `Sources/LaunchdotUI/PanelView.swift` (the footer's Settings button). This plan must not define it.

Run: `grep -n "public func show()\|public func hide()\|public func setPresentation" Sources/LaunchdotUI/DotPanelController.swift; grep -n "func runLastSelection\|func rebuildCatalog\|dotPanel.show()" Sources/App/AppDelegate.swift`
Expected: the three `DotPanelController` methods, `runLastSelection()`, `rebuildCatalog()`, and the `dotPanel.show()` call Plan 04 placed at the end of `applicationDidFinishLaunching`, right after `rebuildCatalog()`.

- [ ] **Step 2: Write ChromeAssembly**

`Sources/App/ChromeAssembly.swift`:

```swift
import AppKit
import Combine
import LaunchdotCore
import LaunchdotUI
import Observation

@MainActor
final class ChromeAssembly {
    let commands: AppCommands
    let hotkeys: HotkeyManager
    let statusItem: StatusItemController
    let settings: SettingsWindowController
    private let model: AppModel
    private let dotPanel: DotPanelController
    private var visibilityCancellable: AnyCancellable?
    private var settingsObserver: NSObjectProtocol?

    init(
        model: AppModel,
        dotPanel: DotPanelController,
        catalog: @escaping @MainActor () -> ProjectCatalog,
        environment: EnvironmentStore,
        runLast: @escaping @MainActor () async -> Void,
        scanConfigurationChanged: @escaping @MainActor () -> Void
    ) {
        self.model = model
        self.dotPanel = dotPanel

        let commands = AppCommands(model: model)
        commands.runLastHandler = runLast
        commands.openPanelHandler = { [weak dotPanel] in
            dotPanel?.show()
            dotPanel?.setPresentation(.panel)
        }
        self.commands = commands

        let hotkeys = HotkeyManager(model: model, commands: commands)
        self.hotkeys = hotkeys
        statusItem = StatusItemController(model: model, commands: commands)
        settings = SettingsWindowController(dependencies: SettingsDependencies(
            model: model,
            commands: commands,
            hotkeys: hotkeys,
            catalog: catalog,
            environment: environment,
            scanConfigurationChanged: scanConfigurationChanged
        ))

        commands.openSettingsHandler = { [weak self] in
            self?.settings.show()
        }
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .launchdotOpenSettings,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.settings.show() }
        }
        dotPanel.show()
        visibilityCancellable = commands.chrome.$visibility.sink { [weak self] visibility in
            self?.applyDotVisibility(visibility)
        }
        applyDotVisibility(commands.chrome.visibility)
        observePresentation()
    }

    private func applyDotVisibility(_ visibility: ChromeVisibility) {
        if visibility.showDot {
            dotPanel.show()
        } else {
            if model.presentation != .rest {
                dotPanel.setPresentation(.rest)
            }
            dotPanel.hide()
        }
    }

    private func observePresentation() {
        withObservationTracking {
            _ = model.presentation
        } onChange: { [weak self] in
            Task { @MainActor in self?.presentationChanged() }
        }
    }

    private func presentationChanged() {
        if model.presentation == .rest && !commands.chrome.visibility.showDot {
            dotPanel.hide()
        }
        observePresentation()
    }
}
```

- [ ] **Step 3: Wire it into the app delegate**

`ChromeAssembly` shows or hides the dot according to the chrome preference, so it replaces Plan 04's `dotPanel.show()` call. `catalog:` is a closure over the delegate's `catalog` because `rebuildCatalog()` replaces it. `scanConfigurationChanged:` stays the last argument, written exactly as below: Plan 12 appends `updates: updateController` after it.

In `Sources/App/AppDelegate.swift`, add the stored property.

Before:

```swift
    private var discoverySDK: FlutterSDK?
```

After:

```swift
    private var discoverySDK: FlutterSDK?
    private var chrome: ChromeAssembly?
```

At the end of `applicationDidFinishLaunching`, replace the `dotPanel.show()` call.

Before:

```swift
        rebuildCatalog()
        dotPanel.show()
    }
```

After:

```swift
        rebuildCatalog()
        chrome = ChromeAssembly(
            model: model,
            dotPanel: dotPanel,
            catalog: { [unowned self] in self.catalog },
            environment: environmentStore,
            runLast: { [weak self] in await self?.runLastSelection() },
            scanConfigurationChanged: { [weak self] in self?.rebuildCatalog() }
        )
    }
```

- [ ] **Step 4: Generate the project and build the app**

Run: `xcodegen generate && xcodebuild -scheme Launchdot -destination 'platform=macOS' build`
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Run the whole test suite**

Run: `swift test`
Expected: all tests pass, 0 failures.

- [ ] **Step 6: Commit**

```bash
git add Sources/App
git commit -m "feat(app): assemble hotkeys, status item and settings window"
```

---

### Task 14: Manual verification checklist

UI is validated manually (spec §12). Run the app (`xcodebuild -scheme Launchdot -destination 'platform=macOS' build`, then launch the built app) and tick each item.

- [ ] **Step 1: Global shortcut**
  - With no preferences set, press `⌥⌘L` from another app: the panel opens, focus stays in the other app's editor.
  - Settings › Shortcuts: click the Open panel field, press `⌃⌥P`; the field shows `⌃⌥P` and `⌥⌘L` no longer opens the panel.
  - Assign Hot reload the same combination as Open panel: the Hot reload row shows red "Already used by “Open panel”." and only Open panel fires.
  - Assign `⇧L` (no anchor modifier): the system beeps and recording continues.
  - While recording, pressing a currently bound combination does not fire its action.
  - Assign a combination another app already owns (for example one registered by a launcher): the row shows "Already in use by another app or the system."
  - Delete clears a binding; Escape cancels recording; Restore Defaults returns to `⌥⌘L` only.
  - Relaunch: bindings persist. No Accessibility prompt appears at any point.

- [ ] **Step 2: Hot reload, restart, run last**
  - Start a session. Assign `⌃⌥R` to Hot reload active session: pressing it reloads the active session and the pill shows the duration.
  - Assign Hot restart and Run last; with no active session, Hot reload does nothing and does not crash.

- [ ] **Step 3: Menu bar item**
  - Settings › General › "Show the menu bar icon" on: the half moon appears in the menu bar and adapts to light/dark menu bars (template image).
  - Idle: half moon. Start a session: crescent while building, full disc when running. Break the build: red disc. Stop the session: half moon again.
  - Activity Monitor › Launchdot idle with the item visible: CPU stays 0.0% (no timer-driven redraw).
  - Menu: Open Panel opens the panel; Run Last is disabled when `runLastHandler` finds nothing to run and enabled otherwise; Reload Active Session is disabled with no session; Hide Dot hides the dot and the item then reads Show Dot; Show Dot brings it back; Settings… opens the window; Quit Launchdot quits.

- [ ] **Step 4: Dot / menu bar constraint**
  - With the menu bar icon off: the "Show the dot" toggle is disabled.
  - Turn the menu bar icon on, turn the dot off: the "Show the menu bar icon" toggle is now disabled.
  - With the dot hidden, `⌥⌘L` shows the panel; closing the panel hides the dot again.
  - Quit and relaunch with both stored off: `PreferencesStore` keeps each value as JSON data, so run `defaults write com.samuelbrandani.launchdot chrome.showDot -data 66616c7365` and `defaults write com.samuelbrandani.launchdot chrome.showStatusItem -data 66616c7365` (the bytes of `false`). The dot is visible on launch.

- [ ] **Step 5: Settings window**
  - Opens from the status item menu and from the panel footer; brings itself to the front from an accessory app; reopening reuses the same window.
  - General: add a scan root via the folder picker (it appears; adding it twice does not duplicate); remove it, and the Run section's project list follows after the rescan (`rebuildCatalog()`); Stepper stays within 1...8; terminal picker lists Terminal, iTerm, Ghostty, Xirp and persists.
  - General › Command line: the `launchdot` row shows its install state; Install links it into `~/.local/bin`, Remove unlinks it, and the PATH hint appears when `~/.local/bin` is not on the captured shell `PATH`.
  - General › Memory: the stepper starts at 50% and moves in steps of 5 between 10% and 90%. Set 10%, open the panel with a session running: the Processes section shows the memory warning banner. Set it back to 50%.
  - Projects: list fills after a rescan; Add Folder… adds a project folder; Rescan shows the spinner and disables itself while scanning.
  - Display: the Plan 04 view renders inside the tab.
  - Notifications: four toggles; turning one off persists across relaunch.
  - Updates: Stable/Beta radio persists; after choosing Beta, `defaults read com.samuelbrandani.launchdot updates.channel` prints the JSON bytes of `"beta"` (`{length = 6, bytes = 0x226265746122}`). Plan 12 later adds the Sparkle controls to this tab.
  - Diagnostics: every tool shows a path or "Not found. Disables:" with the feature list; Reload Shell Environment shows the spinner and re-evaluates; temporarily renaming `adb` out of `PATH` and rechecking lists the Android actions as disabled.

- [ ] **Step 6: Commit any fixes found**

```bash
git add -A
git commit -m "fix(ui): address issues found in manual verification"
```

- [ ] **Step 7: Mark the plan done in the roadmap**

In `docs/superpowers/plans/2026-12-01-roadmap.md`, change the status of row 10 from `[written](2026-12-01-10-shortcuts-menubar-settings.md)` to `done`, then:

```bash
git add docs/superpowers/plans/2026-12-01-roadmap.md
git commit -m "docs: mark plan 10 as done"
```

---

## Spec coverage

| Spec requirement | Task |
|---|---|
| §3.3 default `⌥⌘L` opens the panel; reload, restart, run-last configurable and unassigned | 1, 7, 11 |
| §3.3 / conflict detection, registration failure surfaced | 3, 11 |
| §3.4 status item with menu: open panel, run last, reload active, hide/show dot, quit | 8 |
| §3.4 never both dot and menu bar icon disabled | 4, 10, 13 |
| §3.4 / §11.3 status mirrors aggregate phase, no continuous animation | 8 |
| §4.5 preferences: scan roots, explicit projects, shortcuts, terminal app, notification toggles, update channel | 5, 10, 11, 12 |
| §11.8 configurable memory warning share (Plan 07 `ProcessPreferences.memoryWarningFraction`) | 10 |
| §3.3 no Accessibility permission (Carbon `RegisterEventHotKey`) | 7 |
| §9 diagnostics: flutter, fvm, adb, emulator, avdmanager, xcrun, bundletool and the features each disables | 6, 12 |
| Settings window tabs General, Projects, Display, Shortcuts, Notifications, Updates, Diagnostics | 9, 10, 11, 12 |
