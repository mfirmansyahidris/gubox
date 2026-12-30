#!/usr/bin/env bash
# Builds guBOX in release mode and assembles one signed app, with a small app per feature
# inside it:
#
#   guBOX.app                 dashboard (runs only while open)
#     Contents/Library/LoginItems/
#       guBOX Menu Bar.app    menu bar feature (keeps running)
#       guBOX Scroll.app      scroll direction feature (keeps running)
#       guBOX Notch.app       notch panel with a terminal (keeps running)
#       guBOX Voice.app       microphone for the user's voice only (keeps running), with
#                             its driver, guBOX Mic
#       guBOX Android.app     a connected phone in Finder (keeps running)
#
# In <output-dir>/dist: gubox-<version>.dmg to download, gubox.rb (the Homebrew cask for
# that DMG) and gubox-<version>.zip for the dashboard's updates.
#
# Usage: Scripts/bundle-app.sh [output-dir]
#   FEATURES="menubar scroll notch voice android"  which features to put in (default: all)
#   SIGN_IDENTITY="name"             code signing certificate (default: ad-hoc). Releases
#                                    must all use the same one: macOS ties Accessibility
#                                    and Screen Recording access to it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${1:-$ROOT/build}"
BUNDLE_ID="${BUNDLE_ID:-io.github.mfirmansyahidris.gubox}"
VERSION="${VERSION:-0.7.1}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
# Where the dashboard looks for new releases, and the public key they are signed with
# (made by Scripts/release-key.swift). Without the key the build never updates itself.
UPDATE_FEED="${UPDATE_FEED:-https://github.com/mfirmansyahidris/gubox/releases/latest/download/update.json}"
UPDATE_KEY="${UPDATE_KEY:-$(cat "$ROOT/Support/update-key.pub" 2>/dev/null || true)}"
# The Firebase Realtime Database where phone and Mac find each other on different networks.
# Kept out of Git; without it the phone app works on the same network only.
MEETING_URL="${MEETING_URL:-$(cat "$ROOT/Support/meeting-url" 2>/dev/null || true)}"
[ -n "$MEETING_URL" ] || echo "No Support/meeting-url: the phone app will work on the same network only" >&2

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
        -e "s|\$(MEETING_URL)|$MEETING_URL|" \
        "$ROOT/Support/Info.plist" > "$app/Contents/Info.plist"
    # macOS's mark on downloads can't be taken off a read-only file.
    chmod -R u+w "$app"
}

FEATURES="${FEATURES:-menubar scroll notch voice android}"
DIST="$OUT_DIR/dist"
APP="$OUT_DIR/guBOX.app"
mkdir -p "$OUT_DIR" "$DIST"

# add_feature <app name> <executable> <bundle id>: signed first, as part of guBOX around it
add_feature() {
    local app="$APP/Contents/Library/LoginItems/$1.app"
    make_app "$app" "$2" "$3" "$1" true
    if [ "$2" = GuBoxVoice ]; then add_voice "$app/Contents/Resources"; fi
    # gubox://alert links, for alerts from other apps.
    if [ "$2" = GuBoxNotch ]; then
        plutil -insert CFBundleURLTypes -json '[{"CFBundleURLName":"guBOX alert","CFBundleURLSchemes":["gubox"]}]' "$app/Contents/Info.plist"
    fi
    codesign --force --sign "$SIGN_IDENTITY" "$app" >/dev/null
}

# add_voice <resources>: the models, and the driver that VoiceDriver installs
add_voice() {
    local driver="$1/guBOX Mic.driver"
    cp -R "$ROOT/Support/Voice/"*.mlmodelc "$1/"
    mkdir -p "$driver/Contents/MacOS"
    cp "$ROOT/Sources/GuBoxMic/Info.plist" "$driver/Contents/"
    clang -O2 -Wall -bundle -fvisibility=hidden -arch arm64 -mmacosx-version-min=14.0 \
        "$ROOT/Sources/GuBoxMic/driver.c" -framework CoreAudio -framework CoreFoundation \
        -o "$driver/Contents/MacOS/guBOX Mic"
    codesign --force --sign "$SIGN_IDENTITY" "$driver" >/dev/null
}

# guBOX was called Lookout: remove those builds, or `make install` would copy them too.
rm -rf "$OUT_DIR"/Lookout*.app

rm -rf "$APP"
make_app "$APP" GuBox "$BUNDLE_ID" guBOX false
for feature in $FEATURES; do
    case "$feature" in
        menubar) add_feature "guBOX Menu Bar" GuBoxBar "$BUNDLE_ID.bar" ;;
        scroll) add_feature "guBOX Scroll" GuBoxScroll "$BUNDLE_ID.scroll" ;;
        notch) add_feature "guBOX Notch" GuBoxNotch "$BUNDLE_ID.notch" ;;
        voice) add_feature "guBOX Voice" GuBoxVoice "$BUNDLE_ID.voice" ;;
        android) add_feature "guBOX Android" GuBoxAndroid "$BUNDLE_ID.android" ;;
        *) echo "Unknown feature: $feature" >&2; exit 1 ;;
    esac
done
# The MCP server, which agents start on their own.
cp "$BIN_DIR/GuBoxMCP" "$APP/Contents/MacOS/"
codesign --force --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID.mcp" "$APP/Contents/MacOS/GuBoxMCP" >/dev/null
codesign --force --sign "$SIGN_IDENTITY" "$APP" >/dev/null
codesign --verify --strict --deep "$APP"
rm -f "$DIST/gubox-$VERSION.zip"
ditto -c -k --keepParent "$APP" "$DIST/gubox-$VERSION.zip"
echo "Built $APP"

DMG="$DIST/gubox-$VERSION.dmg"
CONTENTS="$(mktemp -d)"
trap 'rm -rf "$CONTENTS"' EXIT
ditto "$APP" "$CONTENTS/guBOX.app"
ln -s /Applications "$CONTENTS/Applications"
hdiutil create -quiet -ov -volname guBOX -srcfolder "$CONTENTS" -fs HFS+ -format ULFO "$DMG"
sed -e "s/VERSION_HERE/$VERSION/" -e "s/SHA256_HERE/$(shasum -a 256 "$DMG" | cut -d' ' -f1)/" \
    "$ROOT/Packaging/gubox.rb" > "$DIST/gubox.rb"
echo "Built $DMG"
