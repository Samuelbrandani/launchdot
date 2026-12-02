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
  [[ -n "$(plist_value SUFeedURL)" ]] || fail "Info.plist key SUFeedURL is empty"
  if [[ -z "$(plist_value SUPublicEDKey)" ]]; then
    if [[ "$DRY_RUN" == true ]]; then
      log "warning: Info.plist key SUPublicEDKey is empty; see Task 4 Step 6 of the distribution plan"
    else
      fail "Info.plist key SUPublicEDKey is empty; see Task 4 Step 6 of the distribution plan"
    fi
  fi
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
