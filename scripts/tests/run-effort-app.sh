#!/bin/bash
# Camino real de la app (proceso precalentado) con la imagen de prueba q2: N veces con el esfuerzo actual y N con medium.
# Restaura el esfuerzo original al acabar.
export PATH=$HOME/.local/bin:$PATH
LOG=~/Library/Logs/vistazo.log
C=~/.config/vistazo/config.json
N=${1:-6}
orig=$(/usr/bin/python3 -c "import json;print(json.load(open('$C')).get('effort','low'))")
seteff() { /usr/bin/python3 -c "import json;p='$C';d=json.load(open(p));d['effort']='$1';json.dump(d,open(p,'w'),indent=2,ensure_ascii=False)"; vistazo reload; sleep 3; }
for eff in low medium; do
  seteff $eff
  ok=0
  for i in $(seq 1 "$N"); do
    vistazo test; sleep 5
    line=$(grep -E " ok fable " "$LOG" | tail -1)
    ans=$(echo "$line" | grep -oE "«.*»"); t=$(echo "$line" | grep -oE "total=[0-9]+ms")
    echo "$ans" | grep -q "114,7" && ok=$((ok+1))
    echo "  $eff #$i $t $ans $(echo "$line" | grep -oE 'precalentado\([0-9]+s\)|frío')"
    vistazo toggle; sleep 2
  done
  echo "== app · $eff: $ok/$N correctas"
done
seteff "$orig"
echo "esfuerzo restaurado: $orig"
