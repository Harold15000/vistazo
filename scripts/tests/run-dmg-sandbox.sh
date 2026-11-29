#!/bin/bash
# Prueba el .dmg con temario en una configuración AISLADA (VISTAZO_HOME), sin tocar la app ni los ajustes reales:
# la app del .dmg carga el temario en su colección, responde con él y se cierra.
DMG="${1:?uso: run-dmg-sandbox.sh <dmg con temario> <imagen de pregunta>}"
IMG="${2:?falta la imagen de pregunta}"
H=/tmp/vistazo-dmgtest
LOG=~/Library/Logs/vistazo.log
rm -rf "$H"; mkdir -p "$H/cache"
cp "$IMG" "$H/cache/test.png"
M=$(hdiutil attach "$DMG" -nobrowse -readonly | grep -o "/Volumes/.*")
echo "== montado $M"
open -n --env VISTAZO_HOME="$H" --env VISTAZO_NO_PROMPT=1 "$M/Vistazo.app"
sleep 8
echo "== colecciones: $(ls "$H/config/conocimiento" 2>/dev/null | tr '\n' ' ')"
echo "== Temario: $(ls "$H/config/conocimiento/Temario" 2>/dev/null | grep -v '^\.' | tr '\n' ' ')"
grep -E "conocimiento" "$LOG" | tail -2
sig() { : > "$H/config/.remote"; /usr/bin/notifyutil -p "com.nexus.vistazo.$1"; }
sig test; sleep 9
grep -E " ok .*kb=" "$LOG" | tail -1 | sed -E 's/^[0-9-]+ //' | cut -c1-300
sig quit; sleep 3
hdiutil detach "$M" >/dev/null 2>&1 || hdiutil detach -force "$M" >/dev/null 2>&1
echo "== procesos Vistazo: $(pgrep -x Vistazo | wc -l | tr -d ' ') (debe quedar solo la de Harold)"
rm -rf "$H"
