#!/bin/bash
# Builds Intent Mode. GitHub does this, see .github/workflows.
#
#   scripts/build.sh "what's new"         a build like the released one
#   scripts/build.sh --ci "what's new"    for GitHub's tests: keeps GitHub's own connection and can draw pictures
#
# Signs with INTENTMODE_SIGNING_PASSWORD, or with a random password when there is none.
# Makes in build/:  IntentMode-<version>/          the program
#                   IntentMode-<version>.tar.gz    for updates
#                   Intent-Mode-<version>.zip      for the first install
set -euo pipefail
cd "$(dirname "$0")/.."
FLAGS=()
if [ "${1:-}" = "--ci" ]; then FLAGS=(-Xswiftc -DINTENTMODE_CI); shift; fi
VER="$(tr -d ' \n' < VERSION)"
export INTENTMODE_SIGNING_PASSWORD="${INTENTMODE_SIGNING_PASSWORD:-$(openssl rand -hex 32)}"
export COPYFILE_DISABLE=1   # no hidden "._" files in the archives

sed -i '' -E "s/(static let version = )\"[^\"]*\"/\1\"$VER\"/" Sources/IntentCore/BuildInfo.swift
swift build -c release ${FLAGS[@]+"${FLAGS[@]}"}
BIN="$(swift build -c release ${FLAGS[@]+"${FLAGS[@]}"} --show-bin-path)"

OUT="build/IntentMode-$VER"
rm -rf "$OUT" "$OUT.tar.gz" "build/Intent-Mode-$VER.zip" "build/Intent Mode"
APP="$OUT/IntentScreen.app/Contents"
mkdir -p "$OUT/bin" "$OUT/Resources" "$APP/MacOS"
cp "$BIN/intentmoded" "$BIN/intentmode" "$BIN/intentguard" "$OUT/bin/"
cp "$BIN/IntentScreen" "$APP/MacOS/"
sed "s/__VERSION__/$VER/g" Resources/IntentScreen-Info.plist > "$APP/Info.plist"
cp -R Resources/intentoff Resources/launchd Resources/blocklists "$OUT/Resources/"
echo "$VER" > "$OUT/VERSION"
# Apple's chips run only signed programs. This signature says nothing about who made it.
codesign --force --sign - "$OUT/bin/"* "$OUT/IntentScreen.app"
"$OUT/bin/intentmoded" --self-test

"$OUT/bin/intentmode" public-key > "$OUT/Resources/update_pubkey.b64"
"$OUT/bin/intentmode" sign "$OUT" --version "$VER" --changelog "${1:-}"
"$OUT/bin/intentmode" verify "$OUT" --key "$OUT/Resources/update_pubkey.b64"

tar -C build -czf "$OUT.tar.gz" "IntentMode-$VER"
mkdir -p "build/Intent Mode/files"
cp Download/* "build/Intent Mode/"
cp scripts/setup.sh "build/Intent Mode/files/"
cp -R "$OUT" "build/Intent Mode/files/package"
(cd build && zip -qry "Intent-Mode-$VER.zip" "Intent Mode")
echo "Built $VER"
