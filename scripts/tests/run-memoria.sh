#!/bin/bash
# ¿La memoria del usuario cambia la respuesta? Configuración aislada con la memoria real copiada (sin tocar la real).
BIN=~/Applications/Vistazo.app/Contents/MacOS/Vistazo
Q=/tmp/vistazo-eff-q
H=/tmp/vistazo-mem
for variant in "memoria-real" "memoria-real+regla"; do
  rm -rf "$H"; mkdir -p "$H/config"
  printf '{"model":"claude:fable","kbEnabled":false}\n' > "$H/config/config.json"
  cp ~/.config/vistazo/memoria.md "$H/config/memoria.md"
  if [ "$variant" = "memoria-real+regla" ]; then
    VISTAZO_HOME=$H "$BIN" --version >/dev/null 2>&1   # crea instrucciones por defecto
    /usr/bin/python3 - "$H/config/instrucciones.md" <<'EOF'
import sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
t = t.replace("- Cálculo: solo el resultado final", "- Usa solo los datos del enunciado: no añadas supuestos ni márgenes que no se pidan.\n- Cálculo: solo el resultado final")
open(p, "w", encoding="utf-8").write(t)
EOF
  fi
  for i in 1 2 3 4; do
    out=$(VISTAZO_HOME=$H VISTAZO_NO_PROMPT=1 "$BIN" --ask claude:fable "$Q/q2.png" 2>&1 | grep -o "primera=.*" | cut -c1-120)
    echo "$variant · q2 · $out"
  done
done
rm -rf "$H"
