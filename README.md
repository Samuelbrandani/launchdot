# Launchdot

Run your app without opening an IDE.

Launchdot is a dot pinned to the edge of your Mac screen that manages your project's runs, emulators and processes: pick a device, press play, hot reload. Built for developers who live in the terminal and coding agents, and only keep an IDE open for the play button.

- Flutter first: `flutter run --machine`, flavors, fvm, web, multiple sessions in parallel.
- Any stack through a configurable command provider.
- Emulator and simulator management, device actions, stray process cleanup.
- CLI and MCP server so coding agents can run, reload and read logs.

Status: in development. See [the design spec](docs/specs/2026-12-01-launchdot-design.md) and [the roadmap](docs/superpowers/plans/2026-12-01-roadmap.md).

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
