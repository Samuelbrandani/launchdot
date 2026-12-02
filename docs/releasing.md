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
