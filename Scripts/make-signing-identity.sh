#!/bin/bash
# Makes the self-signed certificate "Bifora Code Signing" in the login
# keychain, once. Scripts/build-app.sh signs with it when it is there, so the
# app keeps one identity across builds and macOS keeps the permissions it
# granted. It does not replace a Developer ID: Gatekeeper still blocks the
# first launch of a downloaded copy.
set -euo pipefail

NAME="Bifora Code Signing"
if security find-certificate -c "$NAME" >/dev/null 2>&1; then
    echo "Il certificato «$NAME» c'è già."
    exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/req.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
# The system's openssl (LibreSSL): its .p12 is the kind `security` reads.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$TMP/req.cnf" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
# The password only carries the key from one command to the next.
PASS="$(uuidgen)"
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -out "$TMP/identity.p12" -passout "pass:$PASS"
security import "$TMP/identity.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
    -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "Creato il certificato «$NAME» nel portachiavi di login."
echo "Alla prima firma macOS chiede di usare la chiave: scegli «Consenti sempre»."
