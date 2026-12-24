#!/bin/bash
# SPDX-License-Identifier: MIT
# Build SmartPaste.app from the SwiftPM package.
# Requirements: macOS 14+ with Command Line Tools (swift). No Xcode required.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${CONFIG:-release}"
APP_NAME="SmartPaste"
# Keep the original bundle ID so macOS permissions and existing history survive the rename.
BUNDLE_ID="app.clipcat"
VERSION="1.1.0"
BUILD_NUMBER="2"

echo "==> Building SmartPaste ($CONFIG)…"
swift build -c "$CONFIG" --product SmartPaste
swift build -c "$CONFIG" --product ClipCatOCRTool
swift build -c "$CONFIG" --product ClipCatTranslateTool

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN="$BIN_DIR/SmartPaste"

DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"

rm -rf "$APP" "$DIST/ClipCat.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers"

cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp "$BIN_DIR/ClipCatOCRTool" "$APP/Contents/Helpers/ClipCatOCRTool"
cp "$BIN_DIR/ClipCatTranslateTool" "$APP/Contents/Helpers/ClipCatTranslateTool"

# App icon (generated from code, reproducible; source is scripts/make-icon.swift)
ICON="$ROOT/Resources/AppIcon.icns"
if [ ! -f "$ICON" ] || [ "$ROOT/scripts/make-icon.swift" -nt "$ICON" ]; then
  mkdir -p "$ROOT/Resources"
  echo "==> Generating app icon…"
  swift "$ROOT/scripts/make-icon.swift" "$ICON"
fi
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>$APP_NAME</string>
	<key>CFBundleIdentifier</key>
	<string>$BUNDLE_ID</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>$APP_NAME</string>
	<key>CFBundleDisplayName</key>
	<string>$APP_NAME</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>$VERSION</string>
	<key>CFBundleVersion</key>
	<string>$BUILD_NUMBER</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHumanReadableCopyright</key>
	<string>Copyright © 2026 SmartPaste contributors. MIT License.</string>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
PLIST

# Code signature (required on Apple Silicon). Defaults to ad-hoc "-";
# set SIGN_IDENTITY to a local/Developer ID identity for stable TCC permissions across rebuilds.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
codesign --force --sign "$SIGN_IDENTITY" "$APP/Contents/Helpers/ClipCatOCRTool" >/dev/null
codesign --force --sign "$SIGN_IDENTITY" "$APP/Contents/Helpers/ClipCatTranslateTool" >/dev/null
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP" >/dev/null

echo "==> Built $APP"
du -sh "$APP"
