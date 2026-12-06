#!/bin/sh
# Regenerates app/AppIcon.icns from app/make-icon.m. Only needed when the icon design changes.
set -e
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
clang -fobjc-arc -framework Cocoa make-icon.m -o "$T/make-icon"
"$T/make-icon" "$T/AppIcon.iconset"
iconutil -c icns "$T/AppIcon.iconset" -o AppIcon.icns
mkdir -p ../dist && cp "$T/AppIcon.iconset/icon_512x512@2x.png" ../dist/icon-preview.png
echo "Wrote app/AppIcon.icns"
