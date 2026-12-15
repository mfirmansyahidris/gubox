#!/usr/bin/env bash
# Builds Lookout in release mode and wraps the binary in a signed .app bundle.
# Usage: Scripts/bundle-app.sh [output-dir]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${1:-$ROOT/build}"
APP_NAME="Lookout"
BUNDLE_ID="${BUNDLE_ID:-io.github.mfirmansyahidris.lookout}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

cd "$ROOT"
swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

APP="$OUT_DIR/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"

# SwiftPM resource bundle (localized strings). Looked up from Contents/Resources at runtime.
for bundle in "$BIN_DIR"/*.bundle; do
    [ -e "$bundle" ] && cp -R "$bundle" "$APP/Contents/Resources/"
done

sed -e "s/\$(BUNDLE_ID)/$BUNDLE_ID/" \
    -e "s/\$(VERSION)/$VERSION/" \
    -e "s/\$(BUILD_NUMBER)/$BUILD_NUMBER/" \
    "$ROOT/Support/Info.plist" > "$APP/Contents/Info.plist"

# Ad-hoc signature so macOS runs the bundle locally. Use a Developer ID for distribution.
codesign --force --sign - "$APP" >/dev/null

echo "Built $APP"
