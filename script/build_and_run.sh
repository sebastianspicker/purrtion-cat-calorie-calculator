#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-run}"
case "$MODE" in run|--build-only|--verify|--debug|--logs) ;; *) echo "Usage: $0 [--build-only|--verify|--debug|--logs]" >&2; exit 2;; esac
if [[ "$(uname -s)" != Darwin ]]; then echo "The SwiftUI app requires macOS 14+ and a Swift 6 toolchain. The core can be tested here with swift test." >&2; exit 1; fi
cd "$ROOT"
APP_NAME="Purrtion"
BUNDLE_ID="local.purrtion.calculator"
APP="$ROOT/dist/$APP_NAME.app"
CONTENTS="$APP/Contents"
CONFIG="${CONFIGURATION:-debug}"
if [[ "$CONFIG" != debug && "$CONFIG" != release ]]; then echo "CONFIGURATION must be debug or release" >&2; exit 2; fi
./script/sync_shared.sh
# SWIFT_BUILD_FLAGS passes extra SwiftPM options to both calls, for example "--disable-sandbox --build-system native" inside a sandbox.
read -r -a SWIFT_FLAGS <<< "${SWIFT_BUILD_FLAGS:-}"
swift build -c "$CONFIG" --product "$APP_NAME" ${SWIFT_FLAGS[@]+"${SWIFT_FLAGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path ${SWIFT_FLAGS[@]+"${SWIFT_FLAGS[@]}"})"
# Only after a good build: ask a running copy to quit normally, so it can still ask about unsaved edits.
# If it stays open (the user cancelled that question), stop here instead of killing it.
if pgrep -x "$APP_NAME" >/dev/null; then
  /usr/bin/osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for _ in $(seq 20); do pgrep -x "$APP_NAME" >/dev/null || break; sleep 0.5; done
  if pgrep -x "$APP_NAME" >/dev/null; then echo "$APP_NAME is still running (unsaved changes?). Quit it, then run this script again." >&2; exit 1; fi
fi
VERSION="$(/usr/bin/plutil -extract version raw -o - "$ROOT/package.json")"
# Shown in Settings so testers can say which build they used. "-dirty" marks uncommitted edits to anything the app is
# built from, including new files git does not track yet (SwiftPM compiles those too).
BUILD="$(git -C "$ROOT" rev-parse --short=7 HEAD 2>/dev/null || echo unknown)"
if [[ "$BUILD" != unknown && -n "$(git -C "$ROOT" status --porcelain -- Package.swift package.json apps/macos packages/swift-core shared brand script)" ]]; then BUILD="$BUILD-dirty"; fi
# One build number per commit in a full clone, so two tester builds do not share a CFBundleVersion (a shallow CI clone gives 1).
BUILD_NUMBER="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)"
RESOURCE_BUNDLE="$BIN_DIR/Purrtion_PurrtionCore.bundle"
if [[ ! -d "$RESOURCE_BUNDLE" ]]; then echo "Missing SwiftPM resource bundle: $RESOURCE_BUNDLE" >&2; exit 1; fi
ICON="$ROOT/brand/Purrtion.icns"
if [[ ! -f "$ICON" ]]; then echo "Missing app icon: $ICON" >&2; exit 1; fi
# Replaces only a bundle this script staged before. One target is allowed: dist/Purrtion.app in this repository, reached
# without a symbolic link (the delete would otherwise land in the link's target). An existing bundle must carry this
# app's identifier in its Info.plist, which is why that file is written first below.
DIST="$ROOT/dist"
if [[ ! -f "$ROOT/Package.swift" ]]; then echo "Refusing to replace $APP: $ROOT is not the Purrtion repository" >&2; exit 1; fi
if [[ -L "$DIST" || -L "$APP" ]]; then echo "Refusing to replace $APP: dist or the bundle is a symbolic link" >&2; exit 1; fi
mkdir -p "$DIST"
if [[ "$(cd "$DIST" && pwd -P)" != "$(cd "$ROOT" && pwd -P)/dist" ]]; then echo "Refusing to replace $APP: dist is not inside this repository" >&2; exit 1; fi
if [[ -e "$APP" ]]; then
  STAGED_ID="$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$APP/Contents/Info.plist" 2>/dev/null || true)"
  if [[ "$STAGED_ID" != "$BUNDLE_ID" ]]; then echo "Refusing to replace $APP: it is not a $BUNDLE_ID bundle staged by this script. Move it away, then run again." >&2; exit 1; fi
fi
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$APP_NAME</string>
<key>CFBundleDisplayName</key><string>$APP_NAME</string>
<key>CFBundleExecutable</key><string>$APP_NAME</string>
<key>CFBundleIconFile</key><string>Purrtion</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>PurrtionBuild</key><string>$BUILD</string>
<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.lifestyle</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>de</string></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
/usr/bin/plutil -lint "$CONTENTS/Info.plist"
cp "$BIN_DIR/$APP_NAME" "$CONTENTS/MacOS/$APP_NAME"
chmod +x "$CONTENTS/MacOS/$APP_NAME"
cp -R "$RESOURCE_BUNDLE" "$CONTENTS/Resources/"
cp "$ICON" "$CONTENTS/Resources/Purrtion.icns"
# Local development signature only; not a Developer ID or notarized distribution.
/usr/bin/codesign --force --sign - --timestamp=none "$APP"
# The app reads the sample plan from this bundle on another Mac, where the build folder does not exist.
# SwiftPM's older build system makes a flat resource bundle, the newer one a bundle with Contents/Resources; the app reads either.
STAGED_RESOURCES="$CONTENTS/Resources/Purrtion_PurrtionCore.bundle"
if [[ ! -f "$STAGED_RESOURCES/default-plan.json" && ! -f "$STAGED_RESOURCES/Contents/Resources/default-plan.json" ]]; then echo "The staged app lacks the sample plan" >&2; exit 1; fi
/usr/bin/codesign --verify --deep --strict "$APP"
echo "Built $APP"
case "$MODE" in
  --build-only) ;;
  --debug) /usr/bin/lldb -- "$CONTENTS/MacOS/$APP_NAME" ;;
  --verify) /usr/bin/open -n "$APP"; sleep 2; pgrep -x "$APP_NAME" >/dev/null; echo "Purrtion process is running." ;;
  --logs) /usr/bin/open -n "$APP"; /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\"" ;;
  run) /usr/bin/open -n "$APP" ;;
esac
