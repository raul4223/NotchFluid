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
python3 scripts/check-strings.py >/dev/null || python3 scripts/check-strings.py | grep -v sobrando      # avisa se faltar tradução
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cp Resources/AppIcon/NotchFluid.icns "$APP/Contents/Resources/NotchFluid.icns"
clang -dynamiclib -fobjc-arc -framework Foundation MediaBridge/nf_media.m -o "$APP/Contents/Resources/libnf_media.dylib"
cp MediaBridge/run.pl "$APP/Contents/Resources/run.pl"
# Assinatura: com o certificado "NotchFluid Self Signed" do Keychain, a identidade do app (designated
# requirement) fica igual em todas as versões e o macOS mantém as permissões (câmera, calendário, áudio)
# depois das atualizações. Sem ele, cai na assinatura ad-hoc, que muda a cada compilação.
SIGN_ID="NotchFluid Self Signed"
if security find-identity -p codesigning | grep -q "\"$SIGN_ID\""; then
  codesign --force --deep --sign "$SIGN_ID" "$APP"
else
  echo "aviso: certificado \"$SIGN_ID\" não encontrado; usando assinatura ad-hoc (permissões voltam a ser pedidas a cada versão)"
  codesign --force --deep --sign - "$APP"
fi
echo "OK -> $APP"
