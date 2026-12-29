#!/bin/bash
# Builds SideKeys, installs it in ~/Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")"

if ! xcode-select -p >/dev/null 2>&1; then
  echo "Apple's Command Line Tools are needed. Run: xcode-select --install"
  echo "When that finishes, run this script again."
  exit 1
fi

BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT
APP="$BUILD/SideKeys.app"
DEST="$HOME/Applications/SideKeys.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$HOME/Applications"
cp AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.sidekeys</string>
  <key>CFBundleName</key><string>SideKeys</string>
  <key>CFBundleExecutable</key><string>SideKeys</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

echo "Compiling..."
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
  main.swift -o "$APP/Contents/MacOS/SideKeys"

# "-" signs for this Mac only. To keep the permission across rebuilds, set
# SIGN_IDENTITY to the name of a code signing certificate in your keychain.
codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"

if pkill -x SideKeys 2>/dev/null; then sleep 1; fi
rm -rf "$DEST"
mv "$APP" "$DEST"
open "$DEST"
echo "Installed. Look for the mouse icon in your menu bar."
