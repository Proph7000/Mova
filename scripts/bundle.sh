#!/usr/bin/env bash
# Builds Mova.app (release), assembles the bundle, and ad-hoc code-signs it so
# macOS can attach the Accessibility (TCC) permission to a stable identity.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Mova.app"

# Plain swiftc instead of `swift build`: there are no dependencies, and SwiftPM
# from the Command Line Tools (no Xcode) can fail to link the manifest.
echo "▸ swiftc (release)"
mkdir -p "$ROOT/build"
BIN="$ROOT/build/Mova.bin"
find "$ROOT/Sources/Mova" -name '*.swift' -print0 | xargs -0 swiftc \
    -O -whole-module-optimization -swift-version 5 -parse-as-library \
    -module-name Mova -target "$(uname -m)-apple-macosx14.0" -o "$BIN"

echo "▸ assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mv "$BIN" "$APP/Contents/MacOS/Mova"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Stable self-signed identity keeps the Accessibility (TCC) grant across
# rebuilds. Falls back to ad-hoc if the identity isn't installed.
SIGN_ID="${MOVA_SIGN_ID:-Mova Self-Signed}"
if security find-identity -p codesigning 2>/dev/null | grep -q "$SIGN_ID"; then
    echo "▸ codesign ($SIGN_ID)"
    codesign --force --sign "$SIGN_ID" "$APP"
else
    echo "▸ codesign (ad-hoc fallback — '$SIGN_ID' not installed)"
    codesign --force --sign - "$APP"
fi

echo "✓ Built $APP"

if [[ "${1:-}" == "--zip" ]]; then
    rm -f "$ROOT/build/Mova.zip"
    ditto -c -k --keepParent "$APP" "$ROOT/build/Mova.zip"
    echo "✓ Packed $ROOT/build/Mova.zip"
fi

if [[ "${1:-}" == "--run" ]]; then
    echo "▸ launching"
    open "$APP"
fi
