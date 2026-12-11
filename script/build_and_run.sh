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
swift build -c "$CONFIG" --product "$APP_NAME"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
# Only after a good build: ask a running copy to quit normally, so it can still ask about unsaved edits.
# If it stays open (the user cancelled that question), stop here instead of killing it.
if pgrep -x "$APP_NAME" >/dev/null; then
  /usr/bin/osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for _ in $(seq 20); do pgrep -x "$APP_NAME" >/dev/null || break; sleep 0.5; done
  if pgrep -x "$APP_NAME" >/dev/null; then echo "$APP_NAME is still running (unsaved changes?). Quit it, then run this script again." >&2; exit 1; fi
fi
VERSION="$(/usr/bin/plutil -extract version raw -o - "$ROOT/package.json")"
# Shown in Settings so testers can say which build they used; "-dirty" marks uncommitted edits to tracked files.
BUILD="$(git -C "$ROOT" rev-parse --short=7 HEAD 2>/dev/null || echo unknown)"
if [[ "$BUILD" != unknown && -n "$(git -C "$ROOT" status --porcelain --untracked-files=no)" ]]; then BUILD="$BUILD-dirty"; fi
# Replaces only the bundle this script builds, in this repository's dist folder (Package.swift marks the repository root).
if [[ ! -f "$ROOT/Package.swift" || "$APP" != "$ROOT/dist/$APP_NAME.app" ]]; then echo "Refusing to replace $APP" >&2; exit 1; fi
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BIN_DIR/$APP_NAME" "$CONTENTS/MacOS/$APP_NAME"
chmod +x "$CONTENTS/MacOS/$APP_NAME"
RESOURCE_BUNDLE="$BIN_DIR/Purrtion_PurrtionCore.bundle"
if [[ ! -d "$RESOURCE_BUNDLE" ]]; then echo "Missing SwiftPM resource bundle: $RESOURCE_BUNDLE" >&2; exit 1; fi
cp -R "$RESOURCE_BUNDLE" "$CONTENTS/Resources/"
ICON="$ROOT/brand/Purrtion.icns"
if [[ ! -f "$ICON" ]]; then echo "Missing app icon: $ICON" >&2; exit 1; fi
cp "$ICON" "$CONTENTS/Resources/Purrtion.icns"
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
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
/usr/bin/plutil -lint "$CONTENTS/Info.plist"
# Local development signature only; not a Developer ID or notarized distribution.
/usr/bin/codesign --force --sign - --timestamp=none "$APP"
echo "Built $APP"
case "$MODE" in
  --build-only) ;;
  --debug) /usr/bin/lldb -- "$CONTENTS/MacOS/$APP_NAME" ;;
  --verify) /usr/bin/open -n "$APP"; sleep 2; pgrep -x "$APP_NAME" >/dev/null; echo "Purrtion process is running." ;;
  --logs) /usr/bin/open -n "$APP"; /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\"" ;;
  run) /usr/bin/open -n "$APP" ;;
esac
