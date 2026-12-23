#!/usr/bin/env bash
# Builds guBOX in release mode and assembles one signed app per installable part,
# side by side, plus a zip of each for its Homebrew cask:
#
#   guBOX.app            dashboard (cask gubox; runs only while open)
#   guBOX Menu Bar.app   menu bar feature (cask gubox-menubar; always running)
#   guBOX Scroll.app     scroll direction feature (cask gubox-scroll; always running)
#   guBOX Notch.app      notch panel with a terminal (cask gubox-notch; always running)
#
# Each feature is installed on its own; the dashboard shows only the ones it finds.
#
# Usage: Scripts/bundle-app.sh [output-dir]
#   FEATURES="menubar scroll notch"  which feature apps to build (default: all)
#   SIGN_IDENTITY="name"             code signing certificate (default: ad-hoc). Releases
#                                    must all use the same one: macOS ties Accessibility
#                                    and Screen Recording access to it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${1:-$ROOT/build}"
BUNDLE_ID="${BUNDLE_ID:-io.github.mfirmansyahidris.gubox}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
# Where the dashboard looks for new releases, and the public key they are signed with
# (made by Scripts/release-key.swift). Without the key the build never updates itself.
UPDATE_FEED="${UPDATE_FEED:-https://github.com/mfirmansyahidris/lookout/releases/latest/download/update.json}"
UPDATE_KEY="${UPDATE_KEY:-$(cat "$ROOT/Support/update-key.pub" 2>/dev/null || true)}"

cd "$ROOT"
swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

# make_app <path.app> <executable> <bundle id> <display name> <true|false: no Dock icon>
make_app() {
    local app="$1" executable="$2" id="$3" name="$4" ui_element="$5"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp "$BIN_DIR/$executable" "$app/Contents/MacOS/$executable"
    cp "$ROOT/Support/AppIcon.icns" "$app/Contents/Resources/"

    # SwiftPM resource bundles (localized strings), looked up from Contents/Resources.
    for bundle in "$BIN_DIR"/GuBox_*.bundle; do
        [ -e "$bundle" ] && cp -R "$bundle" "$app/Contents/Resources/"
    done

    sed -e "s/\$(EXECUTABLE)/$executable/" \
        -e "s/\$(BUNDLE_ID)/$id/" \
        -e "s/\$(NAME)/$name/" \
        -e "s/\$(UI_ELEMENT)/$ui_element/" \
        -e "s/\$(VERSION)/$VERSION/" \
        -e "s/\$(BUILD_NUMBER)/$BUILD_NUMBER/" \
        -e "s|\$(UPDATE_FEED)|$UPDATE_FEED|" \
        -e "s|\$(UPDATE_KEY)|$UPDATE_KEY|" \
        "$ROOT/Support/Info.plist" > "$app/Contents/Info.plist"
}

FEATURES="${FEATURES:-menubar scroll notch}"
DIST="$OUT_DIR/dist"
mkdir -p "$OUT_DIR" "$DIST"

# bundle <app name> <executable> <bundle id> <true|false: no Dock icon> <cask>
bundle() {
    local name="$1" executable="$2" id="$3" ui_element="$4" cask="$5"
    local app="$OUT_DIR/$name.app"
    rm -rf "$app"
    make_app "$app" "$executable" "$id" "$name" "$ui_element"
    codesign --force --sign "$SIGN_IDENTITY" "$app" >/dev/null
    rm -f "$DIST/$cask-$VERSION.zip"
    ditto -c -k --keepParent "$app" "$DIST/$cask-$VERSION.zip"
    echo "Built $app ($cask)"
}

# guBOX was called Lookout: remove those builds, or `make install` would copy them too.
rm -rf "$OUT_DIR"/Lookout*.app

bundle "guBOX" GuBox "$BUNDLE_ID" false gubox
for feature in $FEATURES; do
    case "$feature" in
        menubar) bundle "guBOX Menu Bar" GuBoxBar "$BUNDLE_ID.bar" true gubox-menubar ;;
        scroll) bundle "guBOX Scroll" GuBoxScroll "$BUNDLE_ID.scroll" true gubox-scroll ;;
        notch) bundle "guBOX Notch" GuBoxNotch "$BUNDLE_ID.notch" true gubox-notch ;;
        *) echo "Unknown feature: $feature" >&2; exit 1 ;;
    esac
done

( cd "$DIST" && shasum -a 256 ./*.zip > SHA256SUMS )
