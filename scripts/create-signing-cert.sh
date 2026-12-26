#!/bin/sh
# Create the self-signed certificate that signs Barkeeper releases, in its own keychain.
# Run once. Every release must use the same certificate: macOS ties the Accessibility and Screen
# Recording permissions to it, and install.sh checks it. Back up the whole folder somewhere safe.
set -eu
umask 077
dir="${BARKEEPER_SIGNING_DIR:-$HOME/.config/barkeeper-signing}"
name="Barkeeper Release Signing"
if [ -e "$dir" ]; then
  echo "$dir already exists; not replacing the signing certificate." >&2
  exit 1
fi
mkdir -p "$dir"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

/usr/bin/openssl rand -hex 24 > "$dir/password"
password=$(cat "$dir/password")
cat > "$work/cert.conf" <<CONF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF
/usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 7300 \
  -config "$work/cert.conf" -keyout "$work/key.pem" -out "$dir/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$dir/cert.pem" -name "$name" \
  -out "$dir/signing.p12" -passout "file:$dir/password"

keychain="$dir/signing.keychain-db"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$dir/signing.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
echo "Created the signing certificate in $dir. Back this folder up."
echo "SHA-1: $(/usr/bin/openssl x509 -in "$dir/cert.pem" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')"
