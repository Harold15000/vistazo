#!/bin/bash
# Prueba que discrimina: pregunta sobre un ejemplo concreto de clase, con y sin base. Deja todo como estaba.
export PATH=$HOME/.local/bin:$PATH
LOG=~/Library/Logs/vistazo.log
KB=~/.config/vistazo/conocimiento
C=~/.config/vistazo/config.json
T=~/Library/Caches/Vistazo
setkb() { /usr/bin/python3 -c "import json;p='$C';d=json.load(open(p));d['kbEnabled']=$1;json.dump(d,open(p,'w'),indent=2,ensure_ascii=False)"; }
cp "$T/test.png" /tmp/test-orig.png
cp /tmp/kb-prueba/*.md "$KB/"; vistazo kbreload; sleep 3
for q in matcha audimetros; do
  cp "/tmp/q-$q.png" "$T/test.png"
  echo "== $q CON base"; vistazo test; sleep 8; grep -E " ok " "$LOG" | tail -1 | sed -E 's/^[0-9-]+ //'
done
setkb False; vistazo reload; sleep 2
cp /tmp/q-matcha.png "$T/test.png"
echo "== matcha SIN base"; vistazo test; sleep 8; grep -E " ok " "$LOG" | tail -1 | sed -E 's/^[0-9-]+ //'
setkb True; vistazo reload; sleep 1; vistazo toggle
mkdir -p ~/.Trash/vistazo-kb-prueba; mv "$KB"/*.md ~/.Trash/vistazo-kb-prueba/ 2>/dev/null
cp /tmp/test-orig.png "$T/test.png"; vistazo kbreload; sleep 1
echo "== limpio: $(ls "$KB" | grep -vc '^\.') archivos en la base · $(grep -o '"kbEnabled" *: *[a-z]*' "$C")"
