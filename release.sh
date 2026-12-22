#!/bin/bash
# Publica uma nova versão no GitHub Releases. Os apps instalados se atualizam sozinhos.
# Uso: ./release.sh 1.2 "O que mudou nesta versão"
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${1:?informe a versão, ex.: ./release.sh 1.2 \"notas\"}"
NOTES="${2:-Melhorias e correções.}"

BUILD=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" Resources/Info.plist)
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $VERSION" Resources/Info.plist
/usr/libexec/PlistBuddy -c "Set CFBundleVersion $((BUILD + 1))" Resources/Info.plist

./build.sh
ditto -c -k --keepParent build/NotchFluid.app build/NotchFluid-new.zip
mv -f build/NotchFluid-new.zip build/NotchFluid.zip      # o atualizador do app baixa este zip: não renomear
./make-dmg.sh                                              # para quem instala pela primeira vez

git add -A
git commit -m "Versão $VERSION" || true
git tag "v$VERSION"
git push origin HEAD --tags
gh release create "v$VERSION" build/NotchFluid.dmg build/NotchFluid.zip --title "NotchFluid $VERSION" --notes "$NOTES"
echo "Publicado: v$VERSION"
