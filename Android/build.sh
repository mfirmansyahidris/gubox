#!/bin/zsh
# Builds the phone's guBOX app with the Android SDK's own tools, without Gradle.
#   Android/build.sh [output.apk]
# KEYSTORE, KEY_ALIAS and KEY_PASSWORD choose the signing key (default: the SDK's debug key,
# which also makes a debuggable app).
set -e
cd "${0:A:h}"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
TOOLS="$SDK/build-tools/36.0.0"
PLATFORM="$SDK/platforms/android-36/android.jar"
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
export PATH="$JAVA_HOME/bin:$PATH"
VERSION="${VERSION:-0.1.0}"
OUT="${1:-../build/android-app/guBOX.apk}"
[[ "$OUT" = /* ]] || OUT="$PWD/$OUT"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/classes" "${OUT:h}"

DEBUG=()
[[ -n "$KEYSTORE" ]] || DEBUG=(--debug-mode)
"$TOOLS/aapt2" compile --dir res -o "$WORK/res.zip"
"$TOOLS/aapt2" link -o "$WORK/app.apk" -I "$PLATFORM" --manifest AndroidManifest.xml --java "$WORK/gen" \
    --min-sdk-version 29 --target-sdk-version 35 --version-code "${VERSION_CODE:-1}" --version-name "$VERSION" $DEBUG "$WORK/res.zip"
javac -nowarn --release 11 -cp "${PLATFORM}:libs/zxing-core-3.5.0.jar" -d "$WORK/classes" src/**/*.java "$WORK"/gen/**/*.java 2> "$WORK/log" || { cat "$WORK/log"; exit 1; }
# R8 leaves out the kinds of barcodes that aren't used.
java -cp "$TOOLS/lib/d8.jar" com.android.tools.r8.R8 --release --min-api 29 --lib "$PLATFORM" --pg-conf keep.pro \
    --output "$WORK" "$WORK"/classes/**/*.class libs/zxing-core-3.5.0.jar 2> "$WORK/log" || { cat "$WORK/log"; exit 1; }
(cd "$WORK" && zip -q app.apk classes.dex)
"$TOOLS/zipalign" -f 4 "$WORK/app.apk" "$WORK/aligned.apk"
"$TOOLS/apksigner" sign --ks "${KEYSTORE:-$HOME/.android/debug.keystore}" --ks-key-alias "${KEY_ALIAS:-androiddebugkey}" \
    --ks-pass "pass:${KEY_PASSWORD:-android}" --out "$OUT" "$WORK/aligned.apk"
rm -f "$OUT.idsig"
echo "$OUT ($(($(stat -f %z "$OUT") / 1024)) KB)"
