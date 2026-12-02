# Launchdot — Design Spec

Date: 2026-12-01
Status: approved design, full project scope (no MVP cut; execution order is decided separately)

## 1. Problem

Running a mobile/web app day to day still requires an IDE window open just for the "play" button, the device picker and emulator management. Developers who work through terminal agents (Claude Code, Xirp, OpenCode) keep VS Code or Android Studio open only for that.

Existing tools cover pieces of it:

| Tool | Covers | Gap |
|---|---|---|
| MiniSim | launch iOS simulators / Android emulators from the menu bar | does not run your app |
| DevDock | discover projects, start/stop them | menu bar only, no hot reload / device-aware run |
| Expo Orbit | install builds on devices | Expo/React Native only |
| Oh My Android | floating emulator controls, MCP server | Android only, no app run |

None closes the full loop: pick project + target + device, run, hot reload, see logs, manage emulators and stray processes.

## 2. Product

**Launchdot** — run your app without opening an IDE. A dot pinned to the edge of the Mac screen that manages your project's runs, emulators and processes: pick a device, press play, hot reload.

- Platform: macOS 14+.
- License: MIT, public repository `Samuelbrandani/launchdot`.
- Flutter is the reference provider. Any other stack plugs in through a configurable command provider.

## 3. User experience

### 3.1 The dot

A borderless, non-activating floating panel on a screen edge (right by default, left optional).

| State | Look |
|---|---|
| Rest | 30 px dot, half hidden past the screen edge. Color = aggregate status of sessions. Badge with session count when more than one (`●2`). |
| Hover | Expands into a pill: status dot, `target · device` of the active session, buttons hot reload ⚡, hot restart ⟳, stop ■. Last reload time shown after a reload (`⚡ 312ms`). When there is no session, the pill shows ▶ with the last used project/target/device. |
| Click on the pill label | Opens the full panel. |
| Drag | Moves the dot vertically along the edge, or to the other edge. Position persists per display. |

Status is drawn as a moon phase (see §3.7): new moon idle, waxing crescent building/reloading (fills with build progress when known), full moon running, blood moon failed. Aggregate = most urgent session: failed > building > running > idle.

Panel behavior: never steals focus from the editor/terminal, visible on all Spaces and over full-screen apps.

#### Display placement

Settings › Display chooses where the dot lives. Multi-monitor setups are a first-class case.

| Mode | Behavior |
|---|---|
| Specific display (default) | The dot stays on the chosen display. The picker lists connected displays by name and resolution, with an "Identify" button that flashes a label on each screen. Default choice on first launch: the main display. |
| Main display | Follows whichever display macOS marks as main (the one with the menu bar). |
| Display with the mouse | Moves to the display under the pointer after it rests there for 1 s. |
| Display with the focused window | Moves to the display of the frontmost app's key window. |

- The chosen display is stored by its stable UUID (`CGDisplayCreateUUIDFromDisplayID`), not by index or ID, so it survives reboots, reconnections and changes in display arrangement.
- Edge (left/right) and vertical position are stored per display UUID.
- When the chosen display disconnects, the dot falls back to the main display and returns automatically when it reconnects. The fallback is shown in Settings ("Studio Display not connected — showing on Built-in Retina Display").
- Clamshell mode, resolution changes and arrangement changes reposition the dot inside the visible frame of its display (`NSScreen.visibleFrame`), never off-screen or under the Dock.
- Dragging the dot onto another display while in "Specific display" mode asks once whether to make that display the new choice.

### 3.2 The panel

Sections, top to bottom:

1. **Run** — project picker, target picker, device picker, ▶ Run. Last selection persisted per project.
2. **Sessions** — one row per running session: status, project, target, device, uptime, actions (reload, restart, stop, open log, open URL for web). Selecting a row makes it the pill's active session. "Reload all" when more than one session belongs to the same project.
3. **Devices** — connected devices and available emulators/simulators, with actions (see §6).
4. **Processes** — stray processes (see §7).
5. **Log** — tail of the selected session log, with "Open in terminal" (the configured terminal app is launched with `open -a` running `tail -F` on the log file; no AppleScript, so no Automation permission).

Footer: settings, diagnostics, quit.

The panel floats 24 px from the screen edge, 360 px wide, radius 18, on the `#161A1F` surface at 97% with a `#2E343C` border and a `0 24 60` shadow. A header shows the selected project (Space Grotesk 700) and the session count. The pill is 52 px tall, radius 26 on its inner side, with 36 px controls.

### 3.3 Global shortcut

Configurable global shortcut (default `⌥⌘L`) opens the panel. Secondary shortcuts (unassigned by default, configurable): hot reload active session, hot restart active session, run last.

### 3.4 Menu bar icon

Optional status item mirroring the dot's aggregate status, with a menu for: open panel, run last, reload active, hide/show dot, Settings…, quit. Either the dot or the menu bar icon can be disabled, never both.

### 3.5 Drag and drop install

Dropping a `.apk`, `.aab` (via bundletool when available), `.app` or `.ipa` onto the dot opens a device chooser filtered by platform, installs, and offers to launch. Covers testing CI builds (Codemagic artifacts) without compiling.

### 3.6 Notifications

macOS notifications for: build finished (when the panel is closed), build failed, session exited unexpectedly, device disconnected with an active session. Each type can be toggled.

### 3.7 Visual identity

Reference boards: `Design/identity/Main.html` (brand sheet), `Design/identity/Mark.html` (mark, app icon, small sizes), `Design/identity/Product.html` (the dot in use).

- Concept: the dot cut by the screen edge is a half moon; the screen edge is the terminator.
- Mark: one circle cut vertically through its center, flat moonlight fill, no outline. Wordmark `launchdot` in Space Grotesk 500, followed by the half moon.
- Status = moon phase: new moon (idle), waxing crescent (building), full moon (running), blood moon (failed).
- Palette: Night `#08090D`, Moonlight `#ECEAE4`, Wax `#F2B544`, Eclipse `#B8322F`, muted text `#8B8E98`.
- Type: Space Grotesk (display), Inter (interface), JetBrains Mono (logs, IDs).
- App icon: night-sky squircle, moon rising from its right edge, two craters, three stars. Menu bar icon: the half moon alone as a template image.
- Phases in detail: idle `#141722` with a `#3A3F4D` rim; building a Wax crescent that fills with build progress; running flat Moonlight with two `#CFC9BC` craters; failed `#B8322F` with a `#E5484D` rim and one `#8E2523` crater.
- Motion: phase changes morph in Core Animation; a failure pulses once; the halo breathes (opacity .55 ↔ .85, 4 s, ease-in-out) only while building on a visible display; hover expands with a spring that settles within 150 ms. Reduce Motion turns every animation into a crossfade or an instant change.

## 4. Architecture

Single Swift app, SwiftUI + AppKit, project generated by XcodeGen. Modules with one-directional dependencies:

```
DotUI ──▶ Core ◀── Providers
  │         ▲          │
  │         │          ▼
  └──────▶ Config    System (process, shell env, devices tooling)
MCPServer / CLI ──▶ Core
```

- **DotUI** — `NSPanel` hosting SwiftUI views (dot, pill, panel, settings). Renders `Core` state, emits intents. No Flutter or process logic.
- **Core** — app state and orchestration. Owns `Project`, `Target`, `Device`, `RunSession`, `ManagedProcess`. Routes intents to providers. Single source of truth observed by UI, MCP and CLI.
- **Providers** — `Provider` protocol and implementations (`FlutterProvider`, `CommandProvider`).
- **Config** — reads `.launchdot.yml`, merges with auto-detection, stores app preferences.
- **System** — login-shell environment capture, process spawning/supervision, `xcrun simctl` and `adb`/`emulator` wrappers, process table scanning.
- **MCPServer / CLI** — local control surface for agents and scripts (see §8).

### 4.1 Domain model

| Entity | Fields |
|---|---|
| `Project` | id, name, root path, provider kind, config source (detected / file) |
| `Target` | name, provider-specific options (Flutter: flavor, entry, dart-defines, extra args, web port) |
| `Device` | id, name, platform (ios, android, web, macos, linux, windows), kind (physical, emulator, simulator, browser), state (booted, offline, available) |
| `RunSession` | id, project, target, device, status, started at, pid, log file path, web URL, last reload duration |
| `ManagedProcess` | pid, command, kind (flutter run, dart, emulator, simulator), owner (session id or stray), ports |

`RunSession.status`: `starting → building → running ⇄ reloading → stopped | failed`.

### 4.2 Provider protocol

Running, detecting and listing devices are three separate roles:

```swift
protocol Provider {
    var kind: ProviderKind { get }
    func run(project: Project, target: Target, device: Device) async throws -> RunHandle
}

protocol ProjectDetector {
    func detect(at root: URL) async -> DetectedProject?
}

protocol RunHandle {
    var events: AsyncStream<RunEvent> { get }
    func hotReload() async throws -> Duration
    func hotRestart() async throws -> Duration
    func stop() async
}
```

`RunEvent`: `log(line)`, `progress(message)`, `started(url?)`, `reloaded(duration)`, `failed(summary)`, `exited(code)`.

- `Provider` only runs. `FlutterProvider` and `CommandProvider` also conform to `ProjectDetector`, and the project catalog (§4.6) asks every registered detector.
- Device lists do not come from `Provider`. Flutter devices and emulators come from `DeviceCatalog`, fed by one `flutter daemon` per SDK (§4.3, §11.6); `xcrun simctl` and `adb` lists come from the device tooling (§6). `CommandProvider` lists devices by running its configured `devices` command (§4.4), exposed as plain methods, not through the protocol.

### 4.3 FlutterProvider

- Device discovery: one long-lived `flutter daemon` per Flutter SDK in use; `device.added` / `device.removed` events feed `DeviceCatalog`. Emulators listed via `emulator.getEmulators`.
- Run: `flutter run --machine -d <device> [--flavor <f>] [-t <entry>] [--dart-define k=v…] [--web-port <p>] [extra args]`, spawned in the target's `cwd`.
- Control over JSON-RPC on stdin/stdout: `app.restart {fullRestart:false}` = hot reload, `{fullRestart:true}` = hot restart, `app.stop` = stop.
- Events: `app.start`, `app.started`, `app.progress`, `app.webLaunchUrl`, `app.stop`, `daemon.logMessage`; plain stdout lines go to the log.
- SDK resolution: if `.fvmrc` exists (or `fvm: true`), commands run as `fvm flutter …`; otherwise `flutter` from the captured environment.
- Auto-detection: root has `pubspec.yaml` with `flutter` dependency; targets from `lib/main_<name>.dart` files and Android `productFlavors`; a `default` target for `lib/main.dart` when no flavors exist.
- Web: `chrome` and `web-server` devices come from the daemon. For `web-server`, the URL from `app.webLaunchUrl` is shown with an "open in browser" action.

### 4.4 CommandProvider

For stacks without a machine protocol. Configured in `.launchdot.yml`:

```yaml
provider: command
cwd: .
devices: "xcrun simctl list devices booted -j"
devicesFormat: simctl-json
run: "npx expo run:ios --device {device}"
keys:
  reload: "r"
  restart: "R"
  stop: "^C"
ready: "Logs for your project will appear below"
```

- `devices` output formats: `simctl-json`, `adb-devices`, `lines` (one `id<TAB>name` per line).
- Reload/restart send the configured keys to the process stdin (PTY). Duration is unknown, shown as "sent".
- `ready` is a regex on stdout that flips the session from building to running.
- Built-in presets selectable by `preset:` — `expo`, `react-native`, `vite` — which fill the fields above.

### 4.5 Configuration

Precedence: `.launchdot.yml` in the repo > auto-detection > app defaults.

Flutter example (ISA Atende monorepo):

```yaml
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
```

A repository may hold several projects with `projects:` as a list of the blocks above, each with a `name`.

App preferences (stored in `UserDefaults`, editable in Settings): project roots to scan, explicitly added projects, display placement mode and chosen display UUID, edge and position per display, shortcuts, terminal app for "open in terminal" (Terminal, iTerm, Ghostty, Xirp), notification toggles, auto-update channel.

### 4.6 Project discovery

Settings hold one or more scan roots (e.g. `~/Documents/workspace`). A background scan (depth-limited, default 4, skipping `node_modules`, `build`, `.dart_tool`, `Pods`, `.git`) finds projects any provider detects, plus any folder with `.launchdot.yml`. Rescan on demand and on FSEvents changes under the roots. Projects can also be added by drag-and-drop of a folder onto the panel.

## 5. Sessions and logs

- Any number of concurrent sessions, across projects and devices.
- One session per (project, target, device) tuple; running the same tuple again restarts it.
- Each session writes to `~/Library/Logs/Launchdot/<project>/<session-id>.log`; logs older than 7 days are pruned.
- "Open in terminal" runs `tail -F <log>` (follows the file across rotation) in the configured terminal app, launched with `open -a` (Terminal and iTerm open a generated `.command` script, Ghostty gets the command through `open -na Ghostty --args -e`, Xirp through its CLI). No AppleScript.
- Panel log view: last 500 lines, filter box, copy, errors highlighted.
- Each session counts the lines appended to its log since it started. That count is the log's line cursor: `read_log` / `launchdot log` return it, and `--since <cursor>` asks only for newer lines (§8). It is a line position, not a time.

## 6. Devices and emulators

Unified list from providers, `xcrun simctl` and `adb`/`emulator`.

| Action | iOS simulator | Android emulator | Physical device |
|---|---|---|---|
| Boot / shut down | `simctl boot/shutdown` | `emulator -avd`, `adb emu kill` | — |
| Cold boot | — | `-no-snapshot-load` | — |
| Wipe data | `simctl erase` | `-wipe-data` | — |
| Create / delete | `simctl create/delete` (runtime + device type picker) | `avdmanager create/delete` (system image picker) | — |
| Copy ID / name | UDID | serial | UDID / serial |
| Screenshot | `simctl io screenshot` | `adb exec-out screencap` | Android only |
| Record screen | `simctl io recordVideo` | `adb shell screenrecord` | Android only |
| Open deep link | `simctl openurl` | `adb shell am start -d` | Android only |
| Set location | `simctl location set` | `adb emu geo fix` | — |
| Light/dark mode | `simctl ui appearance` | `adb shell cmd uimode night` | Android only |
| Network on/off | — | `adb shell svc wifi/data` | Android only |
| Install build | `simctl install` | `adb install` | `adb install`; iOS via `devicectl` |

Screenshots and recordings save to `~/Desktop` (configurable) and are copied to the clipboard as a file. Deep links and locations keep a per-project history.

## 7. Processes

The Processes section lists, refreshed every 3 s while visible:

- processes owned by Launchdot sessions;
- stray `flutter run`, `flutter_tools`, `dart` (DevTools, analysis server excluded), `qemu-system-*` (Android emulator) and `Simulator` processes not owned by Launchdot, with command line, uptime and listening ports.

Actions: stop (SIGTERM, then SIGKILL after 5 s), copy PID, "free port" (find the process listening on a given port and stop it).

## 8. Agent integration: MCP server and CLI

A local control surface over the same `Core`.

- **CLI `launchdot`** (embedded in the app at `Launchdot.app/Contents/Helpers/launchdot` and symlinked to `~/.local/bin/launchdot` from Settings), talking to the app over a Unix socket at `~/Library/Application Support/Launchdot/launchdot.sock`. The app is started if not running.
- **MCP server** (`launchdot mcp`, stdio transport) for coding agents.

| MCP tool / CLI command | Effect |
|---|---|
| `list_projects` / `launchdot projects` | projects with targets |
| `list_devices` / `launchdot devices` | devices and emulators |
| `list_sessions` / `launchdot sessions` | sessions with status |
| `run` / `launchdot run [project] [--target] [--device]` | starts a session; defaults to last used |
| `hot_reload` / `launchdot reload [session]` | hot reload; returns duration or compile errors |
| `hot_restart` / `launchdot restart [session]` | hot restart |
| `stop` / `launchdot stop [session]` | stop |
| `read_log` / `launchdot log [session] [--lines N] [--since N]` | log tail; every response carries a line cursor (total lines appended so far), and `--since N` returns only lines after that cursor |
| `screenshot` / `launchdot screenshot [device]` | screenshot path (MCP also returns the image) |
| `open_deep_link` / `launchdot link <url> [device]` | opens a deep link |
| `boot_device` / `launchdot boot <device>` | boots emulator/simulator |

`session` defaults to the active session. Commands resolve the project from the current directory when it is inside a known project root.

## 9. Environment and errors

- **Environment capture:** apps launched from Finder do not inherit the shell `PATH`. On launch and on demand, Launchdot runs `$SHELL -ilc env` with a 10 s timeout and uses that environment for every spawned process. Fallback: `/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`, `~/fvm/default/bin` appended to the system `PATH`.
- **Diagnostics** panel checks `flutter`, `fvm`, `adb`, `emulator`, `avdmanager`, `xcrun`, `bundletool` and reports what is missing and which features it disables.
- Build failure: session goes red, pill shows the first error line, log one click away.
- Device disconnected: session moves to `stopped` with reason, stays in the list until dismissed.
- Daemon crash: restarted with exponential backoff (1 s, doubling, capped at 30 s; the delay resets after 60 s of healthy uptime). After 5 consecutive failures it gives up and Devices shows the failure; sessions already running keep their own process.
- Unresponsive stop: SIGTERM, SIGKILL after 5 s.
- Quit with active sessions: asks "stop sessions" or "keep running". "Keep running" applies to Flutter sessions only: `flutter run` and the app outlive Launchdot without hot reload or logs, and appear as stray processes on next launch. Command sessions (§4.4) always stop on quit, because their pseudo-terminal belongs to Launchdot and the CLI blocks once it closes. Flutter daemons are shut down on quit, waiting at most 3 s.

## 10. Distribution and updates

- Developer ID signed, notarized DMG attached to GitHub Releases.
- Homebrew cask in a tap `Samuelbrandani/homebrew-launchdot`.
- In-app updates with Sparkle (appcast in GitHub Pages), stable and beta channels.
- Release pipeline on GitHub Actions: build, test, sign, notarize, DMG, appcast, cask bump, on tag `v*`.

## 11. Performance

Launchdot is always on screen and always running, next to the heaviest processes on a developer's Mac (IDE-less, but still Flutter tooling, emulators and simulators). Its own cost must be negligible, and it must never slow down the tools it drives.

### 11.1 Budgets

| Metric | Budget | Measured with |
|---|---|---|
| Launch to dot visible | < 300 ms (cold), < 150 ms (warm) | `os_signpost` + Instruments App Launch |
| Idle CPU (no sessions, panel closed) | 0.0% average, no periodic wakeups from Launchdot code | Activity Monitor, `powermetrics --samplers tasks` |
| Idle memory (Launchdot process only) | < 60 MB resident | Instruments Allocations, `footprint` |
| Idle energy impact | "Low" / ≤ 0.5 in Activity Monitor | Power Profiler (Energy Log on older Xcode) |
| CPU with 2 running sessions, panel closed | < 1% average | `powermetrics` |
| Hover → pill fully expanded | ≤ 1 frame to respond, ≤ 150 ms animation, no dropped frames at 120 Hz | Instruments Animation Hitches |
| Click → reload request written to `flutter run` stdin | < 5 ms | `os_signpost` interval |
| Log ingestion | ≥ 50,000 lines/s per session without blocking the child process | XCTest `measure` + fake provider |
| Memory per session (Launchdot side) | < 2 MB (ring buffer + metadata) | Allocations |
| Panel open with 10 sessions, 200 devices/processes listed | first frame < 100 ms | Time Profiler |

Budgets are checked in CI (§12) and regressions above 20% fail the build.

### 11.2 Where the cost actually is

Launchdot's own process is small; the real weight is in what it launches. Approximate figures for a typical Flutter setup, used for planning and for the warnings in §11.8:

| Process | Resident memory | CPU pattern |
|---|---|---|
| `flutter daemon` (Dart VM + flutter_tools) | 150–300 MB | spike on start (1–3 s), then periodic device polling |
| `flutter run --machine`, per session | 300–800 MB (tool) + build tooling (Gradle daemon 1–2 GB, Xcode build) | heavy during build, idle while running, spikes on reload |
| Android emulator (`qemu-system-*`) | 2–4 GB | constant, even idle |
| iOS simulator | 1–2 GB | low when idle |
| `$SHELL -ilc env` (environment capture) | transient | 0.3–3 s with nvm/rvm/pyenv in the rc files |

Design consequences: start daemons lazily and stop them when unused, never poll devices without a reason, never re-run the login shell on the hot path, and make the expensive processes visible (memory per session and per emulator) so the user can act.

### 11.3 The always-on panel

- **Window size follows state.** The collapsed panel is exactly the visible half dot plus a small hit margin, never a tall transparent strip. Large transparent windows cost compositor work and steal clicks from apps below. On hover the frame is set once to the pill size (no animated `setFrame`), and the content animates inside it.
- **No continuous animation at rest.** The idle dot is a static layer: zero redraws per second. The halo pulse and the waxing crescent run only while a session is building or reloading, and only while the dot is on a visible display.
- **Animations run in Core Animation, not in SwiftUI timelines.** Phase changes, halo pulse and crescent fill are `CABasicAnimation`s on layers, so frames are produced by the render server without waking the app. No `TimelineView`, no `Timer`-driven redraws.
- **Hover via tracking area.** One `NSTrackingArea` on the panel content, no polling of `NSEvent.mouseLocation`. Global mouse monitors exist only in two cases: the "Display with the mouse" placement mode (pointer dwell, §3.1), and while the full panel is open (a click outside dismisses it). Both are removed as soon as the mode changes or the panel closes.
- **Display and Space changes are event-driven** (`NSApplication.didChangeScreenParametersNotification`, `NSWorkspace.activeSpaceDidChangeNotification`), never polled.
- **Panel views are built lazily.** The full panel's view hierarchy is created on first open and torn down 60 s after it closes; the pill is the only view kept alive.
- **Lists are virtualized.** Sessions, devices, processes and log lines use lazy containers with stable identities, so an update re-renders the changed row only.

### 11.4 State and observation

- `Core` uses the Observation framework (`@Observable`) with fine-grained properties. Status, progress, log and process data live in separate observable objects so a log line never invalidates the pill, and a status change never re-diffs a log view.
- UI updates are coalesced on the main actor at most every 16 ms (one frame); bursts of events (a build emitting hundreds of progress messages) collapse into one update.
- All parsing, file I/O and process work runs off the main actor (`Task.detached` with `.utility` QoS, or dedicated actors per session). The main actor only applies already-computed state.

### 11.5 Process I/O and logs

The log pipeline is the most likely place to hurt both Launchdot and the app being run.

- **Always drain the child's pipes.** A pipe buffer is 16–64 KB; if Launchdot stops reading, `flutter run` blocks on write, which looks like a frozen app or a hung hot reload. Each session reads stdout/stderr on its own `DispatchIO` channel with no dependency on the UI.
- **Batch, then fan out.** Bytes are split into lines and handed out in batches (every 50 ms or 1,000 lines, whichever first) to three consumers: the JSON event parser, the log file writer and the in-memory ring buffer.
- **Parse only what is protocol.** Only lines starting with `[{` are decoded as `--machine` JSON, and only the event types Launchdot uses are fully decoded; other events are matched by their `event` key and dropped. Decoding uses a reused `JSONDecoder` per session actor.
- **Log file writes are buffered** (64 KB buffer, flushed on batch end and on exit) through a single `FileHandle` per session. No per-line `write` syscalls.
- **Memory is bounded.** The in-memory log per session is a ring buffer of the last 5,000 lines (≈1–2 MB); the panel shows the last 500. Full history stays on disk only.
- **The log view updates only while visible**, at most 10 times per second, appending to a text storage instead of rebuilding it. Search runs over the ring buffer off the main actor.
- **Log rotation:** a session log is rotated at 50 MB; pruning of old logs (§5) runs once a day at `.background` QoS.

### 11.6 Flutter daemon and device discovery

- **Lazy start.** No `flutter daemon` runs at launch. It starts when the panel opens, a run starts, or the CLI/MCP asks for devices. The last known device list is cached on disk and shown immediately while the daemon starts.
- **Discovery only when someone is looking.** `device.enable` is sent while the panel is open, a run picker is shown, or a CLI/MCP call needs devices; `device.disable` otherwise. With the panel closed and sessions running, Launchdot relies on each session's own `flutter run` to report a disconnected device.
- **One daemon per Flutter SDK, shut down when idle.** A daemon with no client interest for 5 minutes is stopped. With fvm, projects pinned to the same SDK version share one daemon.
- **Warm path for Run.** When the user hovers the ▶ button with a known last selection, the daemon (if stopped) and the environment cache are warmed up, hiding most of the daemon start cost behind the user's click.
- **iOS and Android lists outside Flutter** (§6 device actions) come from `xcrun simctl list -j` and `adb devices -l`, called on demand when the Devices section opens, then refreshed only on daemon events or explicit refresh. `adb` is used through one long-lived `adb` server, never by repeatedly starting it.

### 11.7 Process scanning, project discovery and environment

- **Process table via libproc, not `ps`.** The Processes section (§7) uses `proc_listallpids`, `proc_pidpath`, `proc_pidinfo` (`PROC_PIDTASKINFO` for memory/CPU) and `sysctl(KERN_PROCARGS2)` for command lines. Spawning `ps`/`lsof` costs 10–40 ms and a process each time; libproc costs well under 5 ms for a full scan.
- **Ports on demand only.** Listening ports come from `proc_pidfdinfo` socket info only for the processes shown, and only when the Processes section is visible. "Free port" resolves a single port at click time.
- **Refresh only while visible** (3 s interval, §7), stopped when the panel closes. No background scanning.
- **Project discovery is incremental.** The first scan runs at `.utility` QoS, depth-limited, skipping heavy folders (§4.6), not following symlinks, and the result is cached on disk. Later changes come from FSEvents with 2 s latency and are applied as diffs; a full rescan only on demand.
- **Environment capture never blocks.** The login-shell environment is cached on disk with the modification times of the shell rc files (`.zshrc`, `.zprofile`, `.zshenv`, `.bash_profile`, `.profile`). At launch the cache is used immediately; the capture reruns in the background only when an rc file changed or the user asks. A run never waits for it unless no cache exists yet.

### 11.8 Keeping the user's machine fast

Launchdot cannot make Flutter builds faster, but it can avoid making things worse and show where the memory goes.

- Each session row and each emulator shows resident memory (from libproc, refreshed with the panel), and the Processes section totals Flutter-related memory.
- A warning appears when total memory of Flutter tooling + emulators exceeds a configurable threshold (default 50% of physical memory), suggesting what to stop.
- Starting a second Android emulator while one is running asks for confirmation.
- Launchdot never keeps a Gradle daemon, `adb` server or simulator alive on its own; it only stops what it started or what the user asks to stop.
- App Nap: Launchdot opts out (`ProcessInfo.beginActivity` with `.userInitiated` minus `.idleSystemSleepDisabled`) only while a session is building or running, so its pipes keep draining; with no sessions it lets the system nap it.

### 11.9 Control surface

- The Unix socket server (§8) is idle-free: one listening socket, no polling. Requests are handled on a background actor.
- `hot_reload` / `read_log` from MCP read from the same ring buffer and event stream as the UI; no extra process work. `read_log` returns at most 2,000 lines per call.
- Screenshots and screen recordings are written by `simctl`/`adb` directly to disk; Launchdot never holds image data in memory except the thumbnail it shows.

### 11.10 Measuring

- `os_signpost` intervals around: launch to dot visible, hover to pill, click to reload request, reload request to `app.restart` response, log batch processing, process scan, project scan, environment capture.
- `Tools/profile.sh` records with the built-in `xctrace` templates (Time Profiler, Allocations, Animation Hitches, Power Profiler, falling back to Energy Log on older Xcode) by name, so measurements are repeatable without committing binary `.tracetemplate` files.
- XCTest performance tests (`measure`) with the fake provider: log ingestion throughput, JSON event parsing, ring buffer, process table scan, project scan over a generated tree of 10,000 folders.
- An idle soak test in CI: launch the app with no sessions for 10 minutes and assert zero wakeups attributed to Launchdot timers and stable memory. Counters are read through a telemetry snapshot the app writes when it receives `SIGUSR1` (kernel wakeups and `phys_footprint` of its own task, plus signpost counts), not over the control socket, so measuring does not exercise the code under test.

## 12. Testing

- XCTest for `Core`, `Config`, `FlutterProvider` and `CommandProvider` parsing, fed with recorded real `flutter daemon` / `flutter run --machine` transcripts and `simctl`/`adb` outputs stored as fixtures.
- Process supervision tested against a fake provider binary that emits scripted events.
- CLI and MCP tested end to end against the app running with fake providers.
- `DotUI` validated manually; no UI test automation.
- CI: `xcodebuild test` on every PR, plus the performance tests and idle soak test of §11.10 against the budgets of §11.1.

## 13. Repository layout

```
launchdot/
  project.yml                 XcodeGen spec
  Sources/
    App/                      entry point, NSPanel, menu bar item
    DotUI/
    Core/
    Providers/Flutter/
    Providers/Command/
    Config/
    System/
    Control/                  socket server, MCP server, CLI target
  Tests/
    Fixtures/
  docs/specs/
  .github/workflows/
  LICENSE
  README.md
```
