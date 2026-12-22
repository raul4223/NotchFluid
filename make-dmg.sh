#!/bin/bash
# Empacota build/NotchFluid.app em build/NotchFluid.dmg (abrir e arrastar para Aplicativos).
set -euo pipefail
cd "$(dirname "$0")"
APP="build/NotchFluid.app"; OUT="build/NotchFluid.dmg"; VOL="NotchFluid"
[ -d "$APP" ] || { echo "rode ./build.sh antes"; exit 1; }
[ -e "/Volumes/$VOL" ] && { echo "já existe um volume $VOL montado: ejete e rode de novo"; exit 1; }
T=$(mktemp -d); trap 'hdiutil detach "/Volumes/$VOL" -quiet 2>/dev/null || true; rm -rf "$T"' EXIT
mkdir -p "$T/src/.background"
ditto "$APP" "$T/src/NotchFluid.app"
ln -s /Applications "$T/src/Applications"
cp Resources/dmg/background.tiff "$T/src/.background/"
cp Resources/AppIcon/NotchFluid.icns "$T/src/.VolumeIcon.icns"
hdiutil create -quiet -volname "$VOL" -srcfolder "$T/src" -fs HFS+ -format UDRW "$T/rw.dmg"
hdiutil attach -quiet -nobrowse -noautoopen "$T/rw.dmg"
python3 scripts/dmg-layout.py "/Volumes/$VOL"
SetFile -a C "/Volumes/$VOL"                    # usa o .VolumeIcon.icns
sync; hdiutil detach "/Volumes/$VOL" -quiet
hdiutil convert -quiet "$T/rw.dmg" -format UDZO -imagekey zlib-level=9 -ov -o "$OUT"
hdiutil verify -quiet "$OUT"
echo "OK -> $OUT"
