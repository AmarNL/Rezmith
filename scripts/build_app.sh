#!/bin/bash
# Builds Rezmith.app (GUI + bundled `rezmith` command-line tool) into ./build
set -euo pipefail
cd "$(dirname "$0")/.."
# Usage: build_app.sh [release|debug] [--universal]
CONFIG="${1:-release}"
ARCHS=()
if [[ "${2:-}" == "--universal" ]]; then ARCHS=(--arch arm64 --arch x86_64); fi

swift build -c "$CONFIG" ${ARCHS[@]+"${ARCHS[@]}"} --product RezmithApp
swift build -c "$CONFIG" ${ARCHS[@]+"${ARCHS[@]}"} --product rezmith
BIN="$(swift build -c "$CONFIG" ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)"

APP="build/Rezmith.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/RezmithApp" "$APP/Contents/MacOS/RezmithApp"
cp "$BIN/rezmith" "$APP/Contents/MacOS/rezmith"

# Icon
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET"
swift scripts/make_icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

VERSION="${VERSION:-1.0.0}"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Rezmith</string>
  <key>CFBundleDisplayName</key><string>Rezmith</string>
  <key>CFBundleExecutable</key><string>RezmithApp</string>
  <key>CFBundleIdentifier</key><string>com.amarrassam.Rezmith</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHumanReadableCopyright</key><string>Made by Amar Rassam</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Windows Executable</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>CFBundleTypeExtensions</key>
      <array><string>exe</string><string>dll</string><string>mui</string><string>scr</string><string>cpl</string><string>ocx</string><string>sys</string><string>drv</string><string>ax</string><string>efi</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Compiled Resource File</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Default</string>
      <key>CFBundleTypeExtensions</key><array><string>res</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Resource Script</string>
      <key>CFBundleTypeRole</key><string>Editor</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>CFBundleTypeExtensions</key><array><string>rc</string><string>rc2</string><string>dlg</string></array>
    </dict>
    <dict>
      <key>CFBundleTypeName</key><string>Any File</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>None</string>
      <key>LSItemContentTypes</key><array><string>public.data</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP"
