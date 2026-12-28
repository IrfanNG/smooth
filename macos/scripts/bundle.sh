#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Smooth"
BUILD_CONFIG="${1:-release}"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
DMG_PATH="$DIST_DIR/Smooth-macOS.dmg"

cd "$ROOT_DIR"

echo "Building $APP_NAME ($BUILD_CONFIG)..."
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  swift build -c "$BUILD_CONFIG" --arch arm64 --arch x86_64
  BIN_DIR="$(swift build -c "$BUILD_CONFIG" --arch arm64 --arch x86_64 --show-bin-path)"
else
  swift build -c "$BUILD_CONFIG"
  BIN_DIR="$(swift build -c "$BUILD_CONFIG" --show-bin-path)"
fi
BIN_PATH="$BIN_DIR/$APP_NAME"

if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# Ad-hoc sign so macOS Gatekeeper / local execution works smoothly without Apple Developer ID
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_BUNDLE" || true
fi

echo "Created app bundle: $APP_BUNDLE"

if command -v hdiutil >/dev/null 2>&1; then
  rm -f "$DMG_PATH"
  STAGING="$(mktemp -d)"
  cp -R "$APP_BUNDLE" "$STAGING/"
  ln -s /Applications "$STAGING/Applications"
  hdiutil create -volname "Smooth for macOS" -srcfolder "$STAGING" -ov -format UDZO "$DMG_PATH"
  rm -rf "$STAGING"
  echo "Created DMG: $DMG_PATH"
fi
