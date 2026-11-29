#!/bin/bash
# Prueba de la base de conocimiento en el Mac (por SSH). Usa la base de /tmp/kb-prueba y las imágenes /tmp/q-*.png.
# Deja todo como estaba: la carpeta de conocimiento vacía y la imagen de prueba original.
export PATH=$HOME/.local/bin:$PATH
LOG=~/Library/Logs/vistazo.log
KB=~/.config/vistazo/conocimiento
C=~/.config/vistazo/config.json
T=~/Library/Caches/Vistazo
step() { echo "== $*"; }
setkb() { /usr/bin/python3 -c "import json;p='$C';d=json.load(open(p));d['kbEnabled']=$1;json.dump(d,open(p,'w'),indent=2,ensure_ascii=False)"; }

cp "$T/test.png" /tmp/test-orig.png
step "cargo la base de prueba"
ls "$KB" | grep -v '^\.' | head -3
cp /tmp/kb-prueba/*.md "$KB/"
vistazo kbreload; sleep 3
grep "conocimiento:" "$LOG" | tail -1

for q in audimetros cpr jic; do
  step "pregunta $q (con base)"
  cp "/tmp/q-$q.png" "$T/test.png"
  vistazo test; sleep 9
  grep -E " ok .* kb=" "$LOG" | tail -1 | sed -E 's/^[0-9-]+ //'
done

step "pregunta audímetros SIN base (comparación)"
setkb False; vistazo reload; sleep 2
cp /tmp/q-audimetros.png "$T/test.png"
vistazo test; sleep 9
grep -E " ok " "$LOG" | tail -1 | sed -E 's/^[0-9-]+ //'
setkb True; vistazo reload; sleep 2

step "a fondo con base (CPR)"
cp /tmp/q-cpr.png "$T/test.png"
vistazo testdeep; sleep 14
grep -A6 -E " ok .* a fondo .*kb=" "$LOG" | tail -7 | sed -E 's/^[0-9-]+ //'
vistazo toggle

step "limpieza"
mkdir -p ~/.Trash/vistazo-kb-prueba
mv "$KB"/*.md ~/.Trash/vistazo-kb-prueba/ 2>/dev/null
cp /tmp/test-orig.png "$T/test.png"
vistazo kbreload; sleep 2
grep "conocimiento:" "$LOG" | tail -1
echo "carpeta de conocimiento: $(ls "$KB" | grep -vc '^\.') archivos · kbEnabled=$(grep -o '"kbEnabled" : [a-z]*' "$C")"
