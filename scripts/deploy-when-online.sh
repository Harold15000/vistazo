#!/bin/bash
# Espera a que el Air esté en línea, compila v0.1.1, la instala y hace las pruebas básicas (sin tocar nada de Harold).
cd "$(dirname "$0")/.."
end=$((SECONDS + 8*3600))
until timeout 15 ssh -o BatchMode=yes -o ConnectTimeout=10 air true 2>/dev/null; do
  [ $SECONDS -ge $end ] && { echo "AIR_OFFLINE_8H"; exit 3; }
  sleep 60
done
echo "Air en línea $(date +%H:%M)"
out=$(timeout 400 scripts/dev-remote.sh check 2>&1)
echo "$out"
echo "$out" | grep -q "^rc=0" || { echo "CHECK_FAILED"; exit 4; }
timeout 400 scripts/dev-remote.sh install 2>&1 | tail -4
sleep 3
timeout 120 ssh -o BatchMode=yes air 'export PATH=$HOME/.local/bin:$PATH
  /usr/bin/notifyutil -p com.nexus.vistazo.test; sleep 2
  vistazo test; sleep 3; vistazo toggle; sleep 1
  grep -E " (ok|error|arranque|atajos|orden|ignorada|instancia|sin respuesta|kickstart)" ~/Library/Logs/vistazo.log | tail -8
  echo "pids: $(pgrep -x Vistazo | tr "\n" " ")"'
echo "DEPLOY_DONE"
