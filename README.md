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

## License

MIT
