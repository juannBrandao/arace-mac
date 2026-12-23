#!/bin/zsh
# Compila e coloca o Aracê em Aplicativos. Move em vez de copiar: duas cópias registrariam o widget duas vezes.
set -e
cd "${0:h}"
./build.sh
pkill -x Pilha || true
# O processo antigo do widget sobrevive à troca do app, e o macOS recusa os desenhos dele (widget preto).
pkill -x PilhaWidget || true
pluginkit -r $PWD/build/Arace.app/Contents/PlugIns/PilhaWidget.appex 2>/dev/null || true
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# Nomes antigos do app: duas cópias juntas registrariam o widget duas vezes.
for velho in /Applications/Pilha.app /Applications/Aracê.app; do
  if [ -d $velho ]; then $lsregister -u $velho || true; rm -rf $velho; fi
done
rm -rf /Applications/Arace.app
mv build/Arace.app /Applications/Arace.app
$lsregister -f /Applications/Arace.app
open /Applications/Arace.app
