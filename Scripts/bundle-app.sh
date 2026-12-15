#!/usr/bin/env bash
# Builds Lookout in release mode and assembles a signed Lookout.app:
#
#   Lookout.app                                  dashboard (runs only while open)
#   └─ Contents/Library/LoginItems/LookoutBar.app menu bar helper (always running)
#
# Usage: Scripts/bundle-app.sh [output-dir]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${1:-$ROOT/build}"
BUNDLE_ID="${BUNDLE_ID:-io.github.mfirmansyahidris.lookout}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"

cd "$ROOT"
swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

# make_app <path.app> <executable> <bundle id> <display name> <true|false: no Dock icon>
make_app() {
    local app="$1" executable="$2" id="$3" name="$4" ui_element="$5"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp "$BIN_DIR/$executable" "$app/Contents/MacOS/$executable"

    # SwiftPM resource bundles (localized strings), looked up from Contents/Resources.
    for bundle in "$BIN_DIR"/*.bundle; do
        [ -e "$bundle" ] && cp -R "$bundle" "$app/Contents/Resources/"
    done

    sed -e "s/\$(EXECUTABLE)/$executable/" \
        -e "s/\$(BUNDLE_ID)/$id/" \
        -e "s/\$(NAME)/$name/" \
        -e "s/\$(UI_ELEMENT)/$ui_element/" \
        -e "s/\$(VERSION)/$VERSION/" \
        -e "s/\$(BUILD_NUMBER)/$BUILD_NUMBER/" \
        "$ROOT/Support/Info.plist" > "$app/Contents/Info.plist"
}

APP="$OUT_DIR/Lookout.app"
rm -rf "$APP"
make_app "$APP" Lookout "$BUNDLE_ID" Lookout false
make_app "$APP/Contents/Library/LoginItems/LookoutBar.app" LookoutBar "$BUNDLE_ID.bar" "Lookout Bar" true

# Ad-hoc signatures so macOS runs the bundle locally, innermost first.
# Use a Developer ID for distribution.
codesign --force --sign - "$APP/Contents/Library/LoginItems/LookoutBar.app" >/dev/null
codesign --force --sign - "$APP" >/dev/null

echo "Built $APP"
