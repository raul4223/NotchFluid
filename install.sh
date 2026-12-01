#!/bin/bash
# Compila e instala o NotchFluid em /Applications (aparece no Launchpad/Aplicativos e no Spotlight).
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
pkill -x NotchFluid 2>/dev/null || true
sleep 0.5
rm -rf /Applications/NotchFluid.app
ditto build/NotchFluid.app /Applications/NotchFluid.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/NotchFluid.app
touch /Applications/NotchFluid.app
open /Applications/NotchFluid.app
echo "Instalado em /Applications/NotchFluid.app"
