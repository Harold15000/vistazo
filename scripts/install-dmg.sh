#!/bin/bash
# Instala en el Mac la versión del .dmg con temario en /Applications y retira la copia anterior de ~/Applications
# (la guarda en build/anterior-<fecha>, no la borra). Firma con «Vistazo Local» para conservar el permiso de pantalla.
# Uso (en el Mac): scripts/install-dmg.sh build/Vistazo-0.3.1-gris.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
DMG="${1:?uso: install-dmg.sh <dmg>}"
LABEL=com.nexus.vistazo
UIDN="$(id -u)"
KC="$HOME/Library/Keychains/vistazo-firma.keychain-db"
PASS_FILE="$HOME/.config/vistazo-firma/keychain.pass"
DEST=/Applications/Vistazo.app
BK="build/anterior-$(date +%Y%m%d-%H%M%S)"

[ -w /Applications ] || { echo "ERROR: no puedo escribir en /Applications"; exit 1; }
M=$(hdiutil attach "$DMG" -nobrowse -readonly | grep -o "/Volumes/.*")
trap 'hdiutil detach "$M" >/dev/null 2>&1 || true' EXIT
[ -d "$M/Vistazo.app" ] || { echo "ERROR: el dmg no trae Vistazo.app"; exit 1; }
echo "== dmg: v$(defaults read "$M/Vistazo.app/Contents/Info.plist" CFBundleShortVersionString), temario $(ls "$M/Vistazo.app/Contents/Resources/conocimiento-inicial" 2>/dev/null | wc -l | tr -d ' ') archivos"

echo "== parando la copia en marcha"
launchctl bootout "gui/$UIDN/$LABEL" 2>/dev/null || true
for pid in $(pgrep -x Vistazo || true); do kill "$pid" 2>/dev/null || true; done
sleep 1

echo "== guardando lo anterior en $BK"
mkdir -p "$BK"
[ -f "$HOME/Library/LaunchAgents/$LABEL.plist" ] && cp "$HOME/Library/LaunchAgents/$LABEL.plist" "$BK/"
for old in "$HOME/Applications/Vistazo.app" "$DEST"; do
  if [ -d "$old" ]; then
    mv "$old" "$BK/$(echo "$old" | tr '/' '_' | sed 's/^_//')"
    echo "   movida $old"
  fi
done

echo "== instalando en $DEST"
ditto "$M/Vistazo.app" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
security unlock-keychain -p "$(cat "$PASS_FILE")" "$KC"
security list-keychains -d user | grep -q "vistazo-firma" || \
  security list-keychains -d user -s $(security list-keychains -d user | tr -d '"') "$KC"
codesign --force --timestamp=none --sign "Vistazo Local" "$DEST"
codesign --verify --strict "$DEST" && echo "firma OK"
codesign -d -r- "$DEST" 2>&1 | grep designated || true

sed -e "s#__HOME__/Applications/Vistazo.app#$DEST#g" -e "s#__HOME__#$HOME#g" scripts/com.nexus.vistazo.plist \
  > "$HOME/Library/LaunchAgents/$LABEL.plist"
install -m 755 scripts/vistazo "$HOME/.local/bin/vistazo"
for i in 1 2 3 4 5; do
  launchctl bootstrap "gui/$UIDN" "$HOME/Library/LaunchAgents/$LABEL.plist" 2>/dev/null && break
  sleep 1
done
sleep 2
if pgrep -x Vistazo >/dev/null; then echo "Vistazo en marcha (pid $(pgrep -x Vistazo | head -1)): $(ps -o comm= -p "$(pgrep -x Vistazo | head -1)")"
else echo "ERROR: Vistazo no arrancó"; exit 1; fi
