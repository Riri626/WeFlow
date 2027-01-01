#!/usr/bin/env bash
# Builds build/WeFlow.app. Usage: scripts/build-app.sh [--install]
#   --install   copy the app to /Applications and launch it
# Env: CONFIG=debug|release (default release), WEFLOW_SIGN_IDENTITY="Apple Development: …" (optional)
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
APP="build/WeFlow.app"

echo "→ Building ($CONFIG)…"
swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

if [ ! -f Resources/AppIcon.icns ]; then
  echo "→ Drawing app icon…"
  ICONSET="build/AppIcon.iconset"
  mkdir -p build
  swift scripts/make-icon.swift "$ICONSET" >/dev/null
  iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
  rm -rf "$ICONSET"
fi

echo "→ Assembling ${APP}…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/WeFlow" "$APP/Contents/MacOS/WeFlow"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# A stable signing identity keeps macOS permissions (mic, accessibility) across rebuilds.
# Without one we fall back to ad-hoc signing, and you'll need to re-grant permissions after each rebuild.
IDENTITY="${WEFLOW_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')}"
if [ -n "$IDENTITY" ] && codesign --force --sign "$IDENTITY" --timestamp=none "$APP" 2>/dev/null; then
  echo "→ Signed with: $IDENTITY"
else
  codesign --force --sign - "$APP"
  echo "→ Signed ad-hoc (set WEFLOW_SIGN_IDENTITY to keep permissions across rebuilds)"
fi

if [ "${1:-}" = "--install" ]; then
  echo "→ Installing to /Applications…"
  pkill -x WeFlow 2>/dev/null || true
  rm -rf /Applications/WeFlow.app
  cp -R "$APP" /Applications/WeFlow.app
  open /Applications/WeFlow.app
  echo "✓ WeFlow is running — look for the waveform in your menu bar."
else
  echo "✓ Built $APP  (run: open $APP)"
fi
