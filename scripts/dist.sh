#!/bin/bash
# Monta un Vistazo.dmg para regalar a otro Mac (universal arm64+x86_64, firma ad-hoc).
# Uso (en un Mac con Xcode): scripts/dist.sh [--kb CARPETA] [--suffix NOMBRE]  → build/Vistazo-<ver>[-NOMBRE].dmg
#   --kb: mete esos documentos dentro de la app; la primera vez que se abre los copia a su base de conocimiento.
#         Un .dmg con temario es PRIVADO: no se sube a GitHub.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
KB=""; SUFFIX=""
while [ $# -gt 0 ]; do
  case "$1" in
    --kb) KB="$2"; shift 2 ;;
    --suffix) SUFFIX="-$2"; shift 2 ;;
    *) echo "opción desconocida: $1"; exit 2 ;;
  esac
done
DMG="build/Vistazo-$VER$SUFFIX.dmg"
STAGE=build/dmg
APP="$STAGE/Vistazo.app"

echo "== compilando universal (arm64 + x86_64)"
mkdir -p build
swift build -c release --arch arm64 --arch x86_64 > build/dist-build.log 2>&1 || {
  grep -E "error:" build/dist-build.log | head -40; echo "ERROR: compilación"; exit 1; }
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Vistazo"
file "$BIN" | grep -q "universal" && echo "binario universal OK" || { echo "ERROR: no es universal"; exit 1; }

echo "== empaquetando"
rm -rf "$STAGE"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Vistazo"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -n "$KB" ]; then
  mkdir -p "$APP/Contents/Resources/conocimiento-inicial"
  n=0
  for f in "$KB"/*; do
    case "${f##*.}" in md|markdown|txt|pdf|docx|doc|rtf|odt|html|htm) cp "$f" "$APP/Contents/Resources/conocimiento-inicial/"; n=$((n+1)) ;; esac
  done
  echo "temario incluido: $n documentos"
fi

echo "== firmando ad-hoc"
codesign --remove-signature "$APP" 2>/dev/null || true
codesign --force --deep --sign - "$APP"
codesign --verify --strict "$APP" && echo "firma OK"

echo "== léeme + enlace a Aplicaciones"
cp scripts/dist/LEEME.txt "$STAGE/Léeme primero.txt"
ln -s /Applications "$STAGE/Aplicaciones"

echo "== dmg"
rm -f "$DMG"
hdiutil create -volname "Vistazo $VER" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
echo "LISTO → $DMG"
ls -lh "$DMG"
