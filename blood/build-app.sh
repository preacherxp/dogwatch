#!/bin/sh
# Builds blood/out/Dogwatch.app. Nothing is installed or replaced.
set -eu
cd "$(dirname "$0")"
PATH="$HOME/.blood/bin:$PATH"
blood build --release app -o out/dogwatch
app=out/Dogwatch.app/Contents
mkdir -p "$app/MacOS" "$app/Resources"
rm -f "$app/MacOS/Dogwatch" # a new file, so a copy that is running is not disturbed
cp out/dogwatch "$app/MacOS/Dogwatch"
cp ../Support/AppIcon.icns "$app/Resources/AppIcon.icns"
cp ../Support/Info.plist "$app/Info.plist"
# Ad hoc: seals the bundle, but is not a Developer ID signature.
codesign --force --sign - out/Dogwatch.app
echo "Built: $PWD/out/Dogwatch.app"
