#!/bin/bash
# Compila, empaqueta, firma e instala Vistazo y lo (re)arranca con launchd.
# Instala encima de la copia que ya haya: /Applications/Vistazo.app (la del .dmg) si existe; si no, ~/Applications.
# Si la copia instalada trae temario (Resources/conocimiento-inicial), se conserva dentro de la nueva.
# Uso (en el Mac): scripts/build.sh            → compila e instala
#                  scripts/build.sh --no-run   → solo compila y empaqueta
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

LABEL=com.nexus.vistazo
KC="$HOME/Library/Keychains/vistazo-firma.keychain-db"
PASS_FILE="$HOME/.config/vistazo-firma/keychain.pass"
STAGE=build/Vistazo.app
if [ -n "${VISTAZO_DEST:-}" ]; then DEST="$VISTAZO_DEST"
elif [ -d /Applications/Vistazo.app ]; then DEST=/Applications/Vistazo.app
else DEST="$HOME/Applications/Vistazo.app"; fi
UIDN="$(id -u)"

echo "== compilando"
mkdir -p build
if ! swift build -c release > build/swift-build.log 2>&1; then
  grep -E "error:" -A3 build/swift-build.log | head -80
  echo "ERROR: la compilación falló (build/swift-build.log)"
  exit 1
fi
grep -c "warning:" build/swift-build.log | sed 's/^/avisos del compilador: /' || true
[ -x .build/release/Vistazo ] || { echo "ERROR: no hay binario"; exit 1; }

echo "== empaquetando"
rm -rf "$STAGE"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
cp .build/release/Vistazo "$STAGE/Contents/MacOS/Vistazo"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"
if [ -d "$DEST/Contents/Resources/conocimiento-inicial" ]; then
  ditto "$DEST/Contents/Resources/conocimiento-inicial" "$STAGE/Contents/Resources/conocimiento-inicial"
  echo "temario de la copia instalada conservado ($(ls "$STAGE/Contents/Resources/conocimiento-inicial" | wc -l | tr -d ' ') archivos)"
fi

echo "== firmando"
security unlock-keychain -p "$(cat "$PASS_FILE")" "$KC"
# El llavero tiene que estar en la lista de búsqueda: con --keychain a secas codesign no ve la identidad.
security list-keychains -d user | grep -q "vistazo-firma" || \
  security list-keychains -d user -s $(security list-keychains -d user | tr -d '"') "$KC"
codesign --force --timestamp=none --sign "Vistazo Local" "$STAGE"
codesign --verify --strict "$STAGE" && echo "firma OK"
codesign -d -r- "$STAGE" 2>&1 | grep designated || true

[ "${1:-}" = "--no-run" ] && exit 0

echo "== instalando"
launchctl bootout "gui/$UIDN/$LABEL" 2>/dev/null || true
for pid in $(pgrep -x Vistazo || true); do kill "$pid" 2>/dev/null || true; done
sleep 0.5
mkdir -p "$(dirname "$DEST")" "$HOME/.local/bin" "$HOME/Library/LaunchAgents"
rm -rf "$DEST"
ditto "$STAGE" "$DEST"
sed -e "s#__HOME__/Applications/Vistazo.app#$DEST#g" -e "s#__HOME__#$HOME#g" scripts/com.nexus.vistazo.plist \
  > "$HOME/Library/LaunchAgents/$LABEL.plist"
install -m 755 scripts/vistazo "$HOME/.local/bin/vistazo"
# Justo después del bootout, launchd a veces aún no ha soltado el servicio («Bootstrap failed: 5»): se reintenta.
for i in 1 2 3 4 5; do
  launchctl bootstrap "gui/$UIDN" "$HOME/Library/LaunchAgents/$LABEL.plist" 2>/dev/null && break
  sleep 1
done
sleep 1.5
if pgrep -x Vistazo >/dev/null; then echo "Vistazo en marcha (pid $(pgrep -x Vistazo | head -1))"; else echo "ERROR: Vistazo no arrancó"; exit 1; fi
