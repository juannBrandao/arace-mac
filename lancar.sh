#!/bin/bash
# ./lancar.sh "o que mudou": testa, sobe a versão, envia ao GitHub e deixa o download novo no README.
# As mudanças já precisam estar em um commit.
set -euo pipefail
cd "$(dirname "$0")"
nota="${1:?Diga o que mudou: ./lancar.sh \"o que mudou\"}"
erro() { echo "Parei: $1" >&2; exit 1; }

[ "$(git branch --show-current)" = main ] || erro "não está na main."
[ -z "$(git status --porcelain)" ] || erro "há mudanças sem commit."
git fetch -q --tags origin
git merge-base --is-ancestor origin/main HEAD || erro "o GitHub tem commits que não estão aqui."
# Nada pessoal pode ir para um repositório público.
case "$(git config user.email)" in *@users.noreply.github.com) ;; *) erro "o e-mail do git não é o anônimo do GitHub." ;; esac
! git grep -qF "$HOME" || erro "há caminhos da sua pasta pessoal: git grep '$HOME'"
email="$(git config --global user.email || true)"
[ -z "$email" ] || ! git grep -qF "$email" || erro "seu e-mail está em algum arquivo."
[ -z "$(git ls-files '*.jks' '*.keystore' '*senha*' 'local.properties')" ] || erro "há chave ou senha entre os arquivos."

atual="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
nova="${atual%.*}.$(( ${atual##*.} + 1 ))"
num=$(( $(plutil -extract CFBundleVersion raw Info.plist) + 1 ))
trap 'git checkout -q -- Info.plist Widget.plist' ERR
for f in Info.plist Widget.plist; do
  sed -i '' -e "s|<string>$atual</string>|<string>$nova</string>|" \
    -e "s|\(<key>CFBundleVersion</key><string>\)[0-9]*|\1$num|" "$f"
done

UNIVERSAL=1 ./build.sh
saida="$(mktemp -d)"
build/Arace.app/Contents/MacOS/Pilha --snapshot "$saida" >/dev/null
mkdir "$saida/dmg"
mv build/Arace.app "$saida/dmg/"
ln -s /Applications "$saida/dmg/Aplicativos"
hdiutil create -quiet -volname "Aracê" -srcfolder "$saida/dmg" -format UDZO "$saida/Arace.dmg"
# A cópia de montagem não pode ficar registrada: o widget apareceria duas vezes.
pluginkit -r "$saida/dmg/Arace.app/Contents/PlugIns/PilhaWidget.appex" 2>/dev/null || true
arquivos=(Arace.dmg)
trap - ERR

git commit -qam "Versão $nova"
git tag "v$nova"
git push -q --atomic origin main "v$nova"
somas="$(cd "$saida" && shasum -a 256 "${arquivos[@]}")"
(cd "$saida" && gh release create "v$nova" "${arquivos[@]}" --verify-tag --title "Aracê $nova" --notes "$nota

\`\`\`
$somas
\`\`\`")
echo "Publicado: Aracê $nova"
