# Launchdot

<p align="center"><img src="docs/assets/readme-hero.png" alt="The four moon phases of Launchdot and the half moon on the edge of the screen" width="100%"></p>

Run your app without opening an IDE.

Launchdot is a dot pinned to the edge of your Mac screen that manages your project's runs, emulators and processes: pick a device, press play, hot reload. Built for developers who live in the terminal and coding agents, and only keep an IDE open for the play button.

- Flutter first: `flutter run --machine`, flavors, fvm, web, multiple sessions in parallel.
- Any stack through a configurable command provider.
- Emulator and simulator management, device actions, stray process cleanup.
- CLI and MCP server so coding agents can run, reload and read logs.

Status: in development. See [the design spec](docs/specs/2026-12-01-launchdot-design.md) and [the roadmap](docs/superpowers/plans/2026-12-01-roadmap.md).

## Identity

The dot cut by the screen edge is a half moon: the screen edge is the terminator. The boards live in [`Design/identity/`](Design/identity/): `Main.html` (brand sheet), `Mark.html` (mark, app icon, small sizes), `Product.html` (the dot in use).

| State | Phase | Drawing |
|---|---|---|
| Idle | New moon | `#141722` disc, `#3A3F4D` rim |
| Building | Waxing crescent | `#F2B544` crescent that fills with build progress |
| Running | Full moon | `#ECEAE4` disc, two `#CFC9BC` craters |
| Failed | Blood moon | `#B8322F` disc, `#E5484D` rim, one `#8E2523` crater |

| Token | Value |
|---|---|
| Night | `#08090D` |
| Moonlight | `#ECEAE4` |
| Wax | `#F2B544` |
| Eclipse | `#B8322F` |
| Muted text | `#8B8E98` |
| Pill / panel surface | `#161A1F` at 96% / 97%, border `#2E343C` |

Type: Space Grotesk (display, wordmark `launchdot` in 500), Inter (interface), JetBrains Mono (logs, metrics). Tokens live in `Sources/LaunchdotUI/Theme/`; the dot and panel views contain no color, size or font literals (`IdentityLintTests`).

Motion: Core Animation and SwiftUI springs from typed tokens (`Theme/Motion.swift`). Nothing moves at rest: the only repeating animation is the halo breath (4 s) while a build runs on a visible display. With Reduce Motion on, everything becomes a crossfade or an instant change.

Assets: `scripts/render-assets.sh` renders the app icon (`Design/AppIcon.svg`, `Design/AppIcon-small.svg` for 64 px and below), the DMG background and this README's hero.

## Development

Requirements: macOS 14+, Xcode 16+ (Swift 5.10+).

```bash
swift build
swift test
```

App target (needs XcodeGen):

```bash
brew install xcodegen
xcodegen generate
xcodebuild -scheme Launchdot -destination 'platform=macOS' build
```

## License

MIT

## Third-party notices

Launchdot bundles these fonts, each under the [SIL Open Font License 1.1](https://openfontlicense.org). The full license texts ship inside the app (`Contents/Resources/OFL-*.txt`) and live in `Sources/App/Resources/Fonts/`.

| Font | Version | Source | Copyright |
|---|---|---|---|
| Space Grotesk | 2.0.0 | https://github.com/floriankarsten/space-grotesk | Copyright 2020 The Space Grotesk Project Authors |
| Inter | 4.1 | https://github.com/rsms/inter | Copyright (c) 2016 The Inter Project Authors |
| JetBrains Mono | 2.304 | https://github.com/JetBrains/JetBrainsMono | Copyright 2020 The JetBrains Mono Project Authors |

Checksums of the bundled files: `Tools/fonts.sha256`.

## Command line and agents

Install the CLI from Settings › General › Command line (links `~/.local/bin/launchdot`).

```bash
launchdot projects
launchdot devices
launchdot run --target dev --device "iPhone 17"
launchdot reload
launchdot log --lines 100
launchdot screenshot
launchdot link myapp://orders/42
launchdot boot Pixel_8_API_34
```

`session` defaults to the active session, and the project is resolved from the current directory. The app is started in the background when it is not running.

MCP server for coding agents:

```bash
claude mcp add launchdot -- launchdot mcp
```

Tools: `list_projects`, `list_devices`, `list_sessions`, `run`, `hot_reload`, `hot_restart`, `stop`, `read_log`, `screenshot`, `open_deep_link`, `boot_device`.

## Performance

Budgets live in [`Tools/perf-budgets.json`](Tools/perf-budgets.json) and are enforced with a 20% tolerance. Shared CI runners are slower than a developer Mac, so the CI performance job sets `LAUNCHDOT_PERF_RUNNER_FACTOR` (2 for the benchmarks, 3 for the cold launch measured in the idle soak). It widens only speed and throughput limits; memory, wakeup and background-work budgets stay strict, and local release runs ignore it.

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

## Install

```bash
brew install --cask samuelbrandani/launchdot/launchdot
```

Or download the latest DMG from the [releases page](https://github.com/Samuelbrandani/launchdot/releases/latest). Launchdot updates itself (Settings > Updates, with Stable and Beta channels). Release process: [docs/releasing.md](docs/releasing.md).
