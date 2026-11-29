#!/bin/bash
# Prueba de punta a punta del .dmg con temario, tal como lo vivirá quien lo instale:
#   abrirlo con otra versión ya corriendo (debe sustituirla), cargar el temario solo y responder con él.
# Deja el Mac como estaba (instancia de desarrollo en marcha y base vacía).
export PATH=$HOME/.local/bin:$PATH
LOG=~/Library/Logs/vistazo.log
KB=~/.config/vistazo/conocimiento
T=~/Library/Caches/Vistazo
DMG="${1:-$HOME/projects/vistazo/build/Vistazo-0.2.0-gris.dmg}"
cp "$T/test.png" /tmp/test-orig.png
echo "== antes: pid $(pgrep -x Vistazo) · base: $(ls "$KB" | grep -vc '^\.') archivos"
M=$(hdiutil attach "$DMG" -nobrowse -readonly | grep -o "/Volumes/.*")
echo "== montado: $M · temario dentro: $(ls "$M/Vistazo.app/Contents/Resources/conocimiento-inicial" | tr '\n' ' ')"
open -n --env VISTAZO_NO_PROMPT=1 "$M/Vistazo.app"
sleep 10
echo "== tras abrir el .dmg: pids $(pgrep -x Vistazo | tr '\n' ' ')"
grep -E "versión anterior|copiados de la app|conocimiento:|arranque|ya estaba|otra instancia" "$LOG" | tail -5 | sed -E 's/ claude=[^ ]+ chatgpt=[^ ]+//'
echo "== base: $(ls "$KB" | grep -v '^\.' | tr '\n' ' ')"
cp /tmp/q-matcha.png "$T/test.png"
vistazo test; sleep 8
grep -E " ok " "$LOG" | tail -1 | sed -E 's/^[0-9-]+ //' | cut -c1-260
echo "== restaurando"
vistazo quit; sleep 3
hdiutil detach "$M" >/dev/null 2>&1 || hdiutil detach -force "$M" >/dev/null
mkdir -p ~/.Trash/vistazo-kb-prueba-dmg; mv "$KB"/*.md ~/.Trash/vistazo-kb-prueba-dmg/ 2>/dev/null
cp /tmp/test-orig.png "$T/test.png"
launchctl kickstart "gui/$(id -u)/com.nexus.vistazo"; sleep 4
P=$(pgrep -x Vistazo | head -1)
echo "== restaurado: pid $P · $(ps -o comm= -p "$P") · base: $(ls "$KB" | grep -vc '^\.') archivos"
grep -E "arranque|conocimiento:" "$LOG" | tail -2 | sed -E 's/ claude=[^ ]+ chatgpt=[^ ]+//'
