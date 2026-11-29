#!/bin/bash
# Desde el servidor: copia el código al Air y compila allí.
#   scripts/dev-remote.sh check    → solo compila y enseña errores
#   scripts/dev-remote.sh install  → compila, firma, instala y arranca (scripts/build.sh)
set -uo pipefail
HOST="${VISTAZO_HOST:-air}"
cd "$(dirname "$0")/.."
tar --exclude=.build --exclude=build --exclude=.git -czf - . \
  | ssh -o BatchMode=yes -o ConnectTimeout=20 "$HOST" 'cd ~/projects/vistazo 2>/dev/null && rm -rf Sources Resources scripts; mkdir -p ~/projects/vistazo && tar -xzf - -C ~/projects/vistazo' || exit 1
case "${1:-check}" in
  check)
    ssh -o BatchMode=yes "$HOST" 'cd ~/projects/vistazo && swift build -c release > /tmp/vistazo-build.log 2>&1; rc=$?;
      grep -E "^/.*(error|warning):" /tmp/vistazo-build.log | sed "s#.*/Sources/Vistazo/##" | sort -u | head -60;
      echo "rc=$rc"' ;;
  install)
    ssh -o BatchMode=yes "$HOST" 'cd ~/projects/vistazo && scripts/build.sh' ;;
esac
