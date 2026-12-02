<p align="center">
  <img src="Design/readme-hero.svg" alt="launchdot. Run your app without opening an IDE. The four moon phases of the dot (idle, building, running, failed) and a half moon rising from the edge of the screen." width="100%">
</p>

<p align="center">
  <a href="https://github.com/Samuelbrandani/launchdot/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/Samuelbrandani/launchdot/ci.yml?branch=main&style=flat-square&label=CI&labelColor=161A1F&color=ECEAE4" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-ECEAE4?style=flat-square&labelColor=161A1F" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-6-F2B544?style=flat-square&labelColor=161A1F" alt="Swift 6">
  <a href="https://github.com/Samuelbrandani/launchdot/releases/latest"><img src="https://img.shields.io/github/v/release/Samuelbrandani/launchdot?include_prereleases&style=flat-square&label=release&labelColor=161A1F&color=F2B544" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-8B8E98?style=flat-square&labelColor=161A1F" alt="MIT license"></a>
</p>

<p align="center">
  <b>A dot on the edge of your Mac screen that runs your app.</b><br>
  Pick a device, press play, hot reload. No IDE open just for the play button.
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#the-dot">The dot</a> ·
  <a href="#command-line-and-agents">CLI and MCP</a> ·
  <a href="#identity">Identity</a> ·
  <a href="#development">Development</a>
</p>

---

Launchdot manages your project's runs, emulators and processes from a dot pinned to the screen edge. It is built for developers who live in the terminal or work with coding agents.

| | |
|---|---|
| **Flutter first** | `flutter run --machine`, flavors, fvm, web, several sessions side by side. |
| **Any stack** | Vite, Expo and anything else through a configurable command provider. |
| **Devices** | Boot emulators and simulators, take screenshots, open deep links, clean up stray processes. |
| **Agents** | A CLI and an MCP server, so coding agents can run, reload and read logs. |
| **Light** | Nothing runs while idle: no timers, no animation at rest, strict CPU and memory budgets. |

> **Status:** in development. See [the design spec](docs/specs/2026-12-01-launchdot-design.md) and [the roadmap](docs/superpowers/plans/2026-12-01-roadmap.md).

## Install

```bash
brew install --cask samuelbrandani/launchdot/launchdot
```

Or download the latest DMG from the [releases page](https://github.com/Samuelbrandani/launchdot/releases/latest). Launchdot updates itself through Settings › Updates, which has a Stable and a Beta channel. The release process is in [docs/releasing.md](docs/releasing.md).

## The dot

The screen edge cuts the dot in half, so it is drawn as a half moon, with the edge as the terminator. Its phase shows what your app is doing:

| Phase | State | Meaning |
|---|---|---|
| New moon | **Idle** | Nothing running. |
| Waxing crescent | **Building** | The crescent fills in Wax as the build progresses, and a halo breathes. |
| Full moon | **Running** | The app is up. Hot reload with one click. |
| Blood moon | **Failed** | The build or the run failed. Open the panel for the log. |

Hover over the dot to open the pill, which has the device picker and play. Click it to open the panel, which shows sessions, logs and device actions.

## Command line and agents

Install the CLI from Settings › General › Command line. This links `~/.local/bin/launchdot`.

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

Commands act on the active session unless you pass `session`, and the project comes from the current directory. If the app is not running, the CLI starts it in the background.

MCP server for coding agents:

```bash
claude mcp add launchdot -- launchdot mcp
```

Tools: `list_projects`, `list_devices`, `list_sessions`, `run`, `hot_reload`, `hot_restart`, `stop`, `read_log`, `screenshot`, `open_deep_link`, `boot_device`.

## Identity

<p align="center">
  <img src="Design/readme-palette.svg" alt="Palette: Night #08090D, Moonlight #ECEAE4, Wax #F2B544, Eclipse #B8322F" width="100%">
</p>

The identity boards are in [`Design/identity/`](Design/identity/):

- `Main.html`: the brand sheet.
- `Mark.html`: the mark, the app icon and the small sizes.
- `Product.html`: the dot in use.

<details>
<summary><b>Phases, tokens, type and motion</b></summary>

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

**Type.**
- Space Grotesk is the display face. The wordmark `launchdot` is set in weight 500.
- Inter is used for the interface.
- JetBrains Mono is used for logs and metrics.

The tokens are in `Sources/LaunchdotUI/Theme/`. The dot and panel views contain no color, size or font literals, which `IdentityLintTests` checks.

**Motion.** Animations use Core Animation and SwiftUI springs built from typed tokens in `Theme/Motion.swift`. Nothing moves at rest. The only repeating animation is the 4 s halo breath, and it runs only while a build is running on a visible display. With Reduce Motion on, every animation becomes a crossfade or an instant change.

**Assets.** `scripts/render-assets.sh` renders these files:
- the app icon, from `Design/AppIcon.svg`, and from `Design/AppIcon-small.svg` at 64 px and below;
- the DMG background;
- a static PNG of the README hero (`docs/assets/readme-hero.png`).

The hero SVG animates in the browser: the crescent waxes, and the halo and stars breathe. The text in the hero and palette SVGs is converted to outlines from the bundled fonts, so it renders the same everywhere.

</details>

## Performance

Budgets live in [`Tools/perf-budgets.json`](Tools/perf-budgets.json) and are enforced with a 20% tolerance.

Shared CI runners are slower than a developer Mac, so the CI performance job sets `LAUNCHDOT_PERF_RUNNER_FACTOR`: 2 for the benchmarks and 3 for the cold launch measured in the idle soak. The factor widens only the speed and throughput limits. Memory, wakeup and background-work budgets stay strict, and local release runs ignore the factor.

<details>
<summary><b>Commands, signposts and coverage</b></summary>

```bash
swift test -c release -Xswiftc -enable-testing --filter PerformanceTests
Tools/idle-soak.sh build/derived/Build/Products/Release/Launchdot.app 120 30
LAUNCHDOT_IDLE_REPORT=build/idle-soak/idle-soak-report.json swift test -c release -Xswiftc -enable-testing --filter IdleSoakReportTests
Tools/profile.sh all build/derived/Build/Products/Release/Launchdot.app 30s
```

Signposts use subsystem `com.samuelbrandani.launchdot` and category `Performance`: `launch`, `hoverToPill`, `reloadRequest`, `reloadRoundTrip`, `logBatch`, `processScan`, `projectScan`, `environmentCapture`. Watch them live with `log stream --signpost --predicate 'subsystem == "com.samuelbrandani.launchdot"'`.

| Budget (spec 11.1) | Checked by |
|---|---|
| Launch to dot visible | idle soak (`launch` signpost) |
| Idle CPU, wakeups, memory | idle soak (`ps` + `SIGUSR1` telemetry) |
| Click to reload request | `ReloadLatencyPerformanceTests` |
| Log ingestion, per session | `LogIngestionPerformanceTests` |
| Process scan, project scan | `ProcessScanPerformanceTests`, `ProjectScanPerformanceTests`, Plan 07's `ProcessScannerPerformanceTests` (`LAUNCHDOT_SCAN_BUDGET_MS`, default 5) |
| Hover to pill, CPU with 2 sessions, panel first frame | by hand with `Tools/profile.sh` (Animation Hitches, Time Profiler) before a release |

</details>

## Development

Requires macOS 14 or later and Xcode 16 or later (Swift 5.10 or later).

```bash
swift build
swift test
```

The app target needs XcodeGen:

```bash
brew install xcodegen
xcodegen generate
xcodebuild -scheme Launchdot -destination 'platform=macOS' build
```

## License

MIT. See [LICENSE](LICENSE).

### Third-party notices

Launchdot bundles these fonts, each under the [SIL Open Font License 1.1](https://openfontlicense.org). The full license texts ship inside the app (`Contents/Resources/OFL-*.txt`) and are also in `Sources/App/Resources/Fonts/`.

| Font | Version | Source | Copyright |
|---|---|---|---|
| Space Grotesk | 2.0.0 | https://github.com/floriankarsten/space-grotesk | Copyright 2020 The Space Grotesk Project Authors |
| Inter | 4.1 | https://github.com/rsms/inter | Copyright (c) 2016 The Inter Project Authors |
| JetBrains Mono | 2.304 | https://github.com/JetBrains/JetBrainsMono | Copyright 2020 The JetBrains Mono Project Authors |

Checksums of the bundled files are in `Tools/fonts.sha256`.
