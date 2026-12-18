#!/bin/sh
# Create (on first use) and print the SHA-1 of a stable self-signed local code-signing identity
# for source builds (`GLIDER_STABLE_SIGN=1 bash scripts/build-app.sh`).
#
# Why: macOS ties Accessibility, Screen Recording, and Microphone permissions to an app's code
# signature. Ad-hoc signatures change every rebuild, silently dropping permissions. Signing with
# a fixed local certificate lets macOS preserve your granted permissions across rebuilds.
#
# The certificate stays in its own keychain on this Mac (never leaves this machine).
# To remove it later:
#   security delete-keychain ~/Library/Keychains/glider-signing.keychain-db
#   rm -f "$HOME/Library/Application Support/Glider/signing-keychain.pass"
set -eu

NAME="Glider Local Signing"
KC="$HOME/Library/Keychains/glider-signing.keychain-db"
SUPPORT="$HOME/Library/Application Support/Glider"
PASSFILE="$SUPPORT/signing-keychain.pass"

find_sha1() {
  security find-certificate -c "$NAME" -Z "$KC" 2>/dev/null | awk '/SHA-1/{print $3; exit}'
}

if [ -f "$KC" ] && [ -f "$PASSFILE" ]; then
  security unlock-keychain -p "$(cat "$PASSFILE")" "$KC"
  id="$(find_sha1)"
  if [ -n "$id" ]; then
    echo "$id"
    exit 0
  fi
fi

if [ -f "$KC" ]; then
  echo "error: $KC exists without matching identity/password; delete it to reset." >&2
  exit 1
fi

command -v openssl >/dev/null 2>&1 || { echo "error: openssl is required" >&2; exit 1; }
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/cs.cnf" <<EOF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$NAME
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/cs.cnf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null

P12PASS="$(openssl rand -hex 16)"
openssl pkcs12 -export -legacy -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
    -out "$WORK/id.p12" -passout "pass:$P12PASS" 2>/dev/null \
  || openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
    -out "$WORK/id.p12" -passout "pass:$P12PASS" 2>/dev/null

mkdir -p "$SUPPORT"
( umask 077; openssl rand -hex 24 > "$PASSFILE" )
KCPASS="$(cat "$PASSFILE")"
security create-keychain -p "$KCPASS" "$KC"
security set-keychain-settings "$KC"
security unlock-keychain -p "$KCPASS" "$KC"
security import "$WORK/id.p12" -k "$KC" -P "$P12PASS" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$KCPASS" "$KC" >/dev/null
echo "Created local signing identity \"$NAME\" in $KC" >&2
find_sha1
