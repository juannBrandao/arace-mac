#!/bin/zsh
# Compila e monta build/Aracê.app, com o widget dentro
set -e
cd "${0:h}"
swift build -c release
app=build/Aracê.app
ext=$app/Contents/PlugIns/PilhaWidget.appex
rm -rf $app
mkdir -p $app/Contents/MacOS $ext/Contents/MacOS
cp .build/release/Pilha $app/Contents/MacOS/
cp Info.plist $app/Contents/
cp .build/release/PilhaWidget $ext/Contents/MacOS/
cp Widget.plist $ext/Contents/Info.plist
codesign --force --sign - --entitlements Widget.entitlements $ext
codesign --force --sign - $app
echo "Pronto: $PWD/$app"
