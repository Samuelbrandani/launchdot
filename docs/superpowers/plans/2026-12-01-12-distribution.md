# Plan 12 — Distribution and Updates Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship Launchdot as a Developer ID signed, notarized DMG on GitHub Releases, installable through a Homebrew cask, with in-app updates through Sparkle 2 (stable and beta channels), all driven by a `v*` tag on GitHub Actions, plus a CI-safe dry run that proves the DMG builds on every PR.

**Architecture:** Versions come from git tags (`scripts/version.sh`). `scripts/release.sh` archives with `xcodebuild`, exports with Developer ID, notarizes and staples the app, builds the DMG with `hdiutil` (`scripts/build-dmg.sh`), signs and notarizes the DMG, and writes `build/release/release.env`. `--dry-run` skips every step that needs secrets (unsigned build, plain DMG). One Sparkle appcast on GitHub Pages carries both channels: items of pre-release versions get `<sparkle:channel>beta</sparkle:channel>` from a small Swift finalizer run after `generate_appcast`. The app side is Sparkle behind a protocol (`UpdateControlling`), so `LaunchdotUI` and `LaunchdotCore` never import Sparkle.

**Tech Stack:** Bash 3.2-compatible scripts checked with `shellcheck`, XcodeGen, `xcodebuild`, `codesign`, `xcrun notarytool`, `xcrun stapler`, `hdiutil`, `osascript`, Sparkle 2 (SwiftPM, `generate_appcast`, `generate_keys`), `rsvg-convert` (librsvg) for the icon, GitHub Actions on `macos-latest` (matching `ci.yml`), Homebrew cask.

**Spec:** `docs/specs/2026-12-01-launchdot-design.md` §10 (distribution and updates), §3.7 (app icon), §4.5 (auto-update channel preference).

**Depends on:** Plan 04 (`project.yml`, app target in `Sources/App/`, `AppDelegate`, `AppModel`), Plan 02 (`PreferenceKey`, `PreferencesStore`), Plan 10 (`UpdateChannel` and `UpdatePreferences.channel` in `LaunchdotCore`, which Plan 10 owns; `SettingsDependencies`, `UpdatesSettingsView` and `ChromeAssembly`). Sparkle is a dependency of the app target only (`project.yml`); `Package.swift` never references it.

**Assumptions about Plan 04 (verify in Task 2, Step 1):** `project.yml` defines project `Launchdot` (so `Launchdot.xcodeproj`), an app target and scheme named `Launchdot` with product `Launchdot.app`, bundle id `com.samuelbrandani.launchdot`, `info:` generated at `Sources/App/Info.plist`, `Package.swift` consumed as a local package. If any name differs, change the constants in `scripts/lib/common.sh` (Task 1) and the `Launchdot` keys in the YAML of Task 2; nothing else hard-codes them.

**Conventions for every task:**
- No comments in Swift code. Names carry the meaning. Shell scripts have no prose comments either; behavior lives in small named functions.
- Shell stays compatible with macOS `/bin/bash` 3.2: no `mapfile`, no associative arrays, no `${var,,}`, and never expand a possibly empty array under `set -u`.
- Magic strings that cross files (channel name `beta`, app name, bundle id, repo slug) are constants in `scripts/lib/common.sh` or in Swift enums, never repeated literals in logic.
- Secrets are never written to files in the repository, never echoed, and only reach scripts through environment variables.
- Commit messages: Conventional Commits, English, no co-author lines, no generated-by lines.

---

## File structure

```
.shellcheckrc                                  shellcheck dialect and dismissed warnings
Casks/launchdot.rb                             cask template (tokens @VERSION@ and @SHA256@)
Design/AppIcon.svg                             app icon source, 1024x1024
Design/dmg-background.svg                      DMG window background source, 660x400
Design/dmg-background.png                      rendered background (committed)
Sources/App/Assets.xcassets/Contents.json      asset catalog root
Sources/App/Assets.xcassets/AppIcon.appiconset/Contents.json
Sources/App/Assets.xcassets/AppIcon.appiconset/icon_*.png     rendered icon sizes (committed)
Sources/App/Updates/SparkleDelegate.swift          channels + gentle reminders
Sources/App/Updates/SparkleUpdateController.swift  UpdateControlling over SPUStandardUpdaterController
Sources/App/AppDelegate.swift                      modified (Plan 04): owns the update controller
Sources/App/ChromeAssembly.swift                   modified (Plan 10): passes the controller to Settings
Sources/LaunchdotCore/Preferences/UpdateChannel+Sparkle.swift  sparkleChannels for Plan 10's UpdateChannel
Sources/LaunchdotUI/Updates/UpdateControlling.swift        protocol the UI talks to
Sources/LaunchdotUI/Settings/SettingsDependencies.swift    modified (Plan 10): optional `updates`
Sources/LaunchdotUI/Settings/UpdatesSettingsView.swift     modified (Plan 10): Sparkle check controls
Tests/LaunchdotCoreTests/UpdateChannelSparkleTests.swift
project.yml                                    modified: signing, hardened runtime, Info.plist, Sparkle package
scripts/lib/common.sh                          constants and helpers shared by every script
scripts/version.sh                             git tag -> MARKETING_VERSION / CURRENT_PROJECT_VERSION (commits*100 + rank) / CHANNEL
scripts/render-assets.sh                       SVG -> appiconset PNGs and DMG background
scripts/build-dmg.sh                           .app -> .dmg with hdiutil
scripts/verify-dmg.sh                          mounts a DMG and asserts its contents
scripts/notarize.sh                            notarytool submit --wait + stapler staple/validate
scripts/release.sh                             archive, export, notarize, DMG, sign, notarize, release.env
scripts/AppcastFinalizer.swift                 rewrites enclosure URLs, tags beta items
scripts/generate-appcast.sh                    generate_appcast + finalizer
scripts/render-cask.sh                         template -> concrete cask
scripts/ci/import-certificate.sh               temporary keychain + Developer ID certificate
scripts/ci/store-notary-profile.sh             notarytool keychain profile from an API key
scripts/tests/assert.sh                        tiny assertion helpers
scripts/tests/run-all.sh                       runs every *_test.sh
scripts/tests/version_test.sh
scripts/tests/dmg_test.sh
scripts/tests/notarize_test.sh
scripts/tests/release_test.sh
scripts/tests/icon_test.sh
scripts/tests/appcast_finalizer_test.sh
scripts/tests/render_cask_test.sh
scripts/tests/fixtures/appcast-input.xml
.github/workflows/release.yml                  on tag v*: the real release
.github/workflows/release-dry-run.yml          on PRs: shellcheck, script tests, unsigned DMG
docs/releasing.md                              secrets, one-time setup, how to cut a release
README.md                                      modified: install section
```

---

### Task 1: Shell scaffolding and git-tag versioning

**Files:**
- Create: `.shellcheckrc`
- Create: `scripts/lib/common.sh`
- Create: `scripts/tests/assert.sh`
- Create: `scripts/tests/run-all.sh`
- Create: `scripts/tests/version_test.sh`
- Create: `scripts/version.sh`
- Modify: `.gitignore`

- [ ] **Step 1: Create `.shellcheckrc`**

```
shell=bash
external-sources=true
disable=SC1090,SC1091,SC2034
```

- [ ] **Step 2: Create `scripts/lib/common.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

readonly APP_NAME="Launchdot"
readonly SCHEME="Launchdot"
readonly PROJECT="Launchdot.xcodeproj"
readonly BUNDLE_ID="com.samuelbrandani.launchdot"
readonly REPO_SLUG="Samuelbrandani/launchdot"
readonly BETA_CHANNEL_NAME="beta"
readonly STABLE_CHANNEL_NAME="stable"
readonly DEFAULT_NOTARY_PROFILE="launchdot-notary"

repo_root() {
  (cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
}

log() {
  printf '==> %s\n' "$*" >&2
}

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "missing command: $1"
}

require_env() {
  [[ -n "${!1:-}" ]] || fail "missing environment variable: $1"
}

version_field() {
  "$(repo_root)/scripts/version.sh" | sed -n "s/^$1=//p"
}
```

- [ ] **Step 3: Create `scripts/tests/assert.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

ASSERTIONS=0

assert_eq() {
  local expected="$1" actual="$2" label="$3"
  ASSERTIONS=$((ASSERTIONS + 1))
  if [[ "$expected" != "$actual" ]]; then
    printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$label" "$expected" "$actual" >&2
    exit 1
  fi
}

assert_file() {
  local path="$1" label="$2"
  ASSERTIONS=$((ASSERTIONS + 1))
  if [[ ! -f "$path" ]]; then
    printf 'FAIL %s\n  missing file: %s\n' "$label" "$path" >&2
    exit 1
  fi
}

assert_fails() {
  local label="$1"
  shift
  ASSERTIONS=$((ASSERTIONS + 1))
  if "$@" >/dev/null 2>&1; then
    printf 'FAIL %s\n  command unexpectedly succeeded: %s\n' "$label" "$*" >&2
    exit 1
  fi
}

finish() {
  printf 'PASS %s (%d assertions)\n' "$1" "$ASSERTIONS"
}
```

- [ ] **Step 4: Create `scripts/tests/run-all.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

for test_script in ./*_test.sh; do
  bash "$test_script"
done
```

- [ ] **Step 5: Write the failing test `scripts/tests/version_test.sh`**

`CURRENT_PROJECT_VERSION` becomes `CFBundleVersion` and the appcast `sparkle:version`, the only value Sparkle compares. A beta, an rc and a stable tag often land on the same commit (promotion without new commits), so the build number is `commits * 100 + rank` with `rank` = `N` for `beta.N` (1-49), `50 + N` for `rc.N` (1-48), `99` for stable and `0` for an untagged dev build. When several release tags point at HEAD, the tag in `GITHUB_REF_NAME` (set by Actions to the pushed tag) wins; without it the script refuses to guess, because `git describe --exact-match` would pick by name and build `v0.1.0` for a `v0.1.0-beta.1` run.

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

VERSION_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/version.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
unset GITHUB_REF_NAME

commit() {
  git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit --allow-empty -q -m "$1"
}

read_key() {
  "$VERSION_SCRIPT" | sed -n "s/^$1=//p"
}

read_key_for_ref() {
  GITHUB_REF_NAME="$1" "$VERSION_SCRIPT" | sed -n "s/^$2=//p"
}

cd "$WORK"
git init -q
commit first

assert_eq "0.0.0-dev" "$(read_key MARKETING_VERSION)" "no tag yields dev version"
assert_eq "100" "$(read_key CURRENT_PROJECT_VERSION)" "dev build number is the commit count times 100"

git tag v1.2.0
assert_eq "1.2.0" "$(read_key MARKETING_VERSION)" "exact tag is the marketing version"
assert_eq "stable" "$(read_key CHANNEL)" "plain tag is stable"
assert_eq "199" "$(read_key CURRENT_PROJECT_VERSION)" "stable build number ends in 99"

commit second
assert_eq "1.2.0-dev.1" "$(read_key MARKETING_VERSION)" "commits after a tag are dev builds"

commit third
git tag v1.3.0-beta.1
assert_eq "1.3.0-beta.1" "$(read_key MARKETING_VERSION)" "beta tag is the marketing version"
assert_eq "beta" "$(read_key CHANNEL)" "prerelease tag is beta"
assert_eq "301" "$(read_key CURRENT_PROJECT_VERSION)" "beta build number adds the beta number"
assert_eq "1.3.0-beta.1" "$(read_key_for_ref main MARKETING_VERSION)" "a branch ref name falls back to the tag at HEAD"
assert_eq "1.3.0-beta.1" "$(read_key_for_ref v9.9.9 MARKETING_VERSION)" "a ref name that is not at HEAD is ignored"

git tag v1.3.0-rc.2
assert_fails "two release tags at HEAD without a ref name are rejected" "$VERSION_SCRIPT"
assert_eq "1.3.0-beta.1" "$(read_key_for_ref v1.3.0-beta.1 MARKETING_VERSION)" "the ref name picks the beta tag"
assert_eq "301" "$(read_key_for_ref v1.3.0-beta.1 CURRENT_PROJECT_VERSION)" "beta on a shared commit keeps its rank"
assert_eq "1.3.0-rc.2" "$(read_key_for_ref v1.3.0-rc.2 MARKETING_VERSION)" "the ref name picks the rc tag"
assert_eq "352" "$(read_key_for_ref v1.3.0-rc.2 CURRENT_PROJECT_VERSION)" "rc build number is 50 plus the rc number"

git tag v1.3.0
assert_eq "1.3.0" "$(read_key_for_ref v1.3.0 MARKETING_VERSION)" "the ref name picks the stable tag"
assert_eq "stable" "$(read_key_for_ref v1.3.0 CHANNEL)" "stable tag on a shared commit is stable"
assert_eq "399" "$(read_key_for_ref v1.3.0 CURRENT_PROJECT_VERSION)" "stable outranks beta and rc on the same commit"
assert_eq "1.3.0-beta.1" "$(read_key_for_ref v1.3.0-beta.1 MARKETING_VERSION)" "a beta rerun after the stable tag stays beta"

git tag -d v1.3.0-beta.1 v1.3.0-rc.2 v1.3.0 >/dev/null
git tag v1.3.0-beta.50
assert_fails "beta number above 49 is rejected" "$VERSION_SCRIPT"

git tag -d v1.3.0-beta.50 >/dev/null
git tag v1.3.0-beta.08
assert_eq "308" "$(read_key CURRENT_PROJECT_VERSION)" "a zero-padded beta number is read as decimal"

git tag -d v1.3.0-beta.08 >/dev/null
git tag v1.4
assert_fails "malformed release tag is rejected" "$VERSION_SCRIPT"

finish version_test
```

- [ ] **Step 6: Run the test to verify it fails**

Run: `bash scripts/tests/version_test.sh`
Expected: FAIL, `scripts/tests/version_test.sh: line ...: .../scripts/version.sh: No such file or directory`.

- [ ] **Step 7: Create `scripts/version.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

readonly RELEASE_TAG_PATTERN='^v[0-9]+\.[0-9]+\.[0-9]+(-(beta|rc)\.[0-9]+)?$'
readonly DEV_VERSION="0.0.0-dev"
readonly BUILD_RANK_SLOTS=100
readonly DEV_BUILD_RANK=0
readonly RC_RANK_OFFSET=50
readonly STABLE_BUILD_RANK=99

tags_at_head() {
  git tag --points-at HEAD --list 'v*'
}

exact_tag() {
  local ref="${GITHUB_REF_NAME:-}" tags count
  tags="$(tags_at_head)"
  if [[ -n "$ref" && "$ref" =~ $RELEASE_TAG_PATTERN ]] && printf '%s\n' "$tags" | grep -qxF "$ref"; then
    printf '%s\n' "$ref"
    return
  fi
  count="$(printf '%s' "$tags" | grep -c . || true)"
  if [[ "$count" -gt 1 ]]; then
    fail "more than one release tag points at HEAD ($(printf '%s' "$tags" | tr '\n' ' ')); set GITHUB_REF_NAME to the tag to build"
  fi
  printf '%s\n' "$tags"
}

nearest_tag() {
  git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true
}

marketing_version() {
  local tag nearest distance
  tag="$(exact_tag)" || exit 1
  if [[ -n "$tag" ]]; then
    if [[ ! "$tag" =~ $RELEASE_TAG_PATTERN ]]; then
      fail "invalid release tag: $tag"
    fi
    printf '%s\n' "${tag#v}"
    return
  fi
  nearest="$(nearest_tag)"
  if [[ -z "$nearest" ]]; then
    printf '%s\n' "$DEV_VERSION"
    return
  fi
  distance="$(git rev-list --count "${nearest}..HEAD")"
  printf '%s-dev.%s\n' "${nearest#v}" "$distance"
}

prerelease_number() {
  local number=$((10#${1##*.}))
  [[ "$number" -ge 1 && "$number" -le "$2" ]] || fail "prerelease number of $1 must be between 1 and $2"
  printf '%s\n' "$number"
}

build_rank() {
  local number
  case "$1" in
    *-dev*)
      printf '%s\n' "$DEV_BUILD_RANK"
      ;;
    *-beta.*)
      prerelease_number "$1" $((RC_RANK_OFFSET - 1))
      ;;
    *-rc.*)
      number="$(prerelease_number "$1" $((STABLE_BUILD_RANK - RC_RANK_OFFSET - 1)))" || exit 1
      printf '%s\n' $((RC_RANK_OFFSET + number))
      ;;
    *)
      printf '%s\n' "$STABLE_BUILD_RANK"
      ;;
  esac
}

build_number() {
  local commits rank
  commits="$(git rev-list --count HEAD)" || exit 1
  rank="$(build_rank "$1")" || exit 1
  printf '%s\n' $((commits * BUILD_RANK_SLOTS + rank))
}

channel_for() {
  if [[ "$1" == *-* ]]; then
    printf '%s\n' "$BETA_CHANNEL_NAME"
  else
    printf '%s\n' "$STABLE_CHANNEL_NAME"
  fi
}

main() {
  local marketing build
  marketing="$(marketing_version)"
  build="$(build_number "$marketing")"
  printf 'MARKETING_VERSION=%s\n' "$marketing"
  printf 'CURRENT_PROJECT_VERSION=%s\n' "$build"
  printf 'CHANNEL=%s\n' "$(channel_for "$marketing")"
}

main
```

- [ ] **Step 8: Make scripts executable and run the test**

Run: `chmod +x scripts/*.sh scripts/lib/*.sh scripts/tests/*.sh && bash scripts/tests/version_test.sh`
Expected: `PASS version_test (23 assertions)`

- [ ] **Step 9: Lint and ignore the build directory**

Run: `shellcheck scripts/*.sh scripts/lib/*.sh scripts/tests/*.sh && (grep -qxF 'build/' .gitignore || echo 'build/' >> .gitignore)`
Expected: no shellcheck output, exit 0.

- [ ] **Step 10: Commit**

```bash
git add .shellcheckrc .gitignore scripts
git commit -m "feat(release): derive app version from git tags"
```

---

### Task 2: Signing, entitlements, Info.plist and Sparkle package in `project.yml`

**Files:**
- Modify: `project.yml`

**Why no sandbox:** Launchdot's whole job is to spawn the user's own toolchain (`flutter`, `fvm`, `adb`, `emulator`, `xcrun simctl`, shells), read project folders anywhere on disk, write to `~/Library/Logs`, create a Unix socket in Application Support and list other processes through libproc. The App Sandbox forbids arbitrary `exec` of binaries outside the bundle and blocks those paths, so the app ships **hardened runtime, no sandbox**. Hardened runtime needs no exception for spawning children (it restricts code injected into our own process, not processes we launch), so the app has **no entitlements at all**. "Open in terminal" (Plan 05) launches the terminal with `open -a` and a `tail -F` command, never through AppleScript, so no Apple Events entitlement or `NSAppleEventsUsageDescription` is needed. Library validation stays on: Sparkle and Launchdot are signed with the same Developer ID team. Notarization is mandatory for distribution outside the App Store and is done in Task 8.

- [ ] **Step 1: Confirm Plan 04's names**

Run: `grep -nE '^name:|^  Launchdot:|bundleIdPrefix|PRODUCT_BUNDLE_IDENTIFIER|info:|path: Sources/App' project.yml`
Expected: project `Launchdot`, a `Launchdot` target, bundle id `com.samuelbrandani.launchdot`, an `info:` block with `path: Sources/App/Info.plist`. If a name differs, adjust `scripts/lib/common.sh` and the keys below accordingly before continuing.

- [ ] **Step 2: Merge the signing, version and Sparkle settings into `project.yml`**

Add these blocks. Where a key already exists (`settings.base`, `targets.Launchdot.info.properties`, `targets.Launchdot.dependencies`), merge into the existing block instead of duplicating it. `SPARKLE_PUBLIC_ED_KEY` stays empty until Task 4 Step 6.

```yaml
packages:
  Sparkle:
    url: https://github.com/sparkle-project/Sparkle
    from: 2.6.4

settings:
  base:
    MARKETING_VERSION: 0.0.0
    CURRENT_PROJECT_VERSION: 1
    ENABLE_HARDENED_RUNTIME: YES
    SPARKLE_PUBLIC_ED_KEY: ""
  configs:
    Debug:
      CODE_SIGN_STYLE: Automatic
      CODE_SIGN_IDENTITY: "-"
    Release:
      CODE_SIGN_STYLE: Manual
      CODE_SIGN_IDENTITY: "Developer ID Application"
      OTHER_CODE_SIGN_FLAGS: "--timestamp"

targets:
  Launchdot:
    settings:
      base:
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
    dependencies:
      - package: Sparkle
    info:
      path: Sources/App/Info.plist
      properties:
        CFBundleShortVersionString: $(MARKETING_VERSION)
        CFBundleVersion: $(CURRENT_PROJECT_VERSION)
        LSMinimumSystemVersion: "14.0"
        SUFeedURL: https://samuelbrandani.github.io/launchdot/appcast.xml
        SUPublicEDKey: $(SPARKLE_PUBLIC_ED_KEY)
        SUEnableAutomaticChecks: true
        SUScheduledCheckInterval: 86400
```

`DEVELOPMENT_TEAM` is deliberately absent: the team id is passed by `release.sh` so the repository holds no account-specific value.

- [ ] **Step 3: Regenerate and check the build settings**

Run:
```bash
xcodegen generate
xcodebuild -project Launchdot.xcodeproj -scheme Launchdot -configuration Release -showBuildSettings 2>/dev/null | grep -E '^\s+(ENABLE_HARDENED_RUNTIME|CODE_SIGN_IDENTITY|CODE_SIGN_STYLE|OTHER_CODE_SIGN_FLAGS|ASSETCATALOG_COMPILER_APPICON_NAME) ='
```
Expected:
```
    ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon
    CODE_SIGN_IDENTITY = Developer ID Application
    CODE_SIGN_STYLE = Manual
    ENABLE_HARDENED_RUNTIME = YES
    OTHER_CODE_SIGN_FLAGS = --timestamp
```

- [ ] **Step 4: Check that the app carries no entitlements**

Run: `xcodebuild -project Launchdot.xcodeproj -scheme Launchdot -configuration Release -showBuildSettings 2>/dev/null | grep -E '^\s+CODE_SIGN_ENTITLEMENTS =' || echo "no entitlements"`
Expected: `no entitlements`.

- [ ] **Step 5: Debug build still works with the Sparkle package resolved**

Run: `xcodebuild -project Launchdot.xcodeproj -scheme Launchdot -configuration Debug -destination 'platform=macOS' build 2>&1 | tail -3`
Expected: ends with `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit**

```bash
git add project.yml
git commit -m "build(release): add Developer ID signing, hardened runtime and Sparkle to the app target"
```

(`Sources/App/Info.plist` is generated by XcodeGen and ignored by Plan 04's `.gitignore`, so it is not added.)

---

### Task 3: Update channel: verify Plan 10's preference, add the Sparkle mapping

Plan 10 owns `UpdateChannel` and `UpdatePreferences.channel` (in `LaunchdotCore`, `Sources/LaunchdotCore/Preferences/UpdatePreferences.swift`, stored under `updates.channel`, default `.stable`). This plan only consumes them and adds the mapping from a channel to Sparkle's allowed channel names.

**Files:**
- Create: `Sources/LaunchdotCore/Preferences/UpdateChannel+Sparkle.swift`
- Create: `Tests/LaunchdotCoreTests/UpdateChannelSparkleTests.swift`

- [ ] **Step 1: Verify Plan 10 already defined the channel preference**

Run: `grep -n "public enum UpdateChannel\|case stable\|case beta\|public enum UpdatePreferences\|public static let channel" Sources/LaunchdotCore/Preferences/UpdatePreferences.swift`
Expected:
```
3:public enum UpdateChannel: String, Codable, CaseIterable, Sendable {
4:    case stable
5:    case beta
12:public enum UpdatePreferences {
13:    public static let channel = PreferenceKey<UpdateChannel>(
```
If the file is missing or a line differs, Plan 10 Task 5 is not merged: stop and finish it first. Do not define `UpdateChannel` or `UpdatePreferences` here.

- [ ] **Step 2: Write the failing test**

`Tests/LaunchdotCoreTests/UpdateChannelSparkleTests.swift`:

```swift
import XCTest
@testable import LaunchdotCore

final class UpdateChannelSparkleTests: XCTestCase {
    func testStableAllowsNoExtraSparkleChannels() {
        XCTAssertEqual(UpdateChannel.stable.sparkleChannels, [])
    }

    func testBetaAllowsTheBetaSparkleChannel() {
        XCTAssertEqual(UpdateChannel.beta.sparkleChannels, ["beta"])
    }
}
```

- [ ] **Step 3: Run it to verify it fails**

Run: `swift test --filter UpdateChannelSparkleTests 2>&1 | tail -5`
Expected: compile error `value of type 'UpdateChannel' has no member 'sparkleChannels'`.

- [ ] **Step 4: Implement**

`Sources/LaunchdotCore/Preferences/UpdateChannel+Sparkle.swift`:

```swift
import Foundation

extension UpdateChannel {
    public static let betaSparkleChannelName = "beta"

    public var sparkleChannels: Set<String> {
        switch self {
        case .stable: []
        case .beta: [Self.betaSparkleChannelName]
        }
    }
}
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `swift test --filter "UpdateChannelSparkleTests|UpdatePreferencesTests" 2>&1 | tail -4`
Expected: all tests pass, 0 failures (Plan 10's `UpdatePreferencesTests` still cover the default and the round trip).

- [ ] **Step 6: Commit**

```bash
git add Sources/LaunchdotCore/Preferences/UpdateChannel+Sparkle.swift Tests/LaunchdotCoreTests/UpdateChannelSparkleTests.swift
git commit -m "feat(updates): map update channels to Sparkle channels"
```

---

### Task 4: Sparkle integration and the Updates settings tab

Sparkle lives only in the app target. `LaunchdotUI` sees a protocol, so the settings tab is testable and the Core/UI modules stay dependency free. Plan 10 already renders the Updates tab (`UpdatesSettingsView(dependencies:)` with the channel picker); this task extends that view with the Sparkle controls instead of creating a second one.

**Files:**
- Create: `Sources/LaunchdotUI/Updates/UpdateControlling.swift`
- Modify: `Sources/LaunchdotUI/Settings/SettingsDependencies.swift` (Plan 10)
- Modify: `Sources/LaunchdotUI/Settings/UpdatesSettingsView.swift` (Plan 10)
- Create: `Sources/App/Updates/SparkleDelegate.swift`
- Create: `Sources/App/Updates/SparkleUpdateController.swift`
- Modify: `Sources/App/ChromeAssembly.swift` (Plan 10)
- Modify: `Sources/App/AppDelegate.swift` (Plan 04)
- Modify: `project.yml` (public key)

- [ ] **Step 1: Create `Sources/LaunchdotUI/Updates/UpdateControlling.swift`**

```swift
import Foundation

@MainActor
public protocol UpdateControlling: AnyObject {
    var canCheckForUpdates: Bool { get }
    var automaticallyChecksForUpdates: Bool { get set }
    func checkForUpdates()
}
```

- [ ] **Step 2: Give the Settings window an optional update controller and extend Plan 10's Updates tab**

In `Sources/LaunchdotUI/Settings/SettingsDependencies.swift` (Plan 10), add one stored property right after `public let scanConfigurationChanged: @MainActor () -> Void`:

```swift
    public var updates: (any UpdateControlling)? = nil
```

Plan 10's explicit initializer stays unchanged; the property defaults to `nil`, so the Settings window still builds without Sparkle (for example in `swift build`).

Replace the whole content of `Sources/LaunchdotUI/Settings/UpdatesSettingsView.swift` (Plan 10) with the version below. The channel section is Plan 10's, unchanged except for the wording of the beta explanation; the update check section appears only when a controller is present:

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
        case .beta: "Early builds. Beta releases may be rough; stable releases are still offered."
        }
    }
}

struct UpdatesSettingsView: View {
    @StateObject private var channel: PreferenceField<UpdateChannel>
    private let updates: (any UpdateControlling)?

    init(dependencies: SettingsDependencies) {
        _channel = StateObject(wrappedValue: PreferenceField(
            preferences: dependencies.model.preferences,
            key: UpdatePreferences.channel
        ))
        updates = dependencies.updates
    }

    var body: some View {
        Form {
            if let updates {
                UpdateCheckSection(controller: updates)
            }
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

private struct UpdateCheckSection: View {
    let controller: any UpdateControlling
    @State private var automaticChecks: Bool

    init(controller: any UpdateControlling) {
        self.controller = controller
        _automaticChecks = State(initialValue: controller.automaticallyChecksForUpdates)
    }

    var body: some View {
        Section("Updates") {
            Toggle("Check for updates automatically", isOn: automaticChecksBinding)
            Button("Check for Updates…") {
                controller.checkForUpdates()
            }
            .disabled(!controller.canCheckForUpdates)
        }
    }

    private var automaticChecksBinding: Binding<Bool> {
        Binding(
            get: { automaticChecks },
            set: { newValue in
                automaticChecks = newValue
                controller.automaticallyChecksForUpdates = newValue
            }
        )
    }
}
```

Run: `swift build --target LaunchdotUI`
Expected: `Build complete!`.

- [ ] **Step 3: Create `Sources/App/Updates/SparkleDelegate.swift`**

```swift
import AppKit
import LaunchdotCore
import Sparkle

final class SparkleDelegate: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    private let preferences: PreferencesStore

    init(preferences: PreferencesStore) {
        self.preferences = preferences
        super.init()
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        preferences.value(for: UpdatePreferences.channel).sparkleChannels
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        guard handleShowingUpdate else { return }
        NSApp.activate()
    }
}
```

- [ ] **Step 4: Create `Sources/App/Updates/SparkleUpdateController.swift`**

```swift
import AppKit
import LaunchdotCore
import LaunchdotUI
import Observation
import Sparkle

private enum SparkleInfoKey: String {
    case publicEDKey = "SUPublicEDKey"
}

@MainActor
@Observable
public final class SparkleUpdateController: UpdateControlling {
    public private(set) var canCheckForUpdates: Bool

    @ObservationIgnored private let delegate: SparkleDelegate
    @ObservationIgnored private let standardController: SPUStandardUpdaterController
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?

    public init(preferences: PreferencesStore) {
        let delegate = SparkleDelegate(preferences: preferences)
        let controller = SPUStandardUpdaterController(
            startingUpdater: Self.hasPublicKey(in: .main),
            updaterDelegate: delegate,
            userDriverDelegate: delegate
        )
        self.delegate = delegate
        self.standardController = controller
        self.canCheckForUpdates = controller.updater.canCheckForUpdates
        canCheckObservation = controller.updater.observe(\.canCheckForUpdates) { [weak self] updater, _ in
            let value = updater.canCheckForUpdates
            Task { @MainActor in
                self?.canCheckForUpdates = value
            }
        }
    }

    public var automaticallyChecksForUpdates: Bool {
        get { standardController.updater.automaticallyChecksForUpdates }
        set { standardController.updater.automaticallyChecksForUpdates = newValue }
    }

    public func checkForUpdates() {
        standardController.checkForUpdates(nil)
    }

    static func hasPublicKey(in bundle: Bundle) -> Bool {
        let value = bundle.object(forInfoDictionaryKey: SparkleInfoKey.publicEDKey.rawValue) as? String
        return !(value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
```

The updater starts only when `SUPublicEDKey` is non-empty. Sparkle decodes an empty key as an invalid EdDSA key, `startUpdater` fails, and `SPUStandardUpdaterController` shows a modal "Unable to Check For Updates" alert one second after every launch, which would also land in the CI idle soak (it launches the Release app). Once Step 6 writes the real key the guard is always true and behaves exactly like `startingUpdater: true`.

- [ ] **Step 5: Wire it into the app delegate and the Settings window**

In `Sources/App/ChromeAssembly.swift` (Plan 10), add a last parameter to the initializer, after `scanConfigurationChanged: @escaping @MainActor () -> Void`:

```swift
        scanConfigurationChanged: @escaping @MainActor () -> Void,
        updates: (any UpdateControlling)?
```

and replace the settings construction

```swift
        settings = SettingsWindowController(dependencies: SettingsDependencies(
            model: model,
            commands: commands,
            hotkeys: hotkeys,
            catalog: catalog,
            environment: environment,
            scanConfigurationChanged: scanConfigurationChanged
        ))
```

with

```swift
        var settingsDependencies = SettingsDependencies(
            model: model,
            commands: commands,
            hotkeys: hotkeys,
            catalog: catalog,
            environment: environment,
            scanConfigurationChanged: scanConfigurationChanged
        )
        settingsDependencies.updates = updates
        settings = SettingsWindowController(dependencies: settingsDependencies)
```

In `Sources/App/AppDelegate.swift` (Plan 04), add a stored property next to the other ones:

```swift
    private var updateController: SparkleUpdateController!
```

create it right after the line `self.model = model` in `applicationDidFinishLaunching`:

```swift
        updateController = SparkleUpdateController(preferences: preferences)
```

and pass it to the `ChromeAssembly(` call Plan 10 added, as the last argument after `scanConfigurationChanged: { [weak self] in self?.rebuildCatalog() }`:

```swift
            scanConfigurationChanged: { [weak self] in self?.rebuildCatalog() },
            updates: updateController
```

Run: `xcodegen generate && xcodebuild -project Launchdot.xcodeproj -scheme Launchdot -configuration Debug -destination 'platform=macOS' build 2>&1 | tail -1`
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Generate the EdDSA key pair and store the public key**

```bash
xcodegen generate
xcodebuild -resolvePackageDependencies -project Launchdot.xcodeproj -scheme Launchdot -clonedSourcePackagesDirPath build/SourcePackages
build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
```
Expected: the tool stores the private key in the login keychain (item "Sparkle EdDSA key") and prints `A pre-existing signing key was found` or the new public key as a base64 string.

Print only the public key and write it into `project.yml`:
```bash
PUBLIC_KEY="$(build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -p)"
sed -i '' "s|SPARKLE_PUBLIC_ED_KEY: \"\"|SPARKLE_PUBLIC_ED_KEY: \"$PUBLIC_KEY\"|" project.yml
grep -n SPARKLE_PUBLIC_ED_KEY project.yml
```
Expected: one line `SPARKLE_PUBLIC_ED_KEY: "<44-character base64 string>"`.

Export the private key to the clipboard-only path for the GitHub secret (the file is deleted immediately; never commit it):
```bash
KEY_FILE="$(mktemp)"
build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x "$KEY_FILE"
gh secret set SPARKLE_ED_PRIVATE_KEY --repo Samuelbrandani/launchdot < "$KEY_FILE"
rm -f "$KEY_FILE"
```
Expected: `✓ Set Actions secret SPARKLE_ED_PRIVATE_KEY for Samuelbrandani/launchdot`. Back up the private key in the password manager too: losing it strands every installed copy, because Sparkle only accepts updates signed by the key matching `SUPublicEDKey`.

- [ ] **Step 7: Build**

Run: `xcodegen generate && xcodebuild -project Launchdot.xcodeproj -scheme Launchdot -configuration Debug -destination 'platform=macOS' build 2>&1 | tail -3`
Expected: ends with `** BUILD SUCCEEDED **`.

- [ ] **Step 8: Manually confirm the settings tab and the check**

Requires Step 6's public key in `project.yml`; with an empty key the updater is not started and "Check for Updates…" stays disabled. Run the app from Xcode, open Settings > Updates. Expected: an "Updates" section with the automatic-check toggle and "Check for Updates…" enabled, above Plan 10's channel picker (Stable/Beta). Clicking it before the appcast exists shows Sparkle's "unable to check for updates" alert (the feed 404s until the first release); that proves the wiring.

- [ ] **Step 9: Commit**

```bash
git add Sources/LaunchdotUI/Updates Sources/LaunchdotUI/Settings/SettingsDependencies.swift Sources/LaunchdotUI/Settings/UpdatesSettingsView.swift Sources/App project.yml
git commit -m "feat(updates): add Sparkle updater with stable and beta channels"
```

---

### Task 5: App icon from an SVG source

The icon is a night-sky squircle with a half moon rising from the right edge, two craters and three stars (spec §3.7). The SVG is the single source; PNGs are rendered with `rsvg-convert` and committed so builds do not need librsvg.

**Files:**
- Create: `Design/AppIcon.svg`
- Create: `scripts/render-assets.sh`
- Create: `scripts/tests/icon_test.sh`
- Create: `Sources/App/Assets.xcassets/Contents.json` (only if no catalog exists)
- Create: `Sources/App/Assets.xcassets/AppIcon.appiconset/Contents.json`
- Create (generated): `Sources/App/Assets.xcassets/AppIcon.appiconset/icon_*.png`

- [ ] **Step 1: Install the renderer**

Run: `brew install librsvg && rsvg-convert --version`
Expected: `rsvg-convert version 2.x.y`.

- [ ] **Step 2: Create `Design/AppIcon.svg`**

The artwork sits in an 824-pixel squircle inside the 1024 canvas (the macOS icon grid leaves 100 px of margin), with a soft baked shadow.

```svg
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#151927"/>
      <stop offset="1" stop-color="#08090D"/>
    </linearGradient>
    <radialGradient id="moonGlow" cx="924" cy="512" r="430" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#ECEAE4" stop-opacity="0.24"/>
      <stop offset="0.55" stop-color="#ECEAE4" stop-opacity="0.06"/>
      <stop offset="1" stop-color="#ECEAE4" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="moonFill" cx="800" cy="440" r="260" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#F6F4EE"/>
      <stop offset="1" stop-color="#E4E1D8"/>
    </radialGradient>
    <radialGradient id="starGlow">
      <stop offset="0" stop-color="#ECEAE4" stop-opacity="0.9"/>
      <stop offset="1" stop-color="#ECEAE4" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="waxGlow">
      <stop offset="0" stop-color="#F2B544" stop-opacity="0.9"/>
      <stop offset="1" stop-color="#F2B544" stop-opacity="0"/>
    </radialGradient>
    <clipPath id="squircle">
      <rect x="100" y="100" width="824" height="824" rx="185" ry="185"/>
    </clipPath>
    <filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">
      <feGaussianBlur stdDeviation="14"/>
    </filter>
  </defs>

  <rect x="100" y="112" width="824" height="824" rx="185" ry="185" fill="#000000" opacity="0.38" filter="url(#shadow)"/>

  <g clip-path="url(#squircle)">
    <rect x="100" y="100" width="824" height="824" fill="url(#sky)"/>
    <rect x="100" y="100" width="824" height="824" fill="url(#moonGlow)"/>

    <circle cx="262" cy="286" r="26" fill="url(#starGlow)"/>
    <circle cx="262" cy="286" r="8" fill="#ECEAE4"/>
    <circle cx="452" cy="206" r="20" fill="url(#starGlow)"/>
    <circle cx="452" cy="206" r="6" fill="#ECEAE4"/>
    <circle cx="334" cy="478" r="30" fill="url(#waxGlow)"/>
    <circle cx="334" cy="478" r="9" fill="#F2B544"/>

    <circle cx="924" cy="512" r="226" fill="url(#moonFill)"/>
    <circle cx="796" cy="452" r="36" fill="#D6D3CA" opacity="0.85"/>
    <circle cx="836" cy="604" r="23" fill="#D6D3CA" opacity="0.85"/>
  </g>

  <rect x="100.5" y="100.5" width="823" height="823" rx="184.5" ry="184.5" fill="none" stroke="#ECEAE4" stroke-opacity="0.08"/>
</svg>
```

- [ ] **Step 3: Create `Design/dmg-background.svg`**

```svg
<svg xmlns="http://www.w3.org/2000/svg" width="660" height="400" viewBox="0 0 660 400">
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#151927"/>
      <stop offset="1" stop-color="#08090D"/>
    </linearGradient>
  </defs>
  <rect width="660" height="400" fill="url(#sky)"/>
  <circle cx="660" cy="200" r="150" fill="#ECEAE4" opacity="0.05"/>
  <path d="M 262 200 L 398 200" stroke="#8B8E98" stroke-width="3" stroke-linecap="round" fill="none"/>
  <path d="M 384 186 L 400 200 L 384 214" stroke="#8B8E98" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" fill="none"/>
  <text x="330" y="352" text-anchor="middle" font-family="Helvetica Neue, Helvetica, Arial, sans-serif" font-size="15" fill="#8B8E98">Drag Launchdot to Applications</text>
  <circle cx="262" cy="64" r="2" fill="#ECEAE4" opacity="0.7"/>
  <circle cx="148" cy="108" r="1.5" fill="#ECEAE4" opacity="0.5"/>
  <circle cx="470" cy="52" r="2" fill="#F2B544" opacity="0.8"/>
</svg>
```

- [ ] **Step 4: Write the failing test `scripts/tests/icon_test.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$SCRIPTS/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

xmllint --noout "$ROOT/Design/AppIcon.svg" "$ROOT/Design/dmg-background.svg"
ASSERTIONS=$((ASSERTIONS + 1))

"$SCRIPTS/render-assets.sh" "$WORK/appiconset" "$WORK/dmg-background.png"

width_of() {
  sips -g pixelWidth "$1" | awk '/pixelWidth/ {print $2}'
}

assert_eq "16" "$(width_of "$WORK/appiconset/icon_16x16.png")" "16 px"
assert_eq "32" "$(width_of "$WORK/appiconset/icon_16x16@2x.png")" "16@2x"
assert_eq "32" "$(width_of "$WORK/appiconset/icon_32x32.png")" "32 px"
assert_eq "64" "$(width_of "$WORK/appiconset/icon_32x32@2x.png")" "32@2x"
assert_eq "128" "$(width_of "$WORK/appiconset/icon_128x128.png")" "128 px"
assert_eq "256" "$(width_of "$WORK/appiconset/icon_128x128@2x.png")" "128@2x"
assert_eq "256" "$(width_of "$WORK/appiconset/icon_256x256.png")" "256 px"
assert_eq "512" "$(width_of "$WORK/appiconset/icon_256x256@2x.png")" "256@2x"
assert_eq "512" "$(width_of "$WORK/appiconset/icon_512x512.png")" "512 px"
assert_eq "1024" "$(width_of "$WORK/appiconset/icon_512x512@2x.png")" "512@2x"
assert_eq "660" "$(width_of "$WORK/dmg-background.png")" "dmg background width"

finish icon_test
```

- [ ] **Step 5: Run it to verify it fails**

Run: `chmod +x scripts/tests/icon_test.sh && bash scripts/tests/icon_test.sh`
Expected: FAIL, `.../scripts/render-assets.sh: No such file or directory`.

- [ ] **Step 6: Create `scripts/render-assets.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

ROOT="$(repo_root)"
ICONSET_DIR="${1:-$ROOT/Sources/App/Assets.xcassets/AppIcon.appiconset}"
DMG_BACKGROUND="${2:-$ROOT/Design/dmg-background.png}"

readonly ICON_SIZES="16:icon_16x16.png 32:icon_16x16@2x.png 32:icon_32x32.png 64:icon_32x32@2x.png 128:icon_128x128.png 256:icon_128x128@2x.png 256:icon_256x256.png 512:icon_256x256@2x.png 512:icon_512x512.png 1024:icon_512x512@2x.png"

render_icons() {
  local entry pixels name
  mkdir -p "$ICONSET_DIR"
  for entry in $ICON_SIZES; do
    pixels="${entry%%:*}"
    name="${entry#*:}"
    rsvg-convert --width "$pixels" --height "$pixels" "$ROOT/Design/AppIcon.svg" --output "$ICONSET_DIR/$name"
  done
}

render_dmg_background() {
  mkdir -p "$(dirname "$DMG_BACKGROUND")"
  rsvg-convert --width 660 --height 400 "$ROOT/Design/dmg-background.svg" --output "$DMG_BACKGROUND"
}

require_command rsvg-convert
render_icons
render_dmg_background
log "rendered icons to $ICONSET_DIR and background to $DMG_BACKGROUND"
```

- [ ] **Step 7: Run the test to verify it passes**

Run: `chmod +x scripts/render-assets.sh && bash scripts/tests/icon_test.sh`
Expected: `PASS icon_test (12 assertions)`.

- [ ] **Step 8: Create the asset catalog manifests**

If `Sources/App/Assets.xcassets/Contents.json` already exists (Plan 04), keep it and only add the `AppIcon.appiconset` folder. Otherwise create `Sources/App/Assets.xcassets/Contents.json`:

```json
{
  "info": {
    "author": "xcode",
    "version": 1
  }
}
```

Create `Sources/App/Assets.xcassets/AppIcon.appiconset/Contents.json`:

```json
{
  "images": [
    { "filename": "icon_16x16.png", "idiom": "mac", "scale": "1x", "size": "16x16" },
    { "filename": "icon_16x16@2x.png", "idiom": "mac", "scale": "2x", "size": "16x16" },
    { "filename": "icon_32x32.png", "idiom": "mac", "scale": "1x", "size": "32x32" },
    { "filename": "icon_32x32@2x.png", "idiom": "mac", "scale": "2x", "size": "32x32" },
    { "filename": "icon_128x128.png", "idiom": "mac", "scale": "1x", "size": "128x128" },
    { "filename": "icon_128x128@2x.png", "idiom": "mac", "scale": "2x", "size": "128x128" },
    { "filename": "icon_256x256.png", "idiom": "mac", "scale": "1x", "size": "256x256" },
    { "filename": "icon_256x256@2x.png", "idiom": "mac", "scale": "2x", "size": "256x256" },
    { "filename": "icon_512x512.png", "idiom": "mac", "scale": "1x", "size": "512x512" },
    { "filename": "icon_512x512@2x.png", "idiom": "mac", "scale": "2x", "size": "512x512" }
  ],
  "info": {
    "author": "xcode",
    "version": 1
  }
}
```

- [ ] **Step 9: Render into the repository and look at the result**

Run: `scripts/render-assets.sh && open Sources/App/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png Design/dmg-background.png`
Expected: log line `==> rendered icons to ...`; the icon shows a dark squircle with a half moon entering from the right edge, two craters on it, three stars on the left; the background shows an arrow between the two icon slots.

- [ ] **Step 10: Build and confirm the asset catalog compiles**

Run: `xcodegen generate && xcodebuild -project Launchdot.xcodeproj -scheme Launchdot -configuration Debug -destination 'platform=macOS' build 2>&1 | grep -E "warning:.*(AppIcon|appiconset)|BUILD" | tail -3`
Expected: `** BUILD SUCCEEDED **` and no AppIcon warnings.

- [ ] **Step 11: Commit**

```bash
git add Design Sources/App/Assets.xcassets scripts/render-assets.sh scripts/tests/icon_test.sh
git commit -m "feat(release): add app icon and DMG background rendered from SVG"
```

---

### Task 6: DMG builder and verifier

**Files:**
- Create: `scripts/build-dmg.sh`
- Create: `scripts/verify-dmg.sh`
- Create: `scripts/tests/dmg_test.sh`

- [ ] **Step 1: Write the failing test `scripts/tests/dmg_test.sh`**

It builds a fake `.app` (a directory with an `Info.plist` and an executable), so it needs neither Xcode nor signing. It also proves the verifier rejects a DMG without the Applications symlink.

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

APP="$WORK/Launchdot.app"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Launchdot</string>
  <key>CFBundleIdentifier</key><string>com.samuelbrandani.launchdot</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict>
</plist>
PLIST
printf '#!/bin/sh\nexit 0\n' > "$APP/Contents/MacOS/Launchdot"
chmod +x "$APP/Contents/MacOS/Launchdot"

"$SCRIPTS/build-dmg.sh" "$APP" "$WORK/good.dmg" --no-layout
assert_file "$WORK/good.dmg" "dmg is produced"

"$SCRIPTS/verify-dmg.sh" "$WORK/good.dmg"
ASSERTIONS=$((ASSERTIONS + 1))

BAD_SOURCE="$WORK/bad-source"
mkdir -p "$BAD_SOURCE"
cp -R "$APP" "$BAD_SOURCE/Launchdot.app"
hdiutil create -volname Launchdot -srcfolder "$BAD_SOURCE" -format UDZO -ov "$WORK/bad.dmg" >/dev/null
assert_fails "verifier rejects a dmg without the Applications symlink" "$SCRIPTS/verify-dmg.sh" "$WORK/bad.dmg"

finish dmg_test
```

- [ ] **Step 2: Run it to verify it fails**

Run: `chmod +x scripts/tests/dmg_test.sh && bash scripts/tests/dmg_test.sh`
Expected: FAIL, `.../scripts/build-dmg.sh: No such file or directory`.

- [ ] **Step 3: Create `scripts/build-dmg.sh`**

With `--no-layout` (dry run, CI) the DMG is created in one `hdiutil create` call. Without it, the DMG is built read-write, mounted, laid out through Finder's AppleScript (background picture, icon positions), then converted to a compressed image. Layout is best effort: if Finder scripting is unavailable the DMG is still valid, just unstyled.

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

readonly VOLUME_NAME="$APP_NAME"
readonly WINDOW_BOUNDS="200, 120, 860, 520"
readonly ICON_SIZE=128
readonly APP_POSITION="180, 200"
readonly APPLICATIONS_POSITION="480, 200"

usage() {
  echo "usage: build-dmg.sh <app> <output.dmg> [--no-layout]" >&2
  exit 64
}

[[ $# -ge 2 ]] || usage
APP_PATH="$1"
OUTPUT="$2"
APPLY_LAYOUT=true
if [[ "${3:-}" == "--no-layout" ]]; then
  APPLY_LAYOUT=false
fi

ROOT="$(repo_root)"
WORK="$(mktemp -d)"
STAGING="$WORK/staging"
READ_WRITE_DMG="$WORK/$APP_NAME-rw.dmg"
DEVICE=""

cleanup() {
  if [[ -n "$DEVICE" ]]; then
    hdiutil detach "$DEVICE" -force -quiet >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

stage_contents() {
  mkdir -p "$STAGING/.background"
  ditto "$APP_PATH" "$STAGING/$APP_NAME.app"
  ln -s /Applications "$STAGING/Applications"
  if [[ -f "$ROOT/Design/dmg-background.png" ]]; then
    cp "$ROOT/Design/dmg-background.png" "$STAGING/.background/background.png"
  fi
}

create_compressed_image() {
  mkdir -p "$(dirname "$OUTPUT")"
  rm -f "$OUTPUT"
  hdiutil create -volname "$VOLUME_NAME" -srcfolder "$STAGING" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$OUTPUT" >/dev/null
}

attach_read_write_image() {
  [[ ! -d "/Volumes/$VOLUME_NAME" ]] || fail "eject /Volumes/$VOLUME_NAME before building the DMG"
  DEVICE="$(hdiutil attach "$READ_WRITE_DMG" -readwrite -noverify -noautoopen | awk '/^\/dev\// {print $1; exit}')"
  [[ -n "$DEVICE" ]] || fail "could not attach the read-write image"
}

apply_finder_layout() {
  osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOLUME_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {$WINDOW_BOUNDS}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to $ICON_SIZE
    set background picture of viewOptions to file ".background:background.png"
    set position of item "$APP_NAME.app" of container window to {$APP_POSITION}
    set position of item "Applications" of container window to {$APPLICATIONS_POSITION}
    update without registering applications
    delay 2
    close
  end tell
end tell
APPLESCRIPT
}

detach_image() {
  local attempt
  for attempt in 1 2 3 4 5; do
    if hdiutil detach "$DEVICE" -quiet; then
      DEVICE=""
      return 0
    fi
    sleep 2
  done
  hdiutil detach "$DEVICE" -force -quiet
  DEVICE=""
}

convert_read_write_image() {
  mkdir -p "$(dirname "$OUTPUT")"
  rm -f "$OUTPUT"
  hdiutil convert "$READ_WRITE_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$OUTPUT" >/dev/null
}

build_with_layout() {
  hdiutil create -volname "$VOLUME_NAME" -srcfolder "$STAGING" -fs HFS+ -format UDRW -ov "$READ_WRITE_DMG" >/dev/null
  attach_read_write_image
  if ! apply_finder_layout; then
    log "Finder layout failed, continuing with an unstyled window"
  fi
  sync
  detach_image
  convert_read_write_image
}

require_command hdiutil
[[ -d "$APP_PATH" ]] || fail "app not found: $APP_PATH"
stage_contents
if [[ "$APPLY_LAYOUT" == true ]]; then
  build_with_layout
else
  create_compressed_image
fi
log "built $OUTPUT"
```

- [ ] **Step 4: Create `scripts/verify-dmg.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

[[ $# -ge 1 ]] || fail "usage: verify-dmg.sh <dmg> [--signed]"
DMG="$1"
REQUIRE_SIGNED=false
if [[ "${2:-}" == "--signed" ]]; then
  REQUIRE_SIGNED=true
fi
[[ -f "$DMG" ]] || fail "dmg not found: $DMG"

MOUNT_POINT="$(mktemp -d)"

cleanup() {
  hdiutil detach "$MOUNT_POINT" -quiet -force >/dev/null 2>&1 || true
  rmdir "$MOUNT_POINT" 2>/dev/null || true
}
trap cleanup EXIT

assert_contents() {
  [[ -d "$MOUNT_POINT/$APP_NAME.app" ]] || fail "$APP_NAME.app is missing from the dmg"
  [[ -f "$MOUNT_POINT/$APP_NAME.app/Contents/Info.plist" ]] || fail "$APP_NAME.app has no Info.plist"
  [[ -L "$MOUNT_POINT/Applications" ]] || fail "Applications symlink is missing from the dmg"
  [[ "$(readlink "$MOUNT_POINT/Applications")" == "/Applications" ]] || fail "Applications does not point to /Applications"
}

assert_signed_and_notarized() {
  codesign --verify --deep --strict "$MOUNT_POINT/$APP_NAME.app"
  xcrun stapler validate "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose "$DMG"
}

hdiutil attach "$DMG" -readonly -nobrowse -noautoopen -mountpoint "$MOUNT_POINT" -quiet
assert_contents
if [[ "$REQUIRE_SIGNED" == true ]]; then
  assert_signed_and_notarized
fi
log "dmg ok: $DMG"
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `chmod +x scripts/build-dmg.sh scripts/verify-dmg.sh && bash scripts/tests/dmg_test.sh`
Expected: `PASS dmg_test (3 assertions)`. (`hdiutil` may print a deprecation warning for `convert` on recent macOS; it only fires in the layout path, which this test skips.)

- [ ] **Step 6: Try the styled layout once by hand**

Run: `scripts/build-dmg.sh /tmp/Launchdot.app build/styled.dmg` against any real `.app` copied to `/tmp/Launchdot.app`, then `open build/styled.dmg`.
Expected: window 660x400 with the night background, `Launchdot.app` on the left, `Applications` on the right, arrow between them. (If macOS asks to let the terminal control Finder, allow it.)

- [ ] **Step 7: Lint and commit**

Run: `shellcheck scripts/*.sh scripts/tests/*.sh`
Expected: no output.

```bash
git add scripts/build-dmg.sh scripts/verify-dmg.sh scripts/tests/dmg_test.sh
git commit -m "feat(release): build and verify the DMG with hdiutil"
```

---

### Task 7: Notarization and CI keychain scripts

**Files:**
- Create: `scripts/notarize.sh`
- Create: `scripts/ci/import-certificate.sh`
- Create: `scripts/ci/store-notary-profile.sh`
- Create: `scripts/tests/notarize_test.sh`

The Apple calls need real credentials, so they are exercised by the first release rehearsal (Task 12). Their argument and secret checks run offline and are covered by `notarize_test.sh` (Step 4).

- [ ] **Step 1: Create `scripts/notarize.sh`**

`submission` is what is uploaded (a zip for an app, the DMG itself for a DMG); `staple-target` is what receives the ticket.

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

[[ $# -eq 2 ]] || fail "usage: notarize.sh <submission-file> <staple-target>"
SUBMISSION="$1"
STAPLE_TARGET="$2"
NOTARY_PROFILE="${NOTARY_PROFILE:-$DEFAULT_NOTARY_PROFILE}"
RESULT_FILE="$(mktemp)"
trap 'rm -f "$RESULT_FILE"' EXIT

submit() {
  if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
    xcrun notarytool submit "$SUBMISSION" \
      --keychain-profile "$NOTARY_PROFILE" --keychain "$KEYCHAIN_PATH" \
      --wait --timeout 30m --output-format plist > "$RESULT_FILE"
  else
    xcrun notarytool submit "$SUBMISSION" \
      --keychain-profile "$NOTARY_PROFILE" \
      --wait --timeout 30m --output-format plist > "$RESULT_FILE"
  fi
}

fetch_log() {
  if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
    xcrun notarytool log "$1" --keychain-profile "$NOTARY_PROFILE" --keychain "$KEYCHAIN_PATH"
  else
    xcrun notarytool log "$1" --keychain-profile "$NOTARY_PROFILE"
  fi
}

result_field() {
  plutil -extract "$1" raw -o - "$RESULT_FILE" 2>/dev/null || true
}

require_command xcrun
log "submitting $SUBMISSION for notarization"
submit || log "notarytool exited with a non-zero status"

STATUS="$(result_field status)"
SUBMISSION_ID="$(result_field id)"

if [[ "$STATUS" != "Accepted" ]]; then
  if [[ -n "$SUBMISSION_ID" ]]; then
    fetch_log "$SUBMISSION_ID" >&2 || true
  fi
  fail "notarization finished with status '${STATUS:-unknown}'"
fi

log "stapling $STAPLE_TARGET"
xcrun stapler staple "$STAPLE_TARGET"
xcrun stapler validate "$STAPLE_TARGET"
```

- [ ] **Step 2: Create `scripts/ci/import-certificate.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

require_env CERTIFICATE_P12_BASE64
require_env CERTIFICATE_PASSWORD
require_env KEYCHAIN_PATH
require_env KEYCHAIN_PASSWORD

CERTIFICATE_FILE="$(mktemp)"
trap 'rm -f "$CERTIFICATE_FILE"' EXIT

security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security set-keychain-settings -lut 21600 "$KEYCHAIN_PATH"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"

printf '%s' "$CERTIFICATE_P12_BASE64" | base64 --decode > "$CERTIFICATE_FILE"
security import "$CERTIFICATE_FILE" -k "$KEYCHAIN_PATH" -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH" >/dev/null
security list-keychains -d user -s "$KEYCHAIN_PATH"
security find-identity -v -p codesigning "$KEYCHAIN_PATH"
```

- [ ] **Step 3: Create `scripts/ci/store-notary-profile.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

require_env ASC_KEY_P8
require_env ASC_KEY_ID
require_env ASC_ISSUER_ID
require_env KEYCHAIN_PATH

NOTARY_PROFILE="${NOTARY_PROFILE:-$DEFAULT_NOTARY_PROFILE}"
KEY_FILE="$(mktemp)"
trap 'rm -f "$KEY_FILE"' EXIT

printf '%s' "$ASC_KEY_P8" > "$KEY_FILE"
xcrun notarytool store-credentials "$NOTARY_PROFILE" \
  --key "$KEY_FILE" \
  --key-id "$ASC_KEY_ID" \
  --issuer "$ASC_ISSUER_ID" \
  --keychain "$KEYCHAIN_PATH"
```

- [ ] **Step 4: Create `scripts/tests/notarize_test.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

assert_fails "notarize requires two arguments" "$SCRIPTS/notarize.sh"
assert_fails "notarize rejects a single argument" "$SCRIPTS/notarize.sh" only-one
assert_fails "certificate import requires its secrets" \
  env -u CERTIFICATE_P12_BASE64 -u CERTIFICATE_PASSWORD -u KEYCHAIN_PATH -u KEYCHAIN_PASSWORD \
  "$SCRIPTS/ci/import-certificate.sh"
assert_fails "notary profile requires its secrets" \
  env -u ASC_KEY_P8 -u ASC_KEY_ID -u ASC_ISSUER_ID -u KEYCHAIN_PATH \
  "$SCRIPTS/ci/store-notary-profile.sh"

MESSAGE="$(env -u ASC_KEY_P8 "$SCRIPTS/ci/store-notary-profile.sh" 2>&1 || true)"
assert_eq "error: missing environment variable: ASC_KEY_P8" "$MESSAGE" "notary profile names the missing secret"

MESSAGE="$(env -u CERTIFICATE_P12_BASE64 "$SCRIPTS/ci/import-certificate.sh" 2>&1 || true)"
assert_eq "error: missing environment variable: CERTIFICATE_P12_BASE64" "$MESSAGE" "certificate import names the missing secret"

finish notarize_test
```

- [ ] **Step 5: Lint and run the test**

Run: `chmod +x scripts/notarize.sh scripts/ci/*.sh scripts/tests/notarize_test.sh && shellcheck scripts/notarize.sh scripts/ci/*.sh scripts/tests/notarize_test.sh && bash scripts/tests/notarize_test.sh`
Expected: no shellcheck output, then `PASS notarize_test (6 assertions)`.

- [ ] **Step 6: Confirm the real flags exist on this machine's `notarytool`**

Run: `xcrun notarytool submit --help | grep -E -- "--keychain-profile|--wait|--timeout|--output-format" && xcrun notarytool store-credentials --help | grep -E -- "--key |--key-id|--issuer|--keychain "`
Expected: each flag appears in the listing.

- [ ] **Step 7: Commit**

```bash
git add scripts/notarize.sh scripts/ci scripts/tests/notarize_test.sh
git commit -m "feat(release): add notarization and CI keychain scripts"
```

---

### Task 8: `scripts/release.sh` with a CI-safe dry run

**Files:**
- Create: `scripts/release.sh`
- Create: `scripts/tests/release_test.sh`

`--dry-run` builds an unsigned archive and a plain (unstyled) DMG, and checks the Info.plist keys. The real run additionally exports with Developer ID, checks hardened runtime and entitlements, notarizes and staples the app, signs and notarizes the DMG, and refuses to run for non-tag versions.

Environment for a real run: `DEVELOPER_ID_IDENTITY` (for example `Developer ID Application: Name (TEAMID)`), `APPLE_TEAM_ID`, optional `NOTARY_PROFILE` (default `launchdot-notary`) and `KEYCHAIN_PATH` (the temporary CI keychain).

- [ ] **Step 1: Create `scripts/release.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

DRY_RUN=false
for argument in "$@"; do
  case "$argument" in
    --dry-run) DRY_RUN=true ;;
    *) fail "unknown argument: $argument" ;;
  esac
done

ROOT="$(repo_root)"
cd "$ROOT"

BUILD_DIR="$ROOT/build/release"
ARCHIVE_PATH="$BUILD_DIR/$APP_NAME.xcarchive"
EXPORT_DIR="$BUILD_DIR/export"
PACKAGES_DIR="$ROOT/build/SourcePackages"
EXPORT_OPTIONS="$BUILD_DIR/ExportOptions.plist"
MARKETING_VERSION="$(version_field MARKETING_VERSION)"
BUILD_NUMBER="$(version_field CURRENT_PROJECT_VERSION)"
CHANNEL="$(version_field CHANNEL)"
DMG_PATH="$BUILD_DIR/$APP_NAME-$MARKETING_VERSION.dmg"
APP_PATH=""
SIGNING_ARGS=()

require_release_environment() {
  require_env DEVELOPER_ID_IDENTITY
  require_env APPLE_TEAM_ID
  if [[ "$MARKETING_VERSION" == *-dev* ]]; then
    fail "refusing to release a non-tag build ($MARKETING_VERSION); check out a v* tag"
  fi
}

other_sign_flags() {
  if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
    printf -- '--timestamp --keychain %s' "$KEYCHAIN_PATH"
  else
    printf -- '--timestamp'
  fi
}

configure_signing() {
  if [[ "$DRY_RUN" == true ]]; then
    SIGNING_ARGS=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=)
  else
    SIGNING_ARGS=(
      CODE_SIGN_STYLE=Manual
      "CODE_SIGN_IDENTITY=$DEVELOPER_ID_IDENTITY"
      "DEVELOPMENT_TEAM=$APPLE_TEAM_ID"
      "OTHER_CODE_SIGN_FLAGS=$(other_sign_flags)"
    )
  fi
}

generate_project() {
  log "generating the Xcode project"
  xcodegen generate --quiet
}

archive_app() {
  log "archiving $SCHEME $MARKETING_VERSION ($BUILD_NUMBER)"
  rm -rf "$ARCHIVE_PATH"
  mkdir -p "$BUILD_DIR"
  xcodebuild archive \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -archivePath "$ARCHIVE_PATH" \
    -clonedSourcePackagesDirPath "$PACKAGES_DIR" \
    "MARKETING_VERSION=$MARKETING_VERSION" \
    "CURRENT_PROJECT_VERSION=$BUILD_NUMBER" \
    "${SIGNING_ARGS[@]}"
}

write_export_options() {
  cat > "$EXPORT_OPTIONS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$APPLE_TEAM_ID</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
  <key>destination</key><string>export</string>
</dict>
</plist>
PLIST
}

export_signed_app() {
  log "exporting with Developer ID"
  rm -rf "$EXPORT_DIR"
  write_export_options
  xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$EXPORT_DIR" \
    -exportOptionsPlist "$EXPORT_OPTIONS"
  APP_PATH="$EXPORT_DIR/$APP_NAME.app"
}

locate_unsigned_app() {
  APP_PATH="$ARCHIVE_PATH/Products/Applications/$APP_NAME.app"
}

plist_value() {
  plutil -extract "$1" raw -o - "$APP_PATH/Contents/Info.plist" 2>/dev/null || true
}

verify_info_plist() {
  for key in SUFeedURL SUPublicEDKey; do
    [[ -n "$(plist_value "$key")" ]] || fail "Info.plist key $key is empty; see Task 4 Step 6 of the distribution plan"
  done
  [[ "$(plist_value CFBundleShortVersionString)" == "$MARKETING_VERSION" ]] || fail "CFBundleShortVersionString does not match $MARKETING_VERSION"
  [[ "$(plist_value CFBundleVersion)" == "$BUILD_NUMBER" ]] || fail "CFBundleVersion does not match $BUILD_NUMBER"
  [[ "$(plist_value CFBundleIdentifier)" == "$BUNDLE_ID" ]] || fail "bundle identifier is not $BUNDLE_ID"
}

verify_signature() {
  local details entitlements
  codesign --verify --deep --strict --verbose=2 "$APP_PATH"
  details="$(codesign -dv --verbose=4 "$APP_PATH" 2>&1)"
  [[ "$details" == *"(runtime)"* ]] || fail "hardened runtime is not enabled"
  entitlements="$(codesign -d --entitlements :- "$APP_PATH" 2>/dev/null)"
  [[ "$entitlements" != *"com.apple.security.app-sandbox"* ]] || fail "the app must not be sandboxed"
  [[ "$entitlements" != *"com.apple.security."* ]] || fail "the app must carry no entitlements"
  verify_cli_helper
}

verify_cli_helper() {
  local helper="$APP_PATH/Contents/Helpers/launchdot" details
  [[ -f "$helper" ]] || return 0
  codesign --verify --strict --verbose=2 "$helper"
  details="$(codesign -dv --verbose=4 "$helper" 2>&1)"
  [[ "$details" == *"(runtime)"* ]] || fail "the embedded CLI is not signed with the hardened runtime"
  [[ "$details" == *"Timestamp="* ]] || fail "the embedded CLI has no secure timestamp"
}

notarize_app() {
  local archive="$BUILD_DIR/$APP_NAME.zip"
  rm -f "$archive"
  ditto -c -k --keepParent "$APP_PATH" "$archive"
  "$ROOT/scripts/notarize.sh" "$archive" "$APP_PATH"
}

developer_id_sign() {
  if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_IDENTITY" --keychain "$KEYCHAIN_PATH" "$1"
  else
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_IDENTITY" "$1"
  fi
}

sign_cli_helper() {
  local helper="$APP_PATH/Contents/Helpers/launchdot"
  [[ -f "$helper" ]] || return 0
  log "signing the embedded CLI with a secure timestamp"
  developer_id_sign "$helper"
  developer_id_sign "$APP_PATH"
}

sign_dmg() {
  if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
    codesign --force --sign "$DEVELOPER_ID_IDENTITY" --timestamp --keychain "$KEYCHAIN_PATH" "$DMG_PATH"
  else
    codesign --force --sign "$DEVELOPER_ID_IDENTITY" --timestamp "$DMG_PATH"
  fi
}

write_release_environment() {
  local sha
  sha="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
  cat > "$BUILD_DIR/release.env" <<ENV
MARKETING_VERSION=$MARKETING_VERSION
BUILD_NUMBER=$BUILD_NUMBER
CHANNEL=$CHANNEL
DMG_PATH=$DMG_PATH
DMG_SHA256=$sha
ENV
}

run_dry() {
  locate_unsigned_app
  verify_info_plist
  "$ROOT/scripts/build-dmg.sh" "$APP_PATH" "$DMG_PATH" --no-layout
  "$ROOT/scripts/verify-dmg.sh" "$DMG_PATH"
  write_release_environment
  log "dry run complete: $DMG_PATH"
}

run_release() {
  export_signed_app
  sign_cli_helper
  verify_info_plist
  verify_signature
  notarize_app
  "$ROOT/scripts/build-dmg.sh" "$APP_PATH" "$DMG_PATH"
  sign_dmg
  "$ROOT/scripts/notarize.sh" "$DMG_PATH" "$DMG_PATH"
  "$ROOT/scripts/verify-dmg.sh" "$DMG_PATH" --signed
  write_release_environment
  log "release build complete: $DMG_PATH"
}

main() {
  if [[ "$DRY_RUN" == false ]]; then
    require_release_environment
  fi
  require_command xcodegen
  require_command xcodebuild
  configure_signing
  generate_project
  archive_app
  if [[ "$DRY_RUN" == true ]]; then
    run_dry
  else
    run_release
  fi
}

main
```

- [ ] **Step 2: Lint**

Run: `chmod +x scripts/release.sh && shellcheck scripts/release.sh`
Expected: no output.

- [ ] **Step 3: Run the dry run**

Run: `scripts/release.sh --dry-run 2>&1 | tail -4`
Expected: the last lines are
```
==> dmg ok: .../build/release/Launchdot-0.0.0-dev.dmg
==> dry run complete: .../build/release/Launchdot-0.0.0-dev.dmg
```
(the version part is `0.0.0-dev` with no tags, or `X.Y.Z-dev.N` after a tag exists).

- [ ] **Step 4: Check that the dry run produced the files**

Run: `cat build/release/release.env && ls -la build/release/*.dmg`
Expected: five `KEY=value` lines (`MARKETING_VERSION`, `BUILD_NUMBER`, `CHANNEL`, `DMG_PATH`, `DMG_SHA256` with a 64-hex value) and the DMG file.

- [ ] **Step 5: Check the real run refuses a dev version**

Run: `DEVELOPER_ID_IDENTITY=x APPLE_TEAM_ID=y scripts/release.sh 2>&1 | tail -1`
Expected: `error: refusing to release a non-tag build (0.0.0-dev); check out a v* tag`

- [ ] **Step 6: Create `scripts/tests/release_test.sh`**

`main` checks the release environment before the toolchain, so a missing secret is reported even on a machine without `xcodegen`; the fourth assertion pins that order.

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

assert_fails "release rejects an unknown argument" "$SCRIPTS/release.sh" --bogus

MESSAGE="$("$SCRIPTS/release.sh" --bogus 2>&1 || true)"
assert_eq "error: unknown argument: --bogus" "$MESSAGE" "release names the unknown argument"

MESSAGE="$(env -u DEVELOPER_ID_IDENTITY -u APPLE_TEAM_ID "$SCRIPTS/release.sh" 2>&1 | tail -1 || true)"
assert_eq "error: missing environment variable: DEVELOPER_ID_IDENTITY" "$MESSAGE" "release requires the Developer ID identity"

MESSAGE="$(env -u APPLE_TEAM_ID DEVELOPER_ID_IDENTITY=x "$SCRIPTS/release.sh" 2>&1 | tail -1 || true)"
assert_eq "error: missing environment variable: APPLE_TEAM_ID" "$MESSAGE" "release requires the team id"

MESSAGE="$(env -u DEVELOPER_ID_IDENTITY -u APPLE_TEAM_ID PATH=/usr/bin:/bin "$SCRIPTS/release.sh" 2>&1 | tail -1 || true)"
assert_eq "error: missing environment variable: DEVELOPER_ID_IDENTITY" "$MESSAGE" "release checks the environment before the toolchain"

VERSION="$("$SCRIPTS/version.sh" | sed -n 's/^MARKETING_VERSION=//p')"
if [[ "$VERSION" == *-dev* ]]; then
  MESSAGE="$(DEVELOPER_ID_IDENTITY=x APPLE_TEAM_ID=y "$SCRIPTS/release.sh" 2>&1 | tail -1 || true)"
  assert_eq "error: refusing to release a non-tag build ($VERSION); check out a v* tag" "$MESSAGE" "release refuses a dev version"
fi

finish release_test
```

- [ ] **Step 7: Lint and run the test**

Run: `chmod +x scripts/tests/release_test.sh && shellcheck scripts/tests/release_test.sh && bash scripts/tests/release_test.sh`
Expected: no shellcheck output, then `PASS release_test (6 assertions)` (5 when HEAD is exactly on a release tag, since the dev-version assertion is skipped).

- [ ] **Step 8: Commit**

```bash
git add scripts/release.sh scripts/tests/release_test.sh .gitignore
git commit -m "feat(release): add release script with archive, notarize, DMG and dry-run mode"
```

---

### Task 9: Appcast generation and beta channel tagging

One appcast serves both channels. `generate_appcast` builds the feed from the DMGs in a directory; `AppcastFinalizer.swift` then (a) points each item's `enclosure url` at its GitHub Release asset and (b) adds `<sparkle:channel>beta</sparkle:channel>` to prerelease versions. Items without a channel are the stable default; beta users get both through `allowedChannels(for:)` (Task 4).

**Files:**
- Create: `scripts/tests/fixtures/appcast-input.xml`
- Create: `scripts/tests/appcast_finalizer_test.sh`
- Create: `scripts/AppcastFinalizer.swift`
- Create: `scripts/generate-appcast.sh`

- [ ] **Step 1: Create the fixture `scripts/tests/fixtures/appcast-input.xml`**

```xml
<?xml version="1.0" standalone="yes"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
  <channel>
    <title>Launchdot</title>
    <item>
      <title>1.0.0</title>
      <sparkle:version>10</sparkle:version>
      <sparkle:shortVersionString>1.0.0</sparkle:shortVersionString>
      <enclosure url="Launchdot-1.0.0.dmg" length="1000" type="application/octet-stream" sparkle:edSignature="AAAA"/>
    </item>
    <item>
      <title>1.1.0-beta.1</title>
      <sparkle:version>14</sparkle:version>
      <sparkle:shortVersionString>1.1.0-beta.1</sparkle:shortVersionString>
      <enclosure url="Launchdot-1.1.0-beta.1.dmg" length="2000" type="application/octet-stream" sparkle:edSignature="BBBB"/>
    </item>
  </channel>
</rss>
```

- [ ] **Step 2: Write the failing test `scripts/tests/appcast_finalizer_test.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

APPCAST="$WORK/appcast.xml"
cp "$SCRIPTS/tests/fixtures/appcast-input.xml" "$APPCAST"

xpath() {
  xmllint --xpath "$1" "$APPCAST"
}

swift "$SCRIPTS/AppcastFinalizer.swift" "$APPCAST"

assert_eq \
  "https://github.com/Samuelbrandani/launchdot/releases/download/v1.0.0/Launchdot-1.0.0.dmg" \
  "$(xpath 'string(//item[1]/enclosure/@url)')" \
  "stable item points at its release asset"
assert_eq \
  "https://github.com/Samuelbrandani/launchdot/releases/download/v1.1.0-beta.1/Launchdot-1.1.0-beta.1.dmg" \
  "$(xpath 'string(//item[2]/enclosure/@url)')" \
  "beta item points at its release asset"
assert_eq "0" "$(xpath 'count(//item[1]/*[local-name()="channel"])')" "stable item has no channel"
assert_eq "beta" "$(xpath 'string(//item[2]/*[local-name()="channel"])')" "beta item is on the beta channel"

swift "$SCRIPTS/AppcastFinalizer.swift" "$APPCAST"
assert_eq "1" "$(xpath 'count(//item[2]/*[local-name()="channel"])')" "finalizer is idempotent"

finish appcast_finalizer_test
```

- [ ] **Step 3: Run it to verify it fails**

Run: `chmod +x scripts/tests/appcast_finalizer_test.sh && bash scripts/tests/appcast_finalizer_test.sh 2>&1 | tail -3`
Expected: failure from `swift`, `error: no such file or directory: '.../scripts/AppcastFinalizer.swift'` (or similar), exit non-zero.

- [ ] **Step 4: Create `scripts/AppcastFinalizer.swift`**

```swift
import Foundation

let releaseBaseURL = "https://github.com/Samuelbrandani/launchdot/releases/download"
let betaChannelName = "beta"
let channelElementName = "sparkle:channel"
let archivePattern = try NSRegularExpression(pattern: #"^Launchdot-(.+)\.dmg$"#)

func version(fromArchive fileName: String) -> String? {
    let range = NSRange(fileName.startIndex..., in: fileName)
    guard let match = archivePattern.firstMatch(in: fileName, range: range),
          let versionRange = Range(match.range(at: 1), in: fileName) else {
        return nil
    }
    return String(fileName[versionRange])
}

func finalize(item: XMLElement) {
    guard let enclosure = item.elements(forName: "enclosure").first,
          let urlAttribute = enclosure.attribute(forName: "url"),
          let rawURL = urlAttribute.stringValue,
          let fileName = rawURL.split(separator: "/").last.map(String.init),
          let version = version(fromArchive: fileName) else {
        return
    }
    urlAttribute.stringValue = "\(releaseBaseURL)/v\(version)/\(fileName)"
    guard version.contains("-"), item.elements(forName: channelElementName).isEmpty else {
        return
    }
    item.addChild(XMLElement(name: channelElementName, stringValue: betaChannelName))
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: AppcastFinalizer.swift <appcast.xml>\n".utf8))
    exit(64)
}

let appcastURL = URL(fileURLWithPath: CommandLine.arguments[1])
let document = try XMLDocument(contentsOf: appcastURL, options: [.nodePreserveWhitespace])
let items = document.rootElement()?.elements(forName: "channel").first?.elements(forName: "item") ?? []
items.forEach(finalize(item:))
try document.xmlData(options: [.nodePrettyPrint]).write(to: appcastURL)
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `bash scripts/tests/appcast_finalizer_test.sh`
Expected: `PASS appcast_finalizer_test (5 assertions)`.

- [ ] **Step 6: Create `scripts/generate-appcast.sh`**

The private key comes from `SPARKLE_ED_PRIVATE_KEY`, is written to a 0600 temp file for `generate_appcast --ed-key-file`, and is deleted on exit. `--maximum-deltas 0` disables delta updates (the archives are DMGs). `--embed-release-notes` picks up `Launchdot-<version>.md` files placed next to each archive. The last check fails when any item lacks `sparkle:edSignature`, which is what `generate_appcast` produces when the key does not match the app's `SUPublicEDKey`.

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

[[ $# -eq 1 ]] || fail "usage: generate-appcast.sh <archives-dir>"
ARCHIVES_DIR="$1"
[[ -d "$ARCHIVES_DIR" ]] || fail "archives directory not found: $ARCHIVES_DIR"
require_env SPARKLE_ED_PRIVATE_KEY

ROOT="$(repo_root)"
KEY_FILE="$(mktemp)"
trap 'rm -f "$KEY_FILE"' EXIT

locate_sparkle_bin() {
  local candidate
  for candidate in "${SPARKLE_BIN:-}" "$ROOT/build/SourcePackages/artifacts/sparkle/Sparkle/bin"; do
    if [[ -n "$candidate" && -x "$candidate/generate_appcast" ]]; then
      printf '%s\n' "$candidate"
      return
    fi
  done
  fail "generate_appcast not found; build once with release.sh or set SPARKLE_BIN"
}

SPARKLE_TOOLS="$(locate_sparkle_bin)"
printf '%s' "$SPARKLE_ED_PRIVATE_KEY" > "$KEY_FILE"

log "generating appcast from $ARCHIVES_DIR"
"$SPARKLE_TOOLS/generate_appcast" \
  --ed-key-file "$KEY_FILE" \
  --maximum-deltas 0 \
  --embed-release-notes \
  "$ARCHIVES_DIR"

swift "$ROOT/scripts/AppcastFinalizer.swift" "$ARCHIVES_DIR/appcast.xml"

UNSIGNED="$(xmllint --xpath 'count(//item/enclosure[not(@*[local-name()="edSignature"])])' "$ARCHIVES_DIR/appcast.xml")"
[[ "$UNSIGNED" == "0" ]] || fail "$UNSIGNED appcast item(s) lack sparkle:edSignature; SUPublicEDKey in the app must match SPARKLE_ED_PRIVATE_KEY"
log "appcast ready: $ARCHIVES_DIR/appcast.xml"
```

- [ ] **Step 7: Confirm the Sparkle tool flags on the pinned version**

Run: `build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast --help 2>&1 | grep -E -- "--ed-key-file|--maximum-deltas|--embed-release-notes|--download-url-prefix"`
Expected: the three flags used above are listed. If `--ed-key-file` is missing, the pinned Sparkle is too old: raise `from:` in `project.yml` (Task 2) to the latest 2.x release.

- [ ] **Step 8: Try it locally with the DMG from Task 8**

```bash
mkdir -p build/appcast-test
cp build/release/Launchdot-*.dmg build/appcast-test/
KEY_FILE="$(mktemp)"
build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x "$KEY_FILE"
SPARKLE_ED_PRIVATE_KEY="$(cat "$KEY_FILE")" scripts/generate-appcast.sh build/appcast-test
rm -f "$KEY_FILE"
xmllint --xpath 'string(//item[1]/enclosure/@url)' build/appcast-test/appcast.xml
```
Expected: the printed URL starts with `https://github.com/Samuelbrandani/launchdot/releases/download/v0.0.0-dev/` (a dev DMG; this only proves the pipeline wiring). Delete `build/appcast-test` afterwards.

- [ ] **Step 9: Lint and commit**

Run: `chmod +x scripts/generate-appcast.sh && shellcheck scripts/generate-appcast.sh scripts/tests/appcast_finalizer_test.sh`
Expected: no output.

```bash
git add scripts/AppcastFinalizer.swift scripts/generate-appcast.sh scripts/tests/appcast_finalizer_test.sh scripts/tests/fixtures
git commit -m "feat(release): generate the Sparkle appcast with a beta channel"
```

---

### Task 10: Homebrew cask template and the tap repository

**Files:**
- Create: `Casks/launchdot.rb`
- Create: `scripts/render-cask.sh`
- Create: `scripts/tests/render_cask_test.sh`

- [ ] **Step 1: Create the template `Casks/launchdot.rb`**

`@VERSION@` and `@SHA256@` are replaced by `scripts/render-cask.sh` on each stable release. `auto_updates true` tells Homebrew that Sparkle keeps the app current, so `brew upgrade` skips it unless `--greedy` is used.

```ruby
cask "launchdot" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/Samuelbrandani/launchdot/releases/download/v#{version}/Launchdot-#{version}.dmg"
  name "Launchdot"
  desc "Run your app without opening an IDE: a dot on the screen edge that runs, reloads and manages emulators"
  homepage "https://github.com/Samuelbrandani/launchdot"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "Launchdot.app"

  uninstall quit: "com.samuelbrandani.launchdot"

  zap trash: [
    "~/.local/bin/launchdot",
    "~/Library/Application Support/Launchdot",
    "~/Library/Caches/com.samuelbrandani.launchdot",
    "~/Library/HTTPStorages/com.samuelbrandani.launchdot",
    "~/Library/Logs/Launchdot",
    "~/Library/Preferences/com.samuelbrandani.launchdot.plist",
    "~/Library/Saved Application State/com.samuelbrandani.launchdot.savedState",
  ]
end
```

- [ ] **Step 2: Write the failing test `scripts/tests/render_cask_test.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

SHA="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
"$SCRIPTS/render-cask.sh" 1.2.3 "$SHA" > "$WORK/launchdot.rb"

assert_eq 'version "1.2.3"' "$(grep -E '^  version ' "$WORK/launchdot.rb" | sed 's/^  //')" "version is substituted"
assert_eq "sha256 \"$SHA\"" "$(grep -E '^  sha256 ' "$WORK/launchdot.rb" | sed 's/^  //')" "sha256 is substituted"
assert_eq "0" "$(grep -c '@' "$WORK/launchdot.rb" || true)" "no template tokens remain"
assert_eq "Syntax OK" "$(ruby -c "$WORK/launchdot.rb")" "rendered cask is valid Ruby"
assert_eq "1" "$(grep -c 'depends_on macos: ">= :sonoma"' "$WORK/launchdot.rb")" "macOS requirement is present"
assert_fails "malformed sha256 is rejected" "$SCRIPTS/render-cask.sh" 1.2.3 not-a-sha
assert_fails "beta versions are rejected" "$SCRIPTS/render-cask.sh" 1.2.3-beta.1 "$SHA"

finish render_cask_test
```

- [ ] **Step 3: Run it to verify it fails**

Run: `chmod +x scripts/tests/render_cask_test.sh && bash scripts/tests/render_cask_test.sh`
Expected: FAIL, `.../scripts/render-cask.sh: No such file or directory`.

- [ ] **Step 4: Create `scripts/render-cask.sh`**

```bash
#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

[[ $# -eq 2 ]] || fail "usage: render-cask.sh <version> <sha256>"
VERSION="$1"
SHA256="$2"

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "only stable versions go into the cask: $VERSION"
[[ "$SHA256" =~ ^[0-9a-f]{64}$ ]] || fail "sha256 must be 64 lowercase hex characters"

sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$SHA256/" "$(repo_root)/Casks/launchdot.rb"
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `chmod +x scripts/render-cask.sh && bash scripts/tests/render_cask_test.sh`
Expected: `PASS render_cask_test (7 assertions)`.

- [ ] **Step 6: Create the tap repository (one time)**

```bash
gh repo create Samuelbrandani/homebrew-launchdot --public --description "Homebrew tap for Launchdot"
TAP_DIR="$(mktemp -d)"
git clone https://github.com/Samuelbrandani/homebrew-launchdot.git "$TAP_DIR"
cd "$TAP_DIR"
mkdir -p Casks
printf '# homebrew-launchdot\n\n```\nbrew install --cask samuelbrandani/launchdot/launchdot\n```\n' > README.md
touch Casks/.gitkeep
git add README.md Casks/.gitkeep
git commit -m "chore: initialize tap"
git push origin HEAD:main
```
Expected: `✓ Created repository Samuelbrandani/homebrew-launchdot on GitHub`, and the push creates `main`. The first stable release writes `Casks/launchdot.rb`.

- [ ] **Step 7: Create the fine-grained token for the cask bump**

In GitHub: Settings > Developer settings > Personal access tokens > Fine-grained tokens > Generate. Repository access: only `Samuelbrandani/homebrew-launchdot`; permission: Contents read and write; expiration one year. Then:

```bash
gh secret set HOMEBREW_TAP_TOKEN --repo Samuelbrandani/launchdot
```
Paste the token at the prompt. Expected: `✓ Set Actions secret HOMEBREW_TAP_TOKEN for Samuelbrandani/launchdot`.

- [ ] **Step 8: Lint and commit**

Run: `shellcheck scripts/render-cask.sh scripts/tests/render_cask_test.sh`
Expected: no output.

```bash
git add Casks scripts/render-cask.sh scripts/tests/render_cask_test.sh
git commit -m "feat(release): add Homebrew cask template and renderer"
```

---

### Task 11: GitHub Actions workflows

**Files:**
- Create: `.github/workflows/release.yml`
- Create: `.github/workflows/release-dry-run.yml`

- [ ] **Step 1: Create `.github/workflows/release-dry-run.yml`**

```yaml
name: Release dry run

on:
  pull_request:
    paths:
      - "scripts/**"
      - "project.yml"
      - "Package.swift"
      - "Design/**"
      - "Casks/**"
      - "Sources/App/**"
      - ".github/workflows/release*.yml"

jobs:
  dry-run:
    runs-on: macos-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0

      - name: Install tooling
        run: brew install xcodegen librsvg shellcheck

      - name: Lint shell scripts
        run: shellcheck scripts/*.sh scripts/lib/*.sh scripts/ci/*.sh scripts/tests/*.sh

      - name: Run script tests
        run: scripts/tests/run-all.sh

      - name: Unsigned build and DMG
        run: scripts/release.sh --dry-run

      - name: Assert the DMG contents
        run: |
          source build/release/release.env
          scripts/verify-dmg.sh "$DMG_PATH"
```

- [ ] **Step 2: Create `.github/workflows/release.yml`**

The release is created as a draft and published only after the appcast is generated and signed, so a missing or wrong `SPARKLE_ED_PRIVATE_KEY` never leaves a public release without an appcast item. Every step can be re-run: an existing release gets the new DMG with `--clobber` instead of a second `gh release create`, and the `gh-pages` and tap commits are skipped when nothing changed. `GITHUB_REF_NAME` is the pushed tag, which `scripts/version.sh` uses when several release tags point at one commit.

```yaml
name: Release

on:
  push:
    tags:
      - "v*"

permissions:
  contents: write

concurrency:
  group: release
  cancel-in-progress: false

jobs:
  release:
    runs-on: macos-latest
    timeout-minutes: 60
    env:
      NOTARY_PROFILE: launchdot-notary
      DEVELOPER_ID_IDENTITY: ${{ vars.DEVELOPER_ID_IDENTITY }}
      APPLE_TEAM_ID: ${{ vars.APPLE_TEAM_ID }}
      GH_TOKEN: ${{ github.token }}
      LAUNCHDOT_SCAN_BUDGET_MS: "12"
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0

      - uses: actions/checkout@v4
        with:
          ref: gh-pages
          path: pages

      - name: Install tooling
        run: brew install xcodegen

      - name: Run package tests
        run: swift test

      - name: Prepare signing keychain and notary profile
        env:
          CERTIFICATE_P12_BASE64: ${{ secrets.DEVELOPER_ID_CERT_P12 }}
          CERTIFICATE_PASSWORD: ${{ secrets.DEVELOPER_ID_CERT_PASSWORD }}
          ASC_KEY_P8: ${{ secrets.ASC_API_KEY_P8 }}
          ASC_KEY_ID: ${{ secrets.ASC_API_KEY_ID }}
          ASC_ISSUER_ID: ${{ secrets.ASC_API_ISSUER_ID }}
        run: |
          keychain_password="$(openssl rand -base64 24)"
          echo "::add-mask::$keychain_password"
          export KEYCHAIN_PASSWORD="$keychain_password"
          export KEYCHAIN_PATH="$RUNNER_TEMP/launchdot-signing.keychain-db"
          echo "KEYCHAIN_PATH=$KEYCHAIN_PATH" >> "$GITHUB_ENV"
          scripts/ci/import-certificate.sh
          scripts/ci/store-notary-profile.sh

      - name: Build, sign and notarize
        run: scripts/release.sh

      - name: Export release variables
        run: cat build/release/release.env >> "$GITHUB_ENV"

      - name: Create the draft GitHub release
        run: |
          if gh release view "$GITHUB_REF_NAME" >/dev/null 2>&1; then
            gh release upload "$GITHUB_REF_NAME" "$DMG_PATH" --clobber
          elif [[ "$CHANNEL" == "beta" ]]; then
            gh release create "$GITHUB_REF_NAME" "$DMG_PATH" --title "Launchdot $MARKETING_VERSION" --generate-notes --draft --prerelease
          else
            gh release create "$GITHUB_REF_NAME" "$DMG_PATH" --title "Launchdot $MARKETING_VERSION" --generate-notes --draft
          fi

      - name: Generate the appcast
        env:
          SPARKLE_ED_PRIVATE_KEY: ${{ secrets.SPARKLE_ED_PRIVATE_KEY }}
        run: |
          mkdir -p appcast-work
          if [[ -f pages/appcast.xml ]]; then
            cp pages/appcast.xml appcast-work/appcast.xml
          fi
          cp "$DMG_PATH" appcast-work/
          for tag in $(gh release list --limit 20 --json tagName --jq '.[].tagName'); do
            gh release download "$tag" --pattern 'Launchdot-*.dmg' --dir appcast-work --skip-existing
          done
          gh release view "$GITHUB_REF_NAME" --json body --jq .body > "appcast-work/Launchdot-$MARKETING_VERSION.md"
          scripts/generate-appcast.sh appcast-work

      - name: Publish the GitHub release
        run: |
          if [[ "$CHANNEL" == "beta" ]]; then
            gh release edit "$GITHUB_REF_NAME" --draft=false --prerelease
          else
            gh release edit "$GITHUB_REF_NAME" --draft=false
          fi

      - name: Publish the appcast to GitHub Pages
        run: |
          cp appcast-work/appcast.xml pages/appcast.xml
          cd pages
          git config user.name "github-actions[bot]"
          git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
          git add appcast.xml
          git diff --cached --quiet || git commit -m "chore(appcast): publish $GITHUB_REF_NAME"
          git push origin gh-pages

      - name: Check out the Homebrew tap
        if: env.CHANNEL == 'stable'
        uses: actions/checkout@v4
        with:
          repository: Samuelbrandani/homebrew-launchdot
          token: ${{ secrets.HOMEBREW_TAP_TOKEN }}
          path: tap

      - name: Bump the cask
        if: env.CHANNEL == 'stable'
        run: |
          mkdir -p tap/Casks
          scripts/render-cask.sh "$MARKETING_VERSION" "$DMG_SHA256" > tap/Casks/launchdot.rb
          cd tap
          git config user.name "github-actions[bot]"
          git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
          git add Casks/launchdot.rb
          git diff --cached --quiet || git commit -m "chore: launchdot $MARKETING_VERSION"
          git push

      - name: Remove the signing keychain
        if: always() && env.KEYCHAIN_PATH != ''
        run: security delete-keychain "$KEYCHAIN_PATH" || true
```

- [ ] **Step 3: Validate the YAML**

Run: `ruby -ryaml -e 'ARGV.each { |f| YAML.load_file(f); puts "ok #{f}" }' .github/workflows/release.yml .github/workflows/release-dry-run.yml`
Expected:
```
ok .github/workflows/release.yml
ok .github/workflows/release-dry-run.yml
```

- [ ] **Step 4: Create the `gh-pages` branch (one time)**

```bash
PAGES_DIR="$(mktemp -d)"
git clone https://github.com/Samuelbrandani/launchdot.git "$PAGES_DIR"
cd "$PAGES_DIR"
git checkout --orphan gh-pages
git rm -rf . >/dev/null 2>&1 || true
touch .nojekyll
printf '<!doctype html><title>Launchdot</title><p>Update feed for <a href="https://github.com/Samuelbrandani/launchdot">Launchdot</a>.</p>\n' > index.html
git add .nojekyll index.html
git commit -m "chore: initialize pages"
git push origin gh-pages
gh api -X POST repos/Samuelbrandani/launchdot/pages -f 'source[branch]=gh-pages' -f 'source[path]=/'
```
Expected: the `gh api` call returns JSON containing `"html_url": "https://samuelbrandani.github.io/launchdot/"` (HTTP 201). If Pages is already enabled it returns 409; then run `gh api -X PUT repos/Samuelbrandani/launchdot/pages -f 'source[branch]=gh-pages' -f 'source[path]=/'`.

- [ ] **Step 5: Set the repository variables**

```bash
gh variable set APPLE_TEAM_ID --repo Samuelbrandani/launchdot --body "<10-character team id from developer.apple.com/account>"
gh variable set DEVELOPER_ID_IDENTITY --repo Samuelbrandani/launchdot --body "Developer ID Application: <Name> (<TEAMID>)"
```
Expected: `✓ Created variable ...` for each. Replace the angle-bracket values with your own; they are visible in workflow logs, which is fine for these two.

- [ ] **Step 6: Commit**

```bash
git add .github/workflows/release.yml .github/workflows/release-dry-run.yml
git commit -m "ci(release): add tag release workflow and PR dry run"
```

---

### Task 12: Documentation, final checks and a beta rehearsal

**Files:**
- Create: `docs/releasing.md`
- Modify: `README.md`

- [ ] **Step 1: Create `docs/releasing.md`**

````markdown
# Releasing Launchdot

A release is a git tag. Pushing `v1.2.0` (stable) or `v1.3.0-beta.1` (beta) runs `.github/workflows/release.yml`, which builds, signs, notarizes, publishes the DMG, updates the Sparkle appcast and, for stable tags only, bumps the Homebrew cask.

## Tags and channels

| Tag | Channel | GitHub release | Appcast item | Cask bump |
|---|---|---|---|---|
| `v1.2.0` | stable | release | default channel | yes |
| `v1.3.0-beta.1`, `v1.3.0-rc.1` | beta | pre-release | `<sparkle:channel>beta</sparkle:channel>` | no |

Tags must match `^v[0-9]+\.[0-9]+\.[0-9]+(-(beta|rc)\.[0-9]+)?$`; `scripts/version.sh` rejects anything else. `MARKETING_VERSION` is the tag without the `v`. `CURRENT_PROJECT_VERSION` (`CFBundleVersion`, the appcast `sparkle:version` and Sparkle's only comparison key) is `commits * 100 + rank`, where `commits` is the number of commits in the tagged commit's history and `rank` is `N` for `beta.N` (1 to 49), `50 + N` for `rc.N` (1 to 48), `99` for a stable tag and `0` for an untagged dev build. Tagging one commit `v0.1.0-beta.1`, `v0.1.0-rc.1` and then `v0.1.0` yields build numbers ending in 01, 51 and 99 (1201, 1251 and 1299 on the 12th commit), so a promotion on the same commit still moves forward and Sparkle offers it.

When several release tags point at one commit, `scripts/version.sh` builds the tag in `GITHUB_REF_NAME` (set by Actions to the pushed tag). Locally, with no `GITHUB_REF_NAME`, it refuses to guess: run `GITHUB_REF_NAME=v0.1.0 scripts/version.sh`.

Users on the Stable channel see stable items. Users on Beta see stable and beta items (`allowedChannels(for:)` returns `["beta"]`, and items without a channel are always visible).

## Cutting a release

```bash
git checkout main && git pull origin main
git tag v1.2.0
git push origin v1.2.0
```

Watch the run: `gh run watch`. When it ends, check:

1. The GitHub release has `Launchdot-1.2.0.dmg`.
2. `curl -s https://samuelbrandani.github.io/launchdot/appcast.xml` shows the new item with an `sparkle:edSignature`.
3. `brew update && brew info --cask samuelbrandani/launchdot/launchdot` shows the new version (stable only).

## Required secrets and variables

Set them under Settings > Secrets and variables > Actions of `Samuelbrandani/launchdot`.

| Name | Kind | What it is |
|---|---|---|
| `DEVELOPER_ID_CERT_P12` | secret | Base64 of the exported `.p12` holding the "Developer ID Application" certificate and its private key: `base64 -i cert.p12 \| pbcopy` |
| `DEVELOPER_ID_CERT_PASSWORD` | secret | Password chosen when exporting the `.p12` |
| `ASC_API_KEY_P8` | secret | Full text of the App Store Connect API key file `AuthKey_XXXXXXXXXX.p8` (Developer access is enough for notarization) |
| `ASC_API_KEY_ID` | secret | Key ID of that API key |
| `ASC_API_ISSUER_ID` | secret | Issuer ID shown on the App Store Connect keys page |
| `SPARKLE_ED_PRIVATE_KEY` | secret | Output of `generate_keys -x <file>`; matches `SUPublicEDKey` in `project.yml` |
| `HOMEBREW_TAP_TOKEN` | secret | Fine-grained PAT with Contents read/write on `Samuelbrandani/homebrew-launchdot` only |
| `DEVELOPER_ID_IDENTITY` | variable | Full certificate name, for example `Developer ID Application: Name (TEAMID)` |
| `APPLE_TEAM_ID` | variable | 10-character team id |

`GITHUB_TOKEN` (automatic) creates the release and pushes `gh-pages`. The temporary keychain password is generated per run and masked; nothing else is stored.

Nothing secret is ever committed. The Sparkle public key and the team id are not secrets.

## One-time setup

1. **Developer ID certificate.** developer.apple.com > Certificates > create "Developer ID Application". Install it in Keychain Access, export certificate plus private key as `.p12` (include the chain), then upload it as `DEVELOPER_ID_CERT_P12`.
2. **Notary API key.** App Store Connect > Users and Access > Integrations > App Store Connect API > generate a key. Download the `.p8` once.
3. **Sparkle keys.** `build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys` stores the private key in the login keychain and prints the public key; `generate_keys -x file` exports it. Put the public key in `project.yml` (`SPARKLE_PUBLIC_ED_KEY`), the private key in `SPARKLE_ED_PRIVATE_KEY`, and keep a backup in the password manager. If the private key is lost, installed copies cannot be updated: they would need a manual reinstall carrying a new public key.
4. **GitHub Pages.** The `gh-pages` branch serves the appcast at `https://samuelbrandani.github.io/launchdot/appcast.xml` (the `SUFeedURL` baked into the app).
5. **Homebrew tap.** `Samuelbrandani/homebrew-launchdot` exists; the first stable release writes `Casks/launchdot.rb` into it.

## Local dry run

No credentials needed:

```bash
brew install xcodegen librsvg shellcheck
scripts/release.sh --dry-run
scripts/verify-dmg.sh build/release/Launchdot-*.dmg
scripts/tests/run-all.sh
```

The dry run builds an unsigned archive, checks the Info.plist keys (feed URL, public key, version numbers), builds the DMG without Finder styling and asserts that it mounts with `Launchdot.app` and the `Applications` symlink. The same steps run on every pull request that touches release files (`release-dry-run.yml`).

## What the real run adds

`scripts/release.sh` without `--dry-run`: Developer ID export, re-signing of the embedded CLI (`Contents/Helpers/launchdot`, built by Plan 08) and then the app with the hardened runtime and a secure timestamp, `codesign --verify --deep --strict`, hardened runtime and entitlement checks (hardened runtime on, no sandbox, no entitlements, the embedded CLI at `Contents/Helpers/launchdot` signed with the hardened runtime and a secure timestamp), `notarytool submit --wait` plus `stapler staple` for the app, the styled DMG, `codesign` of the DMG, `notarytool` plus `stapler` for the DMG, and `verify-dmg.sh --signed` (`stapler validate`, `spctl --assess`).

The app is not sandboxed on purpose: Launchdot spawns the user's `flutter`, `adb`, `emulator` and `xcrun`, reads project folders anywhere on disk and scans the process table. Hardened runtime has no restriction on launching child processes.

## Sparkle signatures by hand

To sign an archive without the workflow: `build/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update Launchdot-1.2.0.dmg` prints `sparkle:edSignature` and `length` for an appcast item. `generate_appcast` does this for every archive in the directory, so the manual path is only a fallback.

## Re-running a failed release

The workflow creates the GitHub release as a draft, generates and signs the appcast, publishes the release, then pushes the appcast and the cask. Every step can be repeated: a re-run uploads the new DMG over the draft's asset (`--clobber`) instead of creating the release again, and the `gh-pages` and tap commits are skipped when nothing changed. After fixing the cause (for example a `SPARKLE_ED_PRIVATE_KEY` that does not match `SUPublicEDKey`), use "Re-run all jobs" on the failed run.

## Rolling back a bad release

1. `gh release delete v1.2.0 --yes --cleanup-tag` removes the release and the tag.
2. Remove its `<item>` from `appcast.xml` on `gh-pages` and push.
3. Revert the cask commit in `Samuelbrandani/homebrew-launchdot`.
4. Ship the fix as the next patch tag. Sparkle only moves forward, so never reuse a version number.

## Troubleshooting

- `errSecInternalComponent` during signing: the key partition list was not set, so `codesign` prompts for keychain access. `scripts/ci/import-certificate.sh` sets it; check the certificate was exported with its private key.
- Notarization `Invalid`: `scripts/notarize.sh` prints the notary log. Usual causes are an unsigned nested binary or a missing secure timestamp (`--timestamp` is in `OTHER_CODE_SIGN_FLAGS`).
- Finder layout skipped in CI: the log shows "Finder layout failed". The DMG is still valid, only unstyled; macOS runners sometimes deny Finder automation.
- Appcast item missing channel: run `swift scripts/AppcastFinalizer.swift <appcast.xml>`; it is idempotent.
````

- [ ] **Step 2: Add an install section to `README.md`**

Append at the end of the file:

````markdown

## Install

```bash
brew install --cask samuelbrandani/launchdot/launchdot
```

Or download the latest DMG from the [releases page](https://github.com/Samuelbrandani/launchdot/releases/latest). Launchdot updates itself (Settings > Updates, with Stable and Beta channels). Release process: [docs/releasing.md](docs/releasing.md).
````

- [ ] **Step 3: Run every check once**

Run:
```bash
shellcheck scripts/*.sh scripts/lib/*.sh scripts/ci/*.sh scripts/tests/*.sh
scripts/tests/run-all.sh
scripts/release.sh --dry-run 2>&1 | tail -2
swift test 2>&1 | tail -3
```
Expected: shellcheck silent; the test runner prints `PASS appcast_finalizer_test (5 assertions)`, `PASS dmg_test (3 assertions)`, `PASS icon_test (12 assertions)`, `PASS notarize_test (6 assertions)`, `PASS release_test (6 assertions)`, `PASS render_cask_test (7 assertions)`, `PASS version_test (23 assertions)`; the dry run ends with `==> dry run complete: ...Launchdot-...dmg`; `swift test` reports `0 failures`.

- [ ] **Step 4: Commit and open the PR**

```bash
git add docs/releasing.md README.md
git commit -m "docs(release): document secrets, setup and the release process"
sed -i '' 's/| \[written\](2026-12-01-12-distribution.md) |/| done |/' docs/superpowers/plans/2026-12-01-roadmap.md
grep -n "^| 12 " docs/superpowers/plans/2026-12-01-roadmap.md
git add docs/superpowers/plans/2026-12-01-roadmap.md
git commit -m "docs: mark plan 12 as done"
git push -u origin HEAD
gh pr create --title "feat(release): distribution, notarization and Sparkle updates" --body "Plan 12: signing and hardened runtime, DMG with hdiutil, notarization, Sparkle 2 with stable and beta channels, release workflow on v* tags, Homebrew cask, PR dry run."
```
Expected: the roadmap row `| 12 | Distribution: … | 04, 10 | done |` is printed before the push, and the `Release dry run` check goes green on the PR. The dry run verifies that `SUPublicEDKey` is not empty, so Task 4 Step 6 (the owner's Sparkle key) must be done first; until then the check fails with `Info.plist key SUPublicEDKey is empty` and the roadmap row stays `written`.

- [ ] **Step 5: Rehearse with a beta tag after the PR is merged**

```bash
git checkout main && git pull origin main
git tag v0.1.0-beta.1
git push origin v0.1.0-beta.1
gh run watch
```
Expected: the Release workflow succeeds; the GitHub release `v0.1.0-beta.1` is marked pre-release with `Launchdot-0.1.0-beta.1.dmg`; the appcast shows one item containing `<sparkle:channel>beta</sparkle:channel>`; the tap is untouched.

Then check the artifact on a clean Mac (or a fresh user account): download the DMG from the release, open it, drag to Applications, launch. Expected: no Gatekeeper warning; Settings > Updates > Beta > "Check for Updates…" reports the app is up to date.

- [ ] **Step 6: Rehearse a stable release and the update path**

Tag `v0.1.0`, wait for the run, then on the Mac that has `0.1.0-beta.1` installed on the Beta channel run "Check for Updates…". Expected: Sparkle offers `0.1.0` (build number `commits * 100 + 99`, above the beta's `commits * 100 + 1` even on the same commit), installs it, relaunches; `brew install --cask samuelbrandani/launchdot/launchdot` on another machine installs `0.1.0`.

---

## Self-review

**Spec coverage (§10, §3.7, §4.5):** Developer ID signed notarized DMG on GitHub Releases: Tasks 2, 6, 7, 8, 11. Homebrew cask with tap: Task 10 (template, `depends_on macos: ">= :sonoma"`, `zap`), bump in Task 11. Sparkle with appcast on GitHub Pages and stable/beta channels: Tasks 3, 4, 9, 11. Pipeline on tag `v*` with build, test, sign, notarize, DMG, appcast, cask bump: Task 11 (`swift test` is the test step). App icon from the identity: Task 5. Auto-update channel preference (§4.5): owned by Plan 10 (`UpdatePreferences.channel`), verified and mapped to Sparkle channels in Task 3, Sparkle controls added to Plan 10's Updates tab in Task 4. Versioning from tags: Task 1. Secrets doc: Task 12. CI-safe dry run asserting the DMG contents: Tasks 8 and 11. Shellcheck in CI: Task 11.

**Placeholder scan:** The cask file contains the render tokens `@VERSION@` and `@SHA256@` by design (filled by `render-cask.sh`, tested). `Step 5` of Task 11 asks the engineer to substitute their own team id and certificate name, which only they hold. No TBD or deferred code.

**Type and name consistency:** `UpdateChannel` and `UpdatePreferences.channel` (Plan 10, verified in Task 3), `sparkleChannels` and `betaSparkleChannelName` (Task 3) match their uses in `SparkleDelegate` and Plan 10's `UpdatesSettingsView` as extended in Task 4; `SettingsDependencies.updates` and `ChromeAssembly`'s `updates:` parameter (Task 4) are the only edits to Plan 10 types. `UpdateControlling` members (`canCheckForUpdates`, `automaticallyChecksForUpdates`, `checkForUpdates()`) match the controller and the view. Script names match across tasks and workflows (`release.sh`, `build-dmg.sh`, `verify-dmg.sh`, `notarize.sh`, `generate-appcast.sh`, `render-cask.sh`, `render-assets.sh`, `ci/import-certificate.sh`, `ci/store-notary-profile.sh`). `release.env` keys (`MARKETING_VERSION`, `BUILD_NUMBER`, `CHANNEL`, `DMG_PATH`, `DMG_SHA256`) are written in Task 8 and read in Task 11. The channel name `beta` appears in Swift (`UpdateChannel.betaSparkleChannelName`), in the finalizer (`betaChannelName`) and `common.sh` (`BETA_CHANNEL_NAME`, kept for scripts that need it).
