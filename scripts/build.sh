#!/usr/bin/env bash
set -euo pipefail

APP_NAME="cc-limit-bar"
BUNDLE_ID="${BUNDLE_ID:-io.github.cc-limit-bar}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

INSTALL=false
OPEN_APP=false
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=true ;;
    --open) OPEN_APP=true ;;
  esac
done

echo "==> Building $APP_NAME.app ..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cat << PLIST > "$APP_BUNDLE/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST

swiftc "$ROOT_DIR/Sources/main.swift" \
  -parse-as-library \
  -O \
  -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "==> Built: $APP_BUNDLE"

if [ "$INSTALL" = true ]; then
  killall "$APP_NAME" 2>/dev/null || true
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"
  echo "==> Installed to /Applications/$APP_NAME.app"
  if [ "$OPEN_APP" = true ]; then
    open "/Applications/$APP_NAME.app"
  fi
elif [ "$OPEN_APP" = true ]; then
  killall "$APP_NAME" 2>/dev/null || true
  open "$APP_BUNDLE"
fi