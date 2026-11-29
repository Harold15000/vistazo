#!/bin/bash
# Monta un Vistazo.dmg para regalar a otro Mac (universal arm64+x86_64, firma ad-hoc).
# Uso (en un Mac con Xcode): scripts/dist.sh  → build/Vistazo.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$PATH"
VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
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

echo "== firmando ad-hoc"
codesign --remove-signature "$APP" 2>/dev/null || true
codesign --force --deep --sign - "$APP"
codesign --verify --strict "$APP" && echo "firma OK"

echo "== léeme + enlace a Aplicaciones"
cp scripts/dist/LEEME.txt "$STAGE/Léeme primero.txt"
ln -s /Applications "$STAGE/Aplicaciones"

echo "== dmg"
rm -f "build/Vistazo-$VER.dmg"
hdiutil create -volname "Vistazo $VER" -srcfolder "$STAGE" -ov -format UDZO "build/Vistazo-$VER.dmg" >/dev/null
echo "LISTO → build/Vistazo-$VER.dmg"
ls -lh "build/Vistazo-$VER.dmg"
