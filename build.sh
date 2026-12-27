#!/bin/zsh
set -euo pipefail
setopt NULL_GLOB

PROJ="$(cd "$(dirname "$0")" && pwd)"
APP="$PROJ/Veil.app"
TMP_BIN_DIR="$PROJ/.build_tmp"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$TMP_BIN_DIR"
cp "$PROJ/Info.plist" "$APP/Contents/Info.plist"
cp "$PROJ/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$APP/Contents/Resources"/*.lproj
cp -R "$PROJ/Resources"/*.lproj "$APP/Contents/Resources/"

SOURCES=(
  "$PROJ/Sources/Localization.swift"
  "$PROJ/Sources/HotKeyManager.swift"
  "$PROJ/Sources/UpdateChecker.swift"
  "$PROJ/Sources/VeilController.swift"
  "$PROJ/Sources/VeilApp.swift"
)

COMMON_FLAGS=(
  -O -parse-as-library
  -framework AppKit
  -framework SwiftUI
  -framework CoreGraphics
  -framework Carbon
)

echo "Building arm64 (Apple Silicon, macOS 12+)..."
swiftc "${COMMON_FLAGS[@]}" -target arm64-apple-macos12.0 "${SOURCES[@]}" -o "$TMP_BIN_DIR/Veil-arm64"

echo "Building x86_64 (Intel Mac, macOS 12+)..."
swiftc "${COMMON_FLAGS[@]}" -target x86_64-apple-macos12.0 "${SOURCES[@]}" -o "$TMP_BIN_DIR/Veil-x86_64"

echo "Merging Universal Binary..."
xcrun lipo -create "$TMP_BIN_DIR/Veil-arm64" "$TMP_BIN_DIR/Veil-x86_64" -output "$APP/Contents/MacOS/Veil"
rm -rf "$TMP_BIN_DIR"

codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"
xcrun lipo -info "$APP/Contents/MacOS/Veil"
echo "UNIVERSAL MAC BUILD OK: $APP"
