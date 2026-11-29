#!/bin/bash
# Pruebas de la v0.1.1 en el Mac (por SSH). Deja la configuración como estaba (más "timeout": 45).
export PATH=$HOME/.local/bin:$PATH
LOG=~/Library/Logs/vistazo.log
C=~/.config/vistazo/config.json
BAK=/tmp/vistazo-config.bak
step() { echo "== $*"; }
last() { grep -E "$1" "$LOG" | tail -"${2:-1}"; }
setcfg() {  # setcfg '<python que modifica d>'  (parte siempre de la copia original)
  /usr/bin/python3 -c "import json,sys
d=json.load(open('$BAK'))
d['timeout']=45; d['claudePath']=''
$1
json.dump(d,open('$C','w'),indent=2,ensure_ascii=False)"
}

cp "$C" "$BAK"

step "limpieza de markdown"
{ echo 'import Foundation'; sed -n '/^enum AnswerText {/,$p' ~/projects/vistazo/Sources/Vistazo/Config.swift; cat ~/projects/vistazo/scripts/tests/clean_cases.swift; } > /tmp/ct.swift
swift /tmp/ct.swift 2>&1 | tail -5

step "reinicio (vistazo relaunch)"
P0=$(pgrep -x Vistazo | tr '\n' ' ')
vistazo relaunch; sleep 5
echo "antes: $P0 · después: $(pgrep -x Vistazo | tr '\n' ' ')"
last " (reinicio|arranque|kickstart|relanzarme)" 3

step "segunda instancia (open -n)"
open -n ~/Applications/Vistazo.app; sleep 7
echo "pids: $(pgrep -x Vistazo | tr '\n' ' ')"
last "otra instancia"

step "tiempo límite (claude falso, 5 s)"
printf '#!/bin/sh\nexec sleep 300\n' > /tmp/vistazo-fake-claude; chmod +x /tmp/vistazo-fake-claude
setcfg "d['claudePath']='/tmp/vistazo-fake-claude'; d['timeout']=5"
vistazo reload; sleep 1.5; vistazo test; sleep 7
last " (sin respuesta|error)" 2
setcfg ""; vistazo reload; sleep 2
echo "procesos falsos vivos: $(pgrep -f 'sleep 300' | wc -l | tr -d ' ') · claude precalentados: $(pgrep -f 'claude -p' | wc -l | tr -d ' ')"

step "ChatGPT dentro de la app"
setcfg "d['model']='chatgpt'"
vistazo reload; sleep 1; vistazo test; sleep 12
last " (ok|error) ChatGPT" 1
setcfg ""; vistazo reload; sleep 1; vistazo toggle

step "codex con instrucciones que empiezan por «-»"
/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex exec --skip-git-repo-check --ephemeral \
  --ignore-user-config --ignore-rules -s read-only --json --color never -c 'model_reasoning_effort="low"' \
  -i /tmp/q2.png -- "- Responde solo con el combustible total, sin explicación." < /dev/null 2>/dev/null \
  | grep agent_message | tail -1 | cut -c1-160

step "estado final"
sleep 1
echo "pids: $(pgrep -x Vistazo | tr '\n' ' ') · claude precalentados: $(pgrep -f 'claude -p' | wc -l | tr -d ' ')"
/usr/bin/python3 -c "import json;d=json.load(open('$C'));print({k:d.get(k) for k in ('model','deepModel','timeout','claudePath','autoHide','opacity')})"
rm -f /tmp/vistazo-fake-claude /tmp/ct.swift
