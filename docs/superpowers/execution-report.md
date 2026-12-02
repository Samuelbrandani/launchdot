# Execution report

All 13 plans were run in the order `execute.md` gives: 01, 02, 03, 04, 09, 05, 07, 06, 10, 08, 13, 11, 12. Each plan had its own branch and PR. Every task was done test-first, then went through a spec review and a quality review, then build and test verification. Each plan ended with a whole-plan review. Every PR passed CI before it was squash-merged into `main`, and its branch was deleted after the merge.

No plan is blocked. The release pipeline is built and dry-run tested. Publishing a real release needs the owner-only items listed under [Owner actions](#owner-actions).

## Final state of `main`

At `7ef30ce`:

- `swift build`: succeeds.
- `swift test`: 1206 tests, 0 failures (LaunchdotUITests 193, LaunchdotCoreTests 1013). The 10 release-only performance tests are skipped in a debug run and run in the `perf` CI job.
- `xcodegen generate && xcodebuild -scheme Launchdot -destination 'platform=macOS' build`: BUILD SUCCEEDED.
- `scripts/tests/run-all.sh`: every shell script test passes.
- `scripts/release.sh --dry-run`: builds an unsigned DMG and verifies it. The `Release dry run` check passed on PR #13.

## Plans

| Plan | PR | Merge | Status | Tests after merge |
| --- | --- | --- | --- | --- |
| 01 Core run engine | [#1](https://github.com/Samuelbrandani/launchdot/pull/1) | `4dacda9` | done | 53 |
| 02 Environment and configuration | [#2](https://github.com/Samuelbrandani/launchdot/pull/2) | `7e25698` | done | 174 |
| 03 Flutter daemon and devices | [#3](https://github.com/Samuelbrandani/launchdot/pull/3) | `214cb57` | done | 256 |
| 04 App shell and the dot | [#4](https://github.com/Samuelbrandani/launchdot/pull/4) | `695efd1` | done | 374 |
| 09 Command provider | [#5](https://github.com/Samuelbrandani/launchdot/pull/5) | `3e6b8be` | done | 463 |
| 05 Sessions UI, logs, notifications | [#6](https://github.com/Samuelbrandani/launchdot/pull/6) | `c707268` | done | 563 |
| 07 Processes | [#7](https://github.com/Samuelbrandani/launchdot/pull/7) | `c314df7` | done | 645 |
| 06 Device actions | [#8](https://github.com/Samuelbrandani/launchdot/pull/8) | `72f24c9` | done | 872 |
| 10 Shortcuts, menu bar, settings | [#9](https://github.com/Samuelbrandani/launchdot/pull/9) | `d054e7f` | done | 942 |
| 08 Control surface | [#10](https://github.com/Samuelbrandani/launchdot/pull/10) | `2ba101c` | done | 1096 |
| 13 App wiring | [#11](https://github.com/Samuelbrandani/launchdot/pull/11) | `ffaabf7` | done | 1141 |
| 11 Performance | [#12](https://github.com/Samuelbrandani/launchdot/pull/12) | `3d0ca8e` | done | 1201 |
| 12 Distribution | [#13](https://github.com/Samuelbrandani/launchdot/pull/13) | `7ef30ce` | done (code); release needs owner actions | 1206 |

Every PR body lists that plan's deviations task by task, plus an unchecked owner checklist of the manual and visual checks.

## Deviations that matter

Where a plan and the spec disagreed, the spec was followed. The deviations that change behaviour or process:

- **Kill delay.** `ChildProcess` waits 5 s between SIGTERM and SIGKILL everywhere, as spec §9 says. Some plans said 2 s.
- **Process-reaping tests.** A check that a killed process is gone now polls with `eventually` instead of a single `kill(pid, 0)`. The single check was flaky on CI (PR #5).
- **Plan 01.** The unrequested public `RunStatus.isTerminal` was removed. Plan 05 adds `RunStatus.isLive`.
- **Plan 02.** Four findings were still open after three whole-plan review rounds, and all four were fixed:
  - `kill` refuses pid 0.
  - A shell that starts after the capture timeout is killed.
  - Nested scan roots are rescanned when an ancestor is rescanned.
  - A folder with a broken config counts as a known project.
- **Plan 10 before 08.** `CLIInstaller` and `CLIInstallSection` landed with Plan 10, so Plan 08 skipped those two tasks instead of committing them a second time.
- **Plan 08 CI.** The universal `swift build --arch arm64 --arch x86_64` inside the "Embed launchdot CLI" phase picked up Xcode's environment and failed on the runner with duplicate outputs. The CLI is now built once per architecture under `env -i` and the two slices are joined with `lipo`.
- **Plan 13.**
  - Spec §4.5 requires a `name` on every `projects:` entry. The plan's test with unnamed entries became a test of same-named entries told apart by `cwd`.
  - A test expected two sessions after "run last". `SessionStore` replaces the session for the same project, target and device, so the test now asserts one replacement session with a new id.
- **Plan 11 CI.**
  - All CI jobs use `macos-latest`. Jobs on `macos-15` sat queued without a runner.
  - Shared runners are 2–3× slower than a developer Mac. `LAUNCHDOT_PERF_RUNNER_FACTOR` widens only the speed and throughput limits in CI: 2 for the benchmarks, 3 for the launch time measured in the soak. Memory, idle CPU, wakeup and background-work budgets stay strict, and local runs ignore the factor. The budgets file is unchanged.
  - CI launches the app once before the idle soak, because the first launch of a new binary on a fresh VM pays one-time dyld and XProtect costs.
- **Plan 12.**
  - `SparkleUpdateController` starts the updater only when `SUPublicEDKey` is set. With an empty key, Sparkle would show an error alert on every launch.
  - `scripts/release.sh --dry-run` logs a warning for the empty key and carries on. A real release still fails without it.
  - No tags, releases, secrets, `gh-pages` branch or tap repository were created.

## Process notes

- While a plan's PR waited for CI, the next plan started on a branch stacked on it. After the squash merge, that branch was rebased onto `main` with `git rebase --onto`.
- macOS runners sometimes dropped jobs: they were cancelled after 15 minutes in the queue without running a step (PRs #2, #10, #12). Re-running the cancelled jobs fixed it each time.
- No simctl, adb or avdmanager command that creates, deletes, erases or changes a device was run on the build machine. Device actions are covered by fakes and listed as owner checks.

## Owner checks

Each PR body has an unchecked list of manual checks that need a person, real devices or the GUI. Totals per PR: #1 5, #2 3, #3 3, #4 33, #5 9, #6 23, #7 13, #8 34, #9 34, #10 14, #11 14, #12 12, #13 29. The most important ones:

- The dot, panel, pill, menu bar moon glyph and Settings tabs look right in light and dark mode.
- A real `flutter run` on an iOS simulator and an Android emulator: hot reload, hot restart and the logs work.
- Vite and Expo projects run through the command provider, and their device picker lists that project's own devices.
- Global shortcuts fire through Carbon with no Accessibility prompt.
- `launchdot projects | run | log | stop` against a real project. An MCP client connected to `launchdot mcp` starts the app on its first tool call.
- On quit, choosing "Keep running" keeps only the Flutter sessions.
- `Tools/idle-soak.sh` against a release build, and `Tools/profile.sh` with Instruments.

## Owner actions

These steps need credentials or accounts only the owner has. The names below are the ones `.github/workflows/release.yml` reads. `docs/releasing.md` has the same steps in more detail.

1. **Sparkle EdDSA keys.** Generating the private key is the owner's decision. If the key is lost, installed copies can no longer receive updates.
   ```sh
   xcodegen generate
   xcodebuild -resolvePackageDependencies -project Launchdot.xcodeproj -scheme Launchdot -clonedSourcePackagesDirPath build/SourcePackages
   build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
   PUBLIC_KEY="$(build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -p)"
   sed -i '' "s|SPARKLE_PUBLIC_ED_KEY: \"\"|SPARKLE_PUBLIC_ED_KEY: \"$PUBLIC_KEY\"|" project.yml
   git commit -am "fix(release): set the Sparkle public EdDSA key"
   KEY_FILE="$(mktemp)"
   build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x "$KEY_FILE"
   gh secret set SPARKLE_ED_PRIVATE_KEY --repo Samuelbrandani/launchdot < "$KEY_FILE"
   rm -P "$KEY_FILE"
   ```
   Keep a copy of the private key in a password manager. Then open Settings > Updates and check that "Check for Updates…" is enabled.
2. **Developer ID certificate.** Create a "Developer ID Application" certificate at developer.apple.com and install it. Export the certificate and its private key from Keychain Access as `cert.p12`, then:
   ```sh
   base64 -i cert.p12 | gh secret set DEVELOPER_ID_CERT_P12 --repo Samuelbrandani/launchdot
   gh secret set DEVELOPER_ID_CERT_PASSWORD --repo Samuelbrandani/launchdot
   gh variable set DEVELOPER_ID_IDENTITY --repo Samuelbrandani/launchdot --body "Developer ID Application: <Name> (<TEAMID>)"
   gh variable set APPLE_TEAM_ID --repo Samuelbrandani/launchdot --body <TEAMID>
   ```
3. **Notarization.** In App Store Connect > Users and Access > Integrations, create an API key with the Developer role, then:
   ```sh
   gh secret set ASC_API_KEY_P8 --repo Samuelbrandani/launchdot < AuthKey_XXXX.p8
   gh secret set ASC_API_KEY_ID --repo Samuelbrandani/launchdot --body <KEY_ID>
   gh secret set ASC_API_ISSUER_ID --repo Samuelbrandani/launchdot --body <ISSUER_ID>
   ```
   For local releases, also run `xcrun notarytool store-credentials launchdot-notary --key AuthKey_XXXX.p8 --key-id <KEY_ID> --issuer <ISSUER_ID>`.
4. **GitHub Pages for the appcast.** Create an orphan `gh-pages` branch with `.nojekyll`, then turn on Pages from it:
   ```sh
   gh api -X POST repos/Samuelbrandani/launchdot/pages -f 'source[branch]=gh-pages' -f 'source[path]=/'
   ```
   The app's `SUFeedURL` is `https://samuelbrandani.github.io/launchdot/appcast.xml`.
5. **Homebrew tap.**
   ```sh
   gh repo create Samuelbrandani/homebrew-launchdot --public --description "Homebrew tap for Launchdot"
   ```
   Add a README and an empty `Casks/` folder to the new repo. Then create a fine-grained PAT with Contents read and write access to that repository only, and store it:
   ```sh
   gh secret set HOMEBREW_TAP_TOKEN --repo Samuelbrandani/launchdot
   ```
6. **Beta rehearsal.** Once items 1–5 are done, push a `v0.1.0-beta.1` tag and follow `docs/releasing.md`, "Cutting a release".
