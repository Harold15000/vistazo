#!/bin/bash
# Precisión y tiempo según el esfuerzo (low/medium/high) con la memoria real, en configuración aislada.
BIN=~/Applications/Vistazo.app/Contents/MacOS/Vistazo
Q=/tmp/vistazo-eff-q
N=${1:-8}
for eff in low medium high; do
  H=/tmp/vistazo-e-$eff
  rm -rf "$H"; mkdir -p "$H/config"
  printf '{"effort":"%s","model":"claude:fable","kbEnabled":false}\n' "$eff" > "$H/config/config.json"
  cp ~/.config/vistazo/memoria.md "$H/config/memoria.md"
  ok=0; tot=0; times=""
  for i in $(seq 1 "$N"); do
    out=$(VISTAZO_HOME=$H VISTAZO_NO_PROMPT=1 "$BIN" --ask claude:fable "$Q/q2.png" 2>&1)
    ans=$(echo "$out" | grep -oE "«.*»" | head -1)
    t=$(echo "$out" | grep -oE "total=[0-9]+" | head -1 | cut -d= -f2)
    tot=$((tot+1)); times="$times $t"
    echo "$ans" | grep -q "114,7" && ok=$((ok+1))
    echo "  $eff #$i $t ms $ans"
  done
  echo "== $eff: $ok/$tot correctas · tiempos(ms):$times"
  rm -rf "$H"
done
