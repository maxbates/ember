#!/bin/bash
# Builds build/Ember.app. Needs only the Xcode command line tools.
# Set SIGN_IDENTITY to sign for distribution; without it the app is only for this Mac.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin="$(swift build -c release --show-bin-path)"
"$bin/EmberCheck"

app=build/Ember.app
rm -rf "$app" build/Ember.iconset
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Ember" "$app/Contents/MacOS/Ember"
swift scripts/make-icon.swift build/Ember.iconset
iconutil -c icns build/Ember.iconset -o "$app/Contents/Resources/Ember.icns"
rm -rf build/Ember.iconset

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.github.maxbates.ember</string>
    <key>CFBundleName</key><string>Ember</string>
    <key>CFBundleExecutable</key><string>Ember</string>
    <key>CFBundleIconFile</key><string>Ember</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>4.1</string>
    <key>CFBundleVersion</key><string>17</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSLocationUsageDescription</key><string>Ember uses your location to work out when the sun rises and sets. It stays on this Mac.</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
identity="${SIGN_IDENTITY:--}"
stamp=--timestamp
[ "$identity" = - ] && stamp=--timestamp=none
# Apple requires the hardened runtime. Local builds use it too, so they behave the same.
entitlements="$(mktemp)"
trap 'rm -f "$entitlements"' EXIT
cat > "$entitlements" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.personal-information.location</key><true/></dict></plist>
PLIST
codesign --force --options runtime "$stamp" --entitlements "$entitlements" --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app"
