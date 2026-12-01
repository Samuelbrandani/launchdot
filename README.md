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
