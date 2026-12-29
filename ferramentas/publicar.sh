#!/usr/bin/env bash
# Publica o app no GitHub Pages: monta o ramo gh-pages só com os arquivos do app
# (nunca CLAUDE.md, supabase-schema.sql, ferramentas/ nem supabase/) e envia.
# Rodar da raiz do repositório, com a main atualizada: bash ferramentas/publicar.sh
set -euo pipefail
RAIZ="$(git rev-parse --show-toplevel)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cp -r "$RAIZ"/index.html "$RAIZ"/sw.js "$RAIZ"/manifest.webmanifest "$RAIZ"/favicon.svg \
      "$RAIZ"/icon-192.png "$RAIZ"/icon-512.png "$RAIZ"/icon-maskable-512.png "$RAIZ"/apple-touch-icon.png \
      "$RAIZ"/midias "$RAIZ"/logos "$RAIZ"/fontes "$RAIZ"/cadastro "$RAIZ"/personal "$RAIZ"/para-personais "$RAIZ"/termos.html "$RAIZ"/privacidade.html "$RAIZ"/videos "$RAIZ"/consultoria "$TMP"/
touch "$TMP/.nojekyll"
# domínio próprio (treino.diariodopersonal.com.br): o arquivo CNAME na raiz do repositório vai junto.
# Sem ele no gh-pages, o GitHub tira o domínio próprio. Só criar o CNAME depois que o DNS estiver funcionando.
if [ -f "$RAIZ/CNAME" ]; then cp "$RAIZ/CNAME" "$TMP/CNAME"; fi
# o app fica fora dos buscadores; o site de vendas da consultoria pode aparecer no Google
printf 'User-agent: *\nAllow: /consultoria/\nAllow: /para-personais/\nAllow: /termos.html\nAllow: /privacidade.html\nDisallow: /\n' > "$TMP/robots.txt"
VERSAO="$(git -C "$RAIZ" rev-parse --short HEAD)"
cd "$TMP"
git init -q -b gh-pages
git add -A
git -c user.name=teamdaniloluizconsultoria-png -c user.email=361266689+teamdaniloluizconsultoria-png@users.noreply.github.com \
  commit -q -m "Publicação do app (main $VERSAO)"
git remote add origin "$(git -C "$RAIZ" remote get-url origin)"
git push -q -f origin gh-pages
echo "Publicado no ramo gh-pages (main $VERSAO)."
