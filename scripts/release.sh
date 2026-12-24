#!/bin/bash
# Builds build/Ember-<version>.dmg, signed and approved by Apple, ready to share.
#
# Needs a "Developer ID Application" certificate in the keychain, and Apple credentials saved once
# with: xcrun notarytool store-credentials ember
#
# --unsigned makes the disk image without either, to test it on this Mac.
set -euo pipefail
cd "$(dirname "$0")/.."

unsigned=false
[ "${1:-}" = --unsigned ] && unsigned=true

if ! $unsigned; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')"
    [ -n "$SIGN_IDENTITY" ] || { echo "No Developer ID Application certificate in the keychain." >&2; exit 1; }
    xcrun notarytool history --keychain-profile ember >/dev/null 2>&1 ||
        { echo "No working Apple credentials. Run: xcrun notarytool store-credentials ember" >&2; exit 1; }
    export SIGN_IDENTITY
fi

./scripts/build-app.sh

version="$(plutil -extract CFBundleShortVersionString raw build/Ember.app/Contents/Info.plist)"
dmg="build/Ember-$version.dmg"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp -R build/Ember.app "$stage/"
ln -s /Applications "$stage/Applications"
rm -f "$dmg"
hdiutil create -quiet -volname Ember -srcfolder "$stage" -format UDZO "$dmg"

if ! $unsigned; then
    codesign --timestamp --sign "$SIGN_IDENTITY" "$dmg"
    xcrun notarytool submit "$dmg" --keychain-profile ember --wait
    xcrun stapler staple "$dmg"
    spctl --assess --type open --context context:primary-signature --verbose "$dmg"
fi
echo "Built $dmg"
