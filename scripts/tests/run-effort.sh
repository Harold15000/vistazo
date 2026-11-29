#!/bin/bash
# Compara esfuerzo low/medium en Claude Fable con las preguntas de prueba (configuración aislada; no toca la real).
BIN=~/Applications/Vistazo.app/Contents/MacOS/Vistazo
Q=/tmp/vistazo-eff-q
for eff in low medium; do
  H=/tmp/vistazo-eff-$eff
  rm -rf "$H"; mkdir -p "$H/config"
  printf '{"effort":"%s","model":"claude:fable","kbEnabled":false}\n' "$eff" > "$H/config/config.json"
  for img in q2 q2 q2 q q3-en; do
    out=$(VISTAZO_HOME=$H VISTAZO_NO_PROMPT=1 "$BIN" --ask claude:fable "$Q/$img.png" 2>&1 | tr '\n' ' ' | cut -c1-200)
    echo "$eff · $img · $out"
  done
done
rm -rf /tmp/vistazo-eff-low /tmp/vistazo-eff-medium
