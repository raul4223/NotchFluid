#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="build/NotchFluid.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/NotchFluid "$APP/Contents/MacOS/NotchFluid"
mkdir -p "$APP/Contents/Resources/agents"
cp Resources/agents/*.png "$APP/Contents/Resources/agents/"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon/NotchFluid.icns "$APP/Contents/Resources/NotchFluid.icns"
clang -dynamiclib -fobjc-arc -framework Foundation MediaBridge/nf_media.m -o "$APP/Contents/Resources/libnf_media.dylib"
cp MediaBridge/run.pl "$APP/Contents/Resources/run.pl"
codesign --force --deep --sign - "$APP"
echo "OK -> $APP"
