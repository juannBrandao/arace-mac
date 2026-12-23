#!/bin/zsh
# Compila e coloca o Aracê em Aplicativos. Move em vez de copiar: duas cópias registrariam o widget duas vezes.
set -e
cd "${0:h}"
./build.sh
pkill -x Pilha || true
# O processo antigo do widget sobrevive à troca do app, e o macOS recusa os desenhos dele (widget preto).
pkill -x PilhaWidget || true
pluginkit -r $PWD/build/Aracê.app/Contents/PlugIns/PilhaWidget.appex 2>/dev/null || true
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
# Nome antigo do app: as duas cópias juntas registrariam o widget duas vezes.
if [ -d /Applications/Pilha.app ]; then $lsregister -u /Applications/Pilha.app || true; rm -rf /Applications/Pilha.app; fi
rm -rf /Applications/Aracê.app
mv build/Aracê.app /Applications/Aracê.app
$lsregister -f /Applications/Aracê.app
open /Applications/Aracê.app
