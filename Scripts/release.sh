#!/usr/bin/env bash
# Builds a release: the DMG to download, and what the dashboard updates from, which is
# every app's zip plus update.json (the version, what's new and each zip's SHA-256) and its
# signature.
#
# Usage: Scripts/release.sh <version> <notes file>
#   <notes file>          what's new, one line per change; shown in the dashboard
#   RELEASE_KEY=<file>    private key from Scripts/release-key.swift (default: ~/.gubox/release.key)
#   SIGN_IDENTITY="name"  code signing certificate, the same one for every release
#   OUT_DIR=<folder>      default: build
#
# Then publish every file in <OUT_DIR>/release as assets of a GitHub release tagged v<version>,
# and put <OUT_DIR>/dist/gubox.rb in the Homebrew tap as Casks/gubox.rb.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ $# -eq 2 ] || { echo "Usage: Scripts/release.sh <version> <notes file>" >&2; exit 1; }
export VERSION="$1"
NOTES="$2"
RELEASE_KEY="${RELEASE_KEY:-$HOME/.gubox/release.key}"
OUT_DIR="${OUT_DIR:-$ROOT/build}"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo "Not a version: $VERSION" >&2; exit 1; }
[ -r "$NOTES" ] || { echo "Cannot read $NOTES" >&2; exit 1; }
[ -r "$RELEASE_KEY" ] || { echo "No release key at $RELEASE_KEY" >&2; exit 1; }
UPDATE_KEY="${UPDATE_KEY:-$(cat "$ROOT/Support/update-key.pub")}"
export UPDATE_KEY

"$ROOT/Scripts/bundle-app.sh" "$OUT_DIR"

RELEASE="$OUT_DIR/release"
rm -rf "$RELEASE"
mkdir -p "$RELEASE"
cp "$OUT_DIR"/dist/*-"$VERSION".{zip,dmg} "$RELEASE/"

plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"; }
json() { /usr/bin/python3 -c 'import json, sys; print(json.dumps(sys.stdin.read()), end="")'; }

apps=""
for part in gubox:guBOX "gubox-menubar:guBOX Menu Bar" "gubox-scroll:guBOX Scroll" "gubox-notch:guBOX Notch"; do
    zip="${part%%:*}-$VERSION.zip"
    app="${part#*:}.app"
    [ -f "$RELEASE/$zip" ] || { echo "Missing $zip" >&2; exit 1; }
    apps+="${apps:+,}
    {\"bundleID\": \"$(plist "$OUT_DIR/$app" CFBundleIdentifier)\", \"name\": \"$app\", \"file\": \"$zip\", \"size\": $(stat -f %z "$RELEASE/$zip"), \"sha256\": \"$(shasum -a 256 "$RELEASE/$zip" | cut -d' ' -f1)\"}"
done

notes=""
while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] && notes+="${notes:+, }$(printf %s "$line" | json)"
done < "$NOTES"

cat > "$RELEASE/update.json" <<JSON
{
  "version": "$VERSION",
  "minimumSystem": "$(plist "$OUT_DIR/guBOX.app" LSMinimumSystemVersion)",
  "notes": [$notes],
  "apps": [$apps
  ]
}
JSON

# The key must be the one built into the apps, or no installed copy would accept this release.
signed_with="$(swift "$ROOT/Scripts/release-key.swift" sign "$RELEASE_KEY" "$RELEASE/update.json")"
[ "$signed_with" = "$UPDATE_KEY" ] || { echo "$RELEASE_KEY does not match the public key in the apps" >&2; exit 1; }
echo "Ready to publish as v$VERSION: $RELEASE (cask for the tap: $OUT_DIR/dist/gubox.rb)"
