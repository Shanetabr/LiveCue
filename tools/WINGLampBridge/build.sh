#!/bin/sh
# Builds the Intel + Apple Silicon bridge and its menu bar app (macOS 11+) and packages them as
# dist/WINGLampBridge.zip inside this folder, ready to copy to the audio MacBook.
# Self-contained: works from a copy of this folder alone, without the rest of LiveCue.
set -e
cd "$(dirname "$0")"
OUT=dist/WINGLampBridge
APP="$OUT/WING Lamp Bridge.app"
rm -rf "$OUT" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
CFLAGS="-O2 -Wall -Wno-deprecated-declarations -arch arm64 -arch x86_64 -mmacosx-version-min=11.0"
clang $CFLAGS -framework CoreFoundation -framework CoreMIDI bridge.c -o "$APP/Contents/Resources/wing-lamp-bridge"
clang $CFLAGS -fobjc-arc -framework Cocoa app/main.m -o "$APP/Contents/MacOS/WING Lamp Bridge"
cp app/Info.plist "$APP/Contents/Info.plist"
xattr -cr "$APP"
codesign --force -s - "$APP/Contents/Resources/wing-lamp-bridge"
codesign --force -s - "$APP"
cp "Test Lamp Flash.command" README.md "$OUT/"
chmod +x "$OUT"/*.command
(cd dist && rm -f WINGLampBridge.zip && ditto -c -k --norsrc --noextattr --keepParent WINGLampBridge WINGLampBridge.zip)
echo "Built $(pwd)/dist/WINGLampBridge.zip"
