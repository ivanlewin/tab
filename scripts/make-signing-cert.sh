#!/bin/sh
# Makes a stable local code-signing identity in a separate keychain file (.signing/, not the login keychain).
# A stable signature keeps the macOS permissions (Accessibility, Screen Recording) across rebuilds.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$ROOT/.signing"
KC="$DIR/tab-signing.keychain-db"
PASS="tab-signing"
NAME="Tab Local Signing"
if [ -f "$KC" ]; then echo "Signing keychain exists: $KC"; exit 0; fi
mkdir -p "$DIR"
TMP="$(mktemp -d)"
cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
basicConstraints = critical, CA:false
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/id.p12" -passout "pass:$PASS"
OLD_LIST="$(security list-keychains -d user | tr -d '"')"
security create-keychain -p "$PASS" "$KC"
security list-keychains -d user -s $OLD_LIST   # Keep the user's search list unchanged.
security set-keychain-settings "$KC"
security unlock-keychain -p "$PASS" "$KC"
security import "$TMP/id.p12" -k "$KC" -P "$PASS" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" "$KC" >/dev/null
rm -rf "$TMP"
echo "Created signing identity '$NAME' in $KC"
