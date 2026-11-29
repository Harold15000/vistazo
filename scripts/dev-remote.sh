#!/bin/bash
# Desde el servidor: copia el código al Air y compila allí.
#   scripts/dev-remote.sh check    → solo compila y enseña errores
#   scripts/dev-remote.sh install  → compila, firma, instala y arranca (scripts/build.sh)
#   scripts/dev-remote.sh run -- <args>  → compila y ejecuta el binario con esos argumentos (modos de línea de órdenes)
# VISTAZO_HOST (por defecto air) y VISTAZO_REMOTE_DIR (por defecto projects/vistazo, relativo al home del Mac).
set -uo pipefail
HOST="${VISTAZO_HOST:-air}"
RD="${VISTAZO_REMOTE_DIR:-projects/vistazo}"
cd "$(dirname "$0")/.."
tar --exclude=.build --exclude=build --exclude=.git -czf - . \
  | ssh -o BatchMode=yes -o ConnectTimeout=20 "$HOST" "mkdir -p ~/$RD && cd ~/$RD && rm -rf Sources Resources scripts && tar -xzf - -C ~/$RD" || exit 1
case "${1:-check}" in
  check)
    ssh -o BatchMode=yes "$HOST" "cd ~/$RD && swift build -c release > /tmp/vistazo-build-\$(basename $RD).log 2>&1; rc=\$?;
      grep -E '^/.*(error|warning):' /tmp/vistazo-build-\$(basename $RD).log | sed 's#.*/Sources/Vistazo/##' | sort -u | head -60;
      echo rc=\$rc" ;;
  run)
    shift; [ "${1:-}" = "--" ] && shift
    ARGS=""; for a in "$@"; do ARGS="$ARGS '$(printf %s "$a" | sed "s/'/'\\\\''/g")'"; done
    # Variables que se pasan al binario (pruebas aisladas y fotos): VISTAZO_HOME, VISTAZO_RENDER_WAIT, VISTAZO_RENDER_DEMO.
    ENVS=""; for v in VISTAZO_HOME VISTAZO_RENDER_WAIT VISTAZO_RENDER_DEMO; do [ -n "${!v:-}" ] && ENVS="$ENVS $v='${!v}'"; done
    ssh -o BatchMode=yes "$HOST" "cd ~/$RD && swift build -c release > /tmp/vistazo-build-\$(basename $RD).log 2>&1 || { grep -E '^/.*error:' /tmp/vistazo-build-\$(basename $RD).log | head -30; exit 1; };$ENVS .build/release/Vistazo $ARGS" ;;
  install)
    [ "$RD" = "projects/vistazo" ] || { echo "install solo desde la carpeta principal"; exit 2; }
    ssh -o BatchMode=yes "$HOST" "cd ~/$RD && scripts/build.sh" ;;
esac
