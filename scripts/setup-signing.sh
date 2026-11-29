#!/bin/bash
# Crea UNA vez un certificado autofirmado "Vistazo Local" en un llavero propio.
# Firmar siempre con él mantiene el permiso de grabación de pantalla entre compilaciones
# (con firma ad hoc, macOS lo olvida cada vez que cambia el binario).
set -euo pipefail

D="$HOME/.config/vistazo-firma"
KC="$HOME/Library/Keychains/vistazo-firma.keychain-db"
NAME="Vistazo Local"
OSSL=/usr/bin/openssl

mkdir -p "$D"
chmod 700 "$D"

if [ -f "$KC" ] && [ -f "$D/keychain.pass" ]; then
  security unlock-keychain -p "$(cat "$D/keychain.pass")" "$KC"
  if security find-identity -p codesigning "$KC" | grep -q "$NAME"; then
    echo "La identidad '$NAME' ya existe."
    exit 0
  fi
fi

[ -f "$D/keychain.pass" ] || { $OSSL rand -hex 24 > "$D/keychain.pass"; chmod 600 "$D/keychain.pass"; }
PASS="$(cat "$D/keychain.pass")"
P12PASS="$($OSSL rand -hex 16)"

cat > "$D/cert.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = Vistazo Local
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
$OSSL req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$D/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$D/cert.pem" 2>/dev/null
$OSSL pkcs12 -export -inkey "$TMP/key.pem" -in "$D/cert.pem" -name "$NAME" \
  -out "$TMP/id.p12" -passout "pass:$P12PASS" 2>/dev/null

[ -f "$KC" ] || security create-keychain -p "$PASS" "$KC"
security set-keychain-settings "$KC"
security unlock-keychain -p "$PASS" "$KC"
security import "$TMP/id.p12" -k "$KC" -P "$P12PASS" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" "$KC" >/dev/null
# codesign solo encuentra la identidad si el llavero está en la lista de búsqueda (se conserva lo que hubiera).
security list-keychains -d user | grep -q "vistazo-firma" || \
  security list-keychains -d user -s $(security list-keychains -d user | tr -d '"') "$KC"
security find-identity -p codesigning "$KC"
echo "Identidad '$NAME' creada en $KC"
