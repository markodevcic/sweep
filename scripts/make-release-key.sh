#!/bin/zsh
# Creates the certificate Sweep releases are signed with. Run it once:
#
#   ./scripts/make-release-key.sh ["certificate name"]
#
# The certificate is self-signed, so it needs no Apple account. It lives in a keychain of
# its own, with no password, so builds sign without a prompt, and the script pins its
# SHA-1 in Resources/Info.plist (SweepUpdateCertificate).
#
# Installed copies of Sweep only accept updates signed with this certificate, and macOS
# ties Full Disk Access to it. Back up the keychain file somewhere safe, such as a password
# manager: without it you can't ship updates to people who already have Sweep, and anyone
# who has it can sign as you.
set -euo pipefail

ROOT="${0:A:h:h}"
KEYCHAIN="${RELEASE_KEYCHAIN:-$HOME/Library/Keychains/sweep-release.keychain-db}"
PLIST="$ROOT/Resources/Info.plist"
NAME="${1:-Sweep Release}"

if [[ -e "$KEYCHAIN" ]]; then
  echo "$KEYCHAIN already exists. Releases have to keep using it." >&2
  exit 1
fi
umask 077
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# RSA 3072, valid for 20 years, for code signing only.
/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 7305 -subj "/CN=$NAME" \
  -addext "basicConstraints=critical,CA:false" -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
# `security import` reads the key in the traditional RSA format.
/usr/bin/openssl rsa -in "$WORK/key.pem" -out "$WORK/rsa.pem" 2>/dev/null

security create-keychain -p "" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"   # doesn't lock itself after a while or on sleep
security import "$WORK/rsa.pem" -k "$KEYCHAIN" -t priv -f openssl -T /usr/bin/codesign >/dev/null
security import "$WORK/cert.pem" -k "$KEYCHAIN" >/dev/null
# Lets codesign use the key without asking.
security set-key-partition-list -S apple-tool:,apple: -s -k "" "$KEYCHAIN" >/dev/null

SHA1="$(/usr/bin/openssl x509 -in "$WORK/cert.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d : | tr 'A-F' 'a-f')"
/usr/libexec/PlistBuddy -c "Set :SweepUpdateCertificate $SHA1" "$PLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :SweepUpdateCertificate string $SHA1" "$PLIST"

echo "Created \"$NAME\" in $KEYCHAIN"
echo "SHA-1 $SHA1, pinned in Resources/Info.plist."
echo "Back up that keychain file now: updates can only be signed with it."
