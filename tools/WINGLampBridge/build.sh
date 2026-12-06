#!/bin/sh
# Builds the Intel + Apple Silicon bridge and its menu bar app (macOS 11+) and packages them as
# dist/BridgeConnector.zip inside this folder, ready to copy to the audio MacBook.
# Self-contained: works from a copy of this folder alone, without the rest of LiveCue.
set -e
cd "$(dirname "$0")"
OUT=dist/BridgeConnector
# Assemble and sign in a temporary folder: synced folders such as an iCloud Desktop add
# file attributes that make codesign refuse the bundle.
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Bridge Connector.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
CFLAGS="-O2 -Wall -Wno-deprecated-declarations -arch arm64 -arch x86_64 -mmacosx-version-min=11.0"
clang $CFLAGS -framework CoreFoundation -framework CoreMIDI bridge.c -o "$APP/Contents/Resources/wing-lamp-bridge"
clang $CFLAGS -fobjc-arc -framework Cocoa app/main.m -o "$APP/Contents/MacOS/Bridge Connector"
cp app/Info.plist "$APP/Contents/Info.plist"
cp app/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
xattr -cr "$APP"
codesign --force -s - "$APP/Contents/Resources/wing-lamp-bridge"
codesign --force -s - "$APP"
codesign --verify --deep --strict "$APP"
rm -rf "$OUT" && mkdir -p "$OUT"
ditto "$APP" "$OUT/Bridge Connector.app"
cp "Test Lamp Flash.command" README.md "$OUT/"
chmod +x "$OUT"/*.command
(cd dist && rm -f BridgeConnector.zip && ditto -c -k --norsrc --noextattr --keepParent BridgeConnector BridgeConnector.zip)
echo "Built $(pwd)/dist/BridgeConnector.zip"
