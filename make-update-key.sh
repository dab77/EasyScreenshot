#!/bin/bash
set -eu
umask 077
cd "$(dirname "$0")"

key_dir="$HOME/.config/easyscreenshot"
key_file="$key_dir/update-ed25519.key"

if [[ -e "$key_file" || -e src/Sources/UpdateKey.swift ]]; then
    echo "Update key already exists: $key_file" >&2
    exit 1
fi

mkdir -p "$key_dir"
chmod 700 "$key_dir"

public_key="$(
swift - "$key_file" <<'SWIFT'
import CryptoKit
import Foundation

let keyURL = URL(fileURLWithPath: CommandLine.arguments[1])
let key = Curve25519.Signing.PrivateKey()
let seed = key.rawRepresentation.base64EncodedString() + "\n"
try seed.write(to: keyURL, atomically: true, encoding: .utf8)
try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyURL.path)
print(key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
)"

if [[ ! "$public_key" =~ ^[A-Za-z0-9+/]+=*$ ]]; then
    echo "Failed to create update key" >&2
    rm -f "$key_file"
    exit 1
fi

cat > src/Sources/UpdateKey.swift <<EOF
enum UpdateKey {
  static let publicKeyBase64 = "$public_key"
}
EOF

echo "Wrote $key_file and src/Sources/UpdateKey.swift"
