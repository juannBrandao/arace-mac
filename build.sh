#!/bin/zsh
# Compila e monta build/Arace.app, com o widget dentro. Com UNIVERSAL=1, serve para Mac com chip Apple e Intel.
set -e
cd "${0:h}"
swift build -c release
nativo="$(swift build -c release --show-bin-path)"
if [ -n "$UNIVERSAL" ]; then
  # Pasta separada para uma arquitetura não sobrescrever a outra.
  alvo=(-c release --triple x86_64-apple-macosx14.0 --scratch-path .build/intel)
  swift build $alvo
  intel="$(swift build $alvo --show-bin-path)"
fi
bin() {
  if [ -z "$UNIVERSAL" ]; then cp "$nativo/$1" $2/$1; else lipo -create -output $2/$1 "$nativo/$1" "$intel/$1"; fi
}
app=build/Arace.app
ext=$app/Contents/PlugIns/PilhaWidget.appex
rm -rf $app
mkdir -p $app/Contents/MacOS $ext/Contents/MacOS
bin Pilha $app/Contents/MacOS
cp Info.plist $app/Contents/
# O arquivo não leva acento (o macOS não abre o widget assim); este texto faz o Finder mostrar "Aracê".
mkdir -p $app/Contents/Resources/pt-BR.lproj
echo '"CFBundleDisplayName" = "Aracê"; "CFBundleName" = "Aracê";' > $app/Contents/Resources/pt-BR.lproj/InfoPlist.strings
bin PilhaWidget $ext/Contents/MacOS
cp Widget.plist $ext/Contents/Info.plist
codesign --force --sign - --entitlements Widget.entitlements $ext
codesign --force --sign - $app
echo "Pronto: $PWD/$app"
