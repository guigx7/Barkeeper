#!/bin/sh
# Create the key that signs updates (Sparkle, Ed25519), next to the signing certificate. Run once.
# Installed copies only accept updates signed with it: back it up with the certificate.
set -eu
umask 077
dir="${BARKEEPER_SIGNING_DIR:-$HOME/.config/barkeeper-signing}"
key="$dir/sparkle-private-key"
[ -d "$dir" ] || { echo "Run scripts/create-signing-cert.sh first" >&2; exit 1; }
if [ -e "$key" ]; then echo "$key already exists; not replacing it." >&2; exit 1; fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/key.swift" <<'SWIFT'
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
let path = CommandLine.arguments[1]
guard FileManager.default.createFile(atPath: path, contents: Data(key.rawRepresentation.base64EncodedString().utf8),
                                     attributes: [.posixPermissions: 0o600]) else { exit(1) }
print("SUPublicEDKey: " + key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
swift "$work/key.swift" "$key"
echo "Created $key. Back it up."
