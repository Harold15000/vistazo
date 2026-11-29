#!/bin/bash
# Vistazo · instalador en un paso para macOS
#
#   curl -fsSL https://vistazo.nexos.im/instalar | bash
#
# 1. Descarga la última versión publicada en https://github.com/Harold15000/vistazo/releases.
# 2. La instala en Aplicaciones, encima de la que haya: conserva ajustes, temario y permiso de pantalla. Para eso
#    la firma con un certificado propio de este Mac («Vistazo Local»), y así macOS la reconoce al actualizar.
# 3. Si no hay ninguna IA conectada, instala la que elijas con su instalador oficial y abre su inicio de sesión.
# 4. La deja lista para abrirse con el Mac y la abre.
# No pide claves ni contraseñas. Para actualizar, se vuelve a ejecutar.
#
# Opciones (curl … | bash -s -- <opción>):
#   --descargas       usa el Vistazo*.dmg más reciente de Descargas (p. ej. uno con temario que te han pasado)
#   --dmg <archivo>   usa ese .dmg
#   --sin-ia          no pregunta por la IA
# Pruebas: VISTAZO_DEST=<ruta de la app> (no toca el arranque, otras copias ni la app en marcha) · VISTAZO_NO_OPEN=1 ·
#          VISTAZO_AI=claude|chatgpt|gemini|grok|no · VISTAZO_CONFIG=<carpeta de ajustes> ·
#          VISTAZO_KEYCHAIN=<llavero> y VISTAZO_IDENT=<nombre del certificado> (firma de prueba; con VISTAZO_TEST_LISTA=1
#          añade ese llavero a la lista de búsqueda: guárdala antes y restáurala después)
#
# Todo va dentro de main(), que se llama en la última línea: si la descarga se corta, no se ejecuta nada a medias.

REPO="Harold15000/vistazo"
LABEL="com.nexus.vistazo"
B=""; V=""; A=""; R=""; N=""
if [ -t 1 ]; then B=$'\033[1m'; V=$'\033[32m'; A=$'\033[33m'; R=$'\033[31m'; N=$'\033[0m'; fi
TMPD=""
MOUNTS=""

paso()  { printf '\n%s%s%s\n' "$B" "$*" "$N"; }
bien()  { printf '  %s✓%s %s\n' "$V" "$N" "$*"; }
nota()  { printf '  %s\n' "$*"; }
aviso() { printf '  %s!%s %s\n' "$A" "$N" "$*"; }
fallo() { printf '\n  %s✗ %s%s\n\n' "$R" "$*" "$N" >&2; exit 1; }

limpiar() {
  local m
  for m in $MOUNTS; do hdiutil detach "$m" -quiet -force >/dev/null 2>&1; done
  [ -n "$TMPD" ] && rm -rf "$TMPD"
}

montar() {  # <dmg> <punto de montaje>
  mkdir -p "$2" || return 1
  hdiutil attach "$1" -nobrowse -readonly -noautoopen -mountpoint "$2" -quiet </dev/null >/dev/null 2>&1 || return 1
  MOUNTS="$MOUNTS $2"
}

version_de() { /usr/bin/defaults read "$1/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null; }

mas_nueva() {  # ¿$1 es posterior a $2? (x.y.z)
  local IFS=. i x y
  local a=($1) b=($2)
  for i in 0 1 2; do
    x=${a[$i]:-0}; y=${b[$i]:-0}
    [ "$x" -gt "$y" ] 2>/dev/null && return 0
    [ "$x" -lt "$y" ] 2>/dev/null && return 1
  done
  return 1
}

primero_exec() { local x; for x in "$@"; do [ -x "$x" ] && { printf '%s' "$x"; return 0; }; done; return 1; }

# Firma la app con un certificado autofirmado propio de este Mac (se crea la primera vez, en un llavero aparte).
# Con la firma ad hoc del .dmg, macOS olvida el permiso de pantalla en cada actualización; con este, no.
firmar() {  # <app>
  local app="$1" kc="${VISTAZO_KEYCHAIN:-$HOME/Library/Keychains/vistazo-firma.keychain-db}"
  local name="${VISTAZO_IDENT:-Vistazo Local}" d="$HOME/.config/vistazo-firma" pass p12 t rc
  [ -n "${VISTAZO_KEYCHAIN:-}" ] && d="$(dirname "$kc")/firma"
  mkdir -p "$d" && chmod 700 "$d" || return 1
  if [ ! -s "$d/keychain.pass" ]; then
    ( umask 077; /usr/bin/openssl rand -hex 24 > "$d/keychain.pass" ) || return 1
  fi
  pass=$(cat "$d/keychain.pass")
  [ -f "$kc" ] || security create-keychain -p "$pass" "$kc" >/dev/null 2>&1 || return 1
  security set-keychain-settings "$kc" >/dev/null 2>&1
  security unlock-keychain -p "$pass" "$kc" >/dev/null 2>&1 || return 1
  if ! security find-identity -p codesigning "$kc" 2>/dev/null | grep -q "\"$name\""; then
    t=$(mktemp -d "${TMPDIR:-/tmp}/vistazo-firma.XXXXXX") || return 1
    printf '[req]\ndistinguished_name = dn\nx509_extensions = ext\nprompt = no\n[dn]\nCN = %s\n[ext]\nbasicConstraints = critical, CA:false\nkeyUsage = critical, digitalSignature\nextendedKeyUsage = critical, codeSigning\n' "$name" > "$t/c.cnf"
    p12=$(/usr/bin/openssl rand -hex 16)
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$t/c.cnf" \
        -keyout "$t/k.pem" -out "$d/cert.pem" >/dev/null 2>&1 \
      && /usr/bin/openssl pkcs12 -export -inkey "$t/k.pem" -in "$d/cert.pem" -name "$name" \
        -out "$t/id.p12" -passout "pass:$p12" >/dev/null 2>&1 \
      && security import "$t/id.p12" -k "$kc" -P "$p12" -T /usr/bin/codesign >/dev/null 2>&1 \
      && security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pass" "$kc" >/dev/null 2>&1
    rc=$?
    rm -rf "$t"
    [ $rc -eq 0 ] || return 1
  fi
  # codesign solo encuentra la identidad si el llavero está en la lista de búsqueda (aunque se le pase --keychain):
  # se añade conservando los que ya hubiera. En pruebas solo con VISTAZO_TEST_LISTA=1 (y el que prueba la restaura).
  if ! security list-keychains -d user | grep -q "$(basename "$kc")"; then
    [ -n "${VISTAZO_KEYCHAIN:-}" ] && [ -z "${VISTAZO_TEST_LISTA:-}" ] && return 1
    security list-keychains -d user -s $(security list-keychains -d user | tr -d '"') "$kc" || return 1
  fi
  codesign --force --timestamp=none --sign "$name" --keychain "$kc" "$app" >/dev/null 2>&1
}

# ---------- IA ----------

CLAUDES() { primero_exec "$HOME/.local/bin/claude" /opt/homebrew/bin/claude /usr/local/bin/claude; }
CODEXES() { primero_exec /Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex /opt/homebrew/bin/codex /usr/local/bin/codex "$HOME/.local/bin/codex"; }
AGYS()    { primero_exec "$HOME/.local/bin/agy" /opt/homebrew/bin/agy /usr/local/bin/agy; }
GROKS()   { primero_exec "$HOME/.grok/bin/grok" "$HOME/.local/bin/grok" /opt/homebrew/bin/grok /usr/local/bin/grok; }

claude_ok() { "$1" auth status </dev/null 2>/dev/null | grep -q '"loggedIn": *true'; }
codex_ok()  { "$1" login status </dev/null 2>&1 | grep -qi '^logged in'; }
agy_ok()    { local o; o=$("$1" models </dev/null 2>&1) && ! printf '%s' "$o" | grep -qi 'sign in\|not logged\|authentication required'; }
grok_ok()   { [ -s "$HOME/.grok/auth.json" ]; }

ia_conectada() {  # escribe el nombre de la primera IA con sesión
  local c
  c=$(CLAUDES) && claude_ok "$c" && { echo Claude; return 0; }
  c=$(CODEXES) && codex_ok "$c" && { echo ChatGPT; return 0; }
  c=$(AGYS) && agy_ok "$c" && { echo Gemini; return 0; }
  c=$(GROKS) && grok_ok && { echo Grok; return 0; }
  return 1
}

usar_modelo() {  # <id de modelo de Vistazo> <nombre> <carpeta de ajustes>
  local f="$3/config.json"
  mkdir -p "$3" || return 0
  if [ -f "$f" ]; then
    /usr/bin/plutil -replace model -string "$1" "$f" >/dev/null 2>&1 \
      && /usr/bin/plutil -replace deepModel -string "$1" "$f" >/dev/null 2>&1 \
      || { aviso "elige $2 en Vistazo → Ajustes → Proveedores"; return 0; }
  else
    printf '{\n  "deepModel" : "%s",\n  "model" : "%s"\n}\n' "$1" "$1" > "$f"
  fi
  bien "Vistazo usará $2"
}

luego() { aviso "$1 no ha quedado conectado. Puedes hacerlo luego en Vistazo → Ajustes → Proveedores."; }

ia_claude() {
  local c
  if ! c=$(CLAUDES); then
    nota "Instalando Claude con su instalador oficial (claude.ai/install.sh)…"
    curl -fsSL https://claude.ai/install.sh | bash
    c=$(CLAUDES) || { luego Claude; return 0; }
  fi
  claude_ok "$c" && { bien "Claude ya estaba conectado"; return 0; }
  nota "Se abre el navegador: entra con tu cuenta de Claude y acepta. Después vuelve a esta ventana."
  "$c" auth login --claudeai </dev/tty
  if claude_ok "$c"; then bien "Claude conectado"; else luego Claude; fi
}

ia_chatgpt() {  # <carpeta de ajustes>
  local c
  if ! c=$(CODEXES) && command -v brew >/dev/null 2>&1; then
    nota "Instalando codex (el CLI de ChatGPT) con Homebrew…"
    brew install --cask codex </dev/null
    c=$(CODEXES)
  fi
  if [ -z "$c" ]; then
    aviso "Para ChatGPT hace falta su app de Mac. Te abro la descarga: instálala, ábrela una vez y vuelve a pegar la línea."
    open "https://chatgpt.com/download"
    return 0
  fi
  if ! codex_ok "$c"; then
    nota "Se abre el navegador: entra con tu cuenta de ChatGPT. Después vuelve a esta ventana."
    "$c" login </dev/tty
  fi
  if codex_ok "$c"; then bien "ChatGPT conectado"; usar_modelo chatgpt ChatGPT "$1"; else luego ChatGPT; fi
}

ia_gemini() {  # <carpeta de ajustes>
  local c
  if ! c=$(AGYS); then
    nota "Instalando Antigravity (el CLI de Gemini) con su instalador oficial…"
    curl -fsSL https://antigravity.google/cli/install.sh | bash
    c=$(AGYS) || { luego Gemini; return 0; }
  fi
  if ! agy_ok "$c"; then
    nota "Se abre el navegador: entra con tu cuenta de Google. Después vuelve a esta ventana."
    "$c" acp --login </dev/tty
  fi
  if agy_ok "$c"; then bien "Gemini conectado"; usar_modelo agy Gemini "$1"; else luego Gemini; fi
}

ia_grok() {  # <carpeta de ajustes>
  local c
  if ! c=$(GROKS); then
    nota "Instalando Grok con su instalador oficial…"
    curl -fsSL https://x.ai/cli/install.sh | bash
    c=$(GROKS) || { luego Grok; return 0; }
  fi
  if ! grok_ok; then
    nota "Se abre el navegador: entra con tu cuenta de X o de Grok. Después vuelve a esta ventana."
    "$c" login </dev/tty
  fi
  if grok_ok; then bien "Grok conectado"; usar_modelo grok Grok "$1"; else luego Grok; fi
}

conectar_ia() {  # <carpeta de ajustes>
  local op="${VISTAZO_AI:-}"
  if [ -z "$op" ]; then
    printf '\n  ¿Qué IA de pago usas? Vistazo funciona con tu suscripción, sin claves.\n'
    printf '    1) Claude (Pro o Max)\n    2) ChatGPT (Plus o Pro)\n    3) Gemini (cuenta de Google)\n'
    printf '    4) Grok (SuperGrok o X Premium+)\n    5) Ahora no\n'
    printf '  Escribe el número y pulsa Intro: '
    read -r op </dev/tty 2>/dev/null || op=5
  fi
  case "$op" in
    1|claude) ia_claude ;;
    2|chatgpt) ia_chatgpt "$1" ;;
    3|gemini) ia_gemini "$1" ;;
    4|grok) ia_grok "$1" ;;
    *) nota "Sin IA por ahora: podrás conectarla en Vistazo → Ajustes → Proveedores." ;;
  esac
}

# ---------- instalación ----------

main() {
  local DMG_ARG="" SIN_IA="" PRUEBA=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --descargas) DMG_ARG="@descargas" ;;
      --dmg) DMG_ARG="${2:-}"; shift ;;
      --sin-ia) SIN_IA=1 ;;
      -h|--help)
        printf 'Uso: curl -fsSL https://vistazo.nexos.im/instalar | bash [-s -- --descargas | --dmg <archivo> | --sin-ia]\n'
        return 0 ;;
      *) aviso "opción desconocida: $1" ;;
    esac
    shift
  done
  [ -n "${VISTAZO_DEST:-}" ] && PRUEBA=1

  printf '\n%sVistazo · instalación%s\n' "$B" "$N"
  nota "Descarga la última versión, la instala en Aplicaciones y la deja lista. Tarda un minuto."

  [ "$(uname -s)" = Darwin ] || fallo "Vistazo es solo para Mac."
  [ "$(id -u)" -ne 0 ] || fallo "No lo ejecutes con sudo: pega la línea tal cual."
  local OSV; OSV=$(sw_vers -productVersion)
  [ "${OSV%%.*}" -ge 14 ] 2>/dev/null || fallo "Vistazo necesita macOS 14 o posterior; este Mac tiene macOS $OSV."

  TMPD=$(mktemp -d "${TMPDIR:-/tmp}/vistazo.XXXXXX") || fallo "No puedo crear una carpeta temporal."
  trap limpiar EXIT
  trap 'exit 130' INT TERM

  # 1 · Descargar ------------------------------------------------------------------------------------------------
  paso "1/4 · Descargar"
  local LOCAL="" SRC="" LOCALVER="" KB="$TMPD/kb" TAG VER=""
  if [ "$DMG_ARG" = "@descargas" ]; then
    LOCAL=$(ls -t "$HOME/Downloads"/Vistazo*.dmg 2>/dev/null | head -1)
    [ -n "$LOCAL" ] || fallo "No encuentro ningún Vistazo….dmg en Descargas."
  elif [ -n "$DMG_ARG" ]; then
    [ -f "$DMG_ARG" ] || fallo "No encuentro $DMG_ARG."
    LOCAL="$DMG_ARG"
  fi
  if [ -n "$LOCAL" ]; then
    montar "$LOCAL" "$TMPD/local" || fallo "No puedo abrir $(basename "$LOCAL")."
    SRC="$TMPD/local/Vistazo.app"
    [ -d "$SRC" ] || fallo "$(basename "$LOCAL") no trae Vistazo."
    LOCALVER=$(version_de "$SRC")
    if [ -n "$(ls -A "$SRC/Contents/Resources/conocimiento-inicial" 2>/dev/null)" ]; then
      ditto "$SRC/Contents/Resources/conocimiento-inicial" "$KB"
      bien "$(basename "$LOCAL"): Vistazo $LOCALVER con temario ($(ls "$KB" | wc -l | tr -d ' ') documentos)"
    else
      bien "$(basename "$LOCAL"): Vistazo $LOCALVER"
    fi
  fi
  TAG=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest" </dev/null 2>/dev/null)
  TAG=${TAG##*/}
  case "$TAG" in v[0-9]*) VER=${TAG#v} ;; esac
  if [ -z "$VER" ]; then
    [ -n "$SRC" ] || fallo "No puedo conectar con GitHub. Revisa la conexión a internet y vuelve a intentarlo."
    aviso "sin conexión con GitHub: instalo la versión del .dmg"
  elif [ -z "$SRC" ] || mas_nueva "$VER" "$LOCALVER"; then
    nota "Descargando Vistazo $VER de GitHub…"
    curl -fL --progress-bar -o "$TMPD/Vistazo.dmg" \
        "https://github.com/$REPO/releases/download/$TAG/Vistazo-$VER.dmg" </dev/null \
      || fallo "La descarga ha fallado. Vuelve a intentarlo en un momento."
    montar "$TMPD/Vistazo.dmg" "$TMPD/gh" || fallo "No puedo abrir el .dmg descargado."
    SRC="$TMPD/gh/Vistazo.app"
    bien "Vistazo $VER descargado"
  fi
  [ -d "$SRC" ] || fallo "El .dmg no trae Vistazo."
  local IDAPP; IDAPP=$(codesign -dv "$SRC" 2>&1 | sed -n 's/^Identifier=//p')
  [ "$IDAPP" = "com.nexus.vistazo" ] || fallo "Lo descargado no es Vistazo (identificador: ${IDAPP:-ninguno})."

  # 2 · Instalar -------------------------------------------------------------------------------------------------
  paso "2/4 · Instalar"
  local DEST OTRA="" BKD NUEVA=1 p i
  if [ -n "$PRUEBA" ]; then
    DEST="$VISTAZO_DEST"; BKD="$(dirname "$DEST")/anteriores"
  else
    BKD="$HOME/Library/Application Support/Vistazo/anteriores"
    if [ -w /Applications ]; then DEST="/Applications/Vistazo.app"; OTRA="$HOME/Applications/Vistazo.app"
    else DEST="$HOME/Applications/Vistazo.app"; fi
  fi
  mkdir -p "$(dirname "$DEST")" || fallo "No puedo crear $(dirname "$DEST")."

  # Para la copia en marcha (en pruebas, solo la de la ruta de prueba).
  [ -z "$PRUEBA" ] && launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1
  for p in "$DEST" "$OTRA"; do [ -n "$p" ] && pkill -f "$p/Contents/MacOS/Vistazo" >/dev/null 2>&1; done
  for i in 1 2 3 4 5 6; do pgrep -f "$DEST/Contents/MacOS/Vistazo" >/dev/null 2>&1 || break; sleep 1; done

  # Aparta las copias anteriores (se guardan las dos últimas) y rescata su temario si la nueva no trae.
  for p in "$DEST" "$OTRA"; do
    [ -n "$p" ] && [ -d "$p" ] || continue
    NUEVA=""
    if [ ! -d "$KB" ] && [ -n "$(ls -A "$p/Contents/Resources/conocimiento-inicial" 2>/dev/null)" ]; then
      ditto "$p/Contents/Resources/conocimiento-inicial" "$KB"
    fi
    mkdir -p "$BKD"
    if ! mv "$p" "$BKD/Vistazo-$(version_de "$p")-$(date +%Y%m%d-%H%M%S).app" 2>/dev/null; then
      [ "$p" = "$DEST" ] && fallo "macOS no deja a Terminal sustituir la app. Abre Ajustes del Sistema → Privacidad y seguridad → Gestión de apps, activa Terminal y vuelve a pegar la línea."
      aviso "no he podido retirar la copia de $p"
    fi
  done
  ls -dt "$BKD"/Vistazo-*.app 2>/dev/null | tail -n +3 | while IFS= read -r p; do rm -rf "$p"; done

  ditto "$SRC" "$DEST" || fallo "No puedo copiar Vistazo en $(dirname "$DEST")."
  if [ -d "$KB" ]; then
    local SEED="$DEST/Contents/Resources/conocimiento-inicial"
    [ -n "$(ls -A "$SEED" 2>/dev/null)" ] || { mkdir -p "$SEED" && ditto "$KB" "$SEED"; }
    bien "temario incluido: $(ls "$SEED" | wc -l | tr -d ' ') documentos"
  fi
  xattr -dr com.apple.quarantine "$DEST" >/dev/null 2>&1
  if firmar "$DEST"; then
    bien "firmada en este Mac: el permiso de pantalla se conserva al actualizar"
  else
    codesign --force --deep --sign - "$DEST" >/dev/null 2>&1
    aviso "firma básica: tras cada actualización, macOS volverá a pedir el permiso de pantalla"
  fi
  codesign --verify --strict "$DEST" >/dev/null 2>&1 || fallo "La app instalada no pasa la comprobación de firma."
  case "$DEST" in
    /Applications/*) bien "Vistazo $(version_de "$DEST") instalado en Aplicaciones" ;;
    "$HOME/Applications/"*) bien "Vistazo $(version_de "$DEST") instalado en tu carpeta Aplicaciones personal" ;;
    *) bien "Vistazo $(version_de "$DEST") instalado en $DEST" ;;
  esac

  # 3 · IA -------------------------------------------------------------------------------------------------------
  paso "3/4 · Tu IA"
  local CONF="${VISTAZO_CONFIG:-$HOME/.config/vistazo}" IA
  if IA=$(ia_conectada); then
    bien "$IA ya está conectada"
    if [ "$IA" != Claude ] && [ ! -f "$CONF/config.json" ]; then
      case "$IA" in ChatGPT) usar_modelo chatgpt ChatGPT "$CONF" ;; Gemini) usar_modelo agy Gemini "$CONF" ;;
        Grok) usar_modelo grok Grok "$CONF" ;; esac
    fi
  elif [ -n "$SIN_IA" ] || [ "${VISTAZO_AI:-}" = no ]; then
    nota "Sin IA por ahora: podrás conectarla en Vistazo → Ajustes → Proveedores."
  else
    conectar_ia "$CONF"
  fi

  # 4 · Abrir ----------------------------------------------------------------------------------------------------
  paso "4/4 · Abrir"
  if [ -n "$PRUEBA" ]; then
    nota "(prueba: no toco el arranque con el Mac ni abro la app)"
  else
    local PL="$HOME/Library/LaunchAgents/$LABEL.plist"
    if [ -f "$PL" ] || ! grep -q '"autostartOff" *: *true' "$CONF/config.json" 2>/dev/null; then
      mkdir -p "$HOME/Library/LaunchAgents"
      cat > "$PL" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>$DEST/Contents/MacOS/Vistazo</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>ProcessType</key><string>Interactive</string>
<key>LimitLoadToSessionType</key><string>Aqua</string>
<key>ThrottleInterval</key><integer>5</integer>
</dict></plist>
EOF
      for i in 1 2 3 4 5; do launchctl bootstrap "gui/$(id -u)" "$PL" >/dev/null 2>&1 && break; sleep 1; done
      bien "se abrirá sola cada vez que enciendas el Mac"
    fi
    if [ -z "${VISTAZO_NO_OPEN:-}" ]; then
      sleep 2
      open "$DEST" && bien "abierta: verás su ventana de Ajustes"
    fi
  fi

  printf '\n%s%s✓ Listo.%s\n' "$B" "$V" "$N"
  if [ -n "$NUEVA" ]; then
    nota "Último paso: cuando Vistazo lo pida, activa su permiso de «Grabación de pantalla» (es un interruptor)."
  else
    nota "Si Vistazo vuelve a pedir el permiso de pantalla, actívalo."
  fi
  nota "Para usarla: deja la pregunta en pantalla y pulsa cmd + mayúsculas + espacio."
  nota "Ajustes: cmd + espacio, escribe «Vistazo» y pulsa Intro."
  nota "Para actualizar más adelante, vuelve a pegar la misma línea. Ya puedes cerrar esta ventana."
  printf '\n'
}

main "$@"
