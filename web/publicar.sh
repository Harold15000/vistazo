#!/bin/bash
# Publica la página de instalación (https://vistazo.nexos.im) en Cloudflare Pages, proyecto «vistazo».
# Copia a una carpeta temporal solo lo que se sirve (sin archivos ocultos ni cachés) y la despliega desde allí,
# para que la caché de wrangler (.wrangler/, con el id de la cuenta) no acabe ni en la web ni en el repo.
# Uso (servidor, con CLOUDFLARE_API_TOKEN y CLOUDFLARE_ACCOUNT_ID): web/publicar.sh [rama]   (por defecto main)
set -euo pipefail
cd "$(dirname "$0")"
RAMA="${1:-main}"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/sitio"
cp index.html 404.html instalar.sh favicon.svg robots.txt _headers _redirects "$T/sitio/"
cp -R assets "$T/sitio/assets"
bash -n "$T/sitio/instalar.sh"
cd "$T"
wrangler pages deploy sitio --project-name vistazo --branch "$RAMA" --commit-dirty=true
