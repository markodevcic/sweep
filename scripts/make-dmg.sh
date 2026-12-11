#!/bin/zsh
# Builds a universal Sweep DMG into ./dist, ready to attach to a GitHub release.
#
#   ./scripts/make-dmg.sh
#
# The app is signed with the release certificate made by scripts/make-release-key.sh, from
# ~/Library/Keychains/sweep-release.keychain-db (or RELEASE_KEYCHAIN). That certificate is
# self-signed, not issued by Apple, so the app isn't notarized: macOS blocks it the first
# time it's opened, until the person clicks Open Anyway in System Settings > Privacy &
# Security. Updates installed from inside Sweep don't ask again.
#
# Without the keychain the app is signed ad hoc, which is only good for testing on this Mac.
set -euo pipefail

ROOT="${0:A:h:h}"
KEYCHAIN="${RELEASE_KEYCHAIN:-$HOME/Library/Keychains/sweep-release.keychain-db}"
PLIST="$ROOT/Resources/Info.plist"
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null || true; }
VERSION="$(plist CFBundleShortVersionString)"
BUNDLE_ID="$(plist CFBundleIdentifier)"
PIN="$(plist SweepUpdateCertificate)"
APP="$ROOT/build/Sweep.app"
DMG="$ROOT/dist/Sweep-$VERSION.dmg"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# 1. The release identity. It has to be the certificate Info.plist pins, or installed
#    copies of Sweep would refuse this version as an update.
IDENTITY=""
if [[ -f "$KEYCHAIN" ]]; then
  security unlock-keychain -p "" "$KEYCHAIN"
  IDENTITY="$(security find-identity -p codesigning "$KEYCHAIN" | awk '$1 == "1)" { print $2; exit }')"
  if [[ -z "$IDENTITY" ]]; then
    echo "No signing identity in $KEYCHAIN." >&2
    exit 1
  fi
  if [[ "${IDENTITY:l}" != "${PIN:l}" ]]; then
    echo "The release certificate ($IDENTITY) isn't the one SweepUpdateCertificate pins in Resources/Info.plist (${PIN:-none})." >&2
    exit 1
  fi
fi

# 2. Universal app, signed with that identity (or ad hoc).
if [[ -n "$IDENTITY" ]]; then
  RELEASE=1 SIGN_IDENTITY="$IDENTITY" SIGN_KEYCHAIN="$KEYCHAIN" "$ROOT/scripts/build-app.sh"
  # The same check the updater makes before it installs a download.
  codesign --verify --strict --deep -R="identifier \"$BUNDLE_ID\" and certificate leaf = H\"${PIN:l}\"" "$APP"
else
  RELEASE=1 SIGN_IDENTITY=- "$ROOT/scripts/build-app.sh"
  codesign --verify --strict "$APP"
fi

# 3. Disk image: the app next to a link to /Applications, on a drawn background. The image
#    itself stays unsigned: macOS opens it either way, and the app inside carries the signature.
#    The window layout needs dmgbuild:  python3 -m venv .venv && .venv/bin/pip install dmgbuild
mkdir -p "$ROOT/dist"
rm -f "$DMG"
DMGBUILD="${DMGBUILD:-$ROOT/.venv/bin/dmgbuild}"
if [[ -x "$DMGBUILD" ]]; then
  swift "$ROOT/scripts/DMGBackground.swift" "$WORK/bg.png" 1
  swift "$ROOT/scripts/DMGBackground.swift" "$WORK/bg@2x.png" 2
  tiffutil -cathidpicheck "$WORK/bg.png" "$WORK/bg@2x.png" -out "$WORK/background.tiff" 2>/dev/null
  "$DMGBUILD" -s "$ROOT/scripts/dmg-settings.py" -D app="$APP" -D background="$WORK/background.tiff" \
    -D icon="$ROOT/build/AppIcon.icns" "Sweep $VERSION" "$DMG" >/dev/null
else
  echo "dmgbuild not found: making a plain disk image without the background (see the note above)."
  mkdir -p "$WORK/dmg"
  ditto "$APP" "$WORK/dmg/Sweep.app"
  ln -s /Applications "$WORK/dmg/Applications"
  hdiutil create -quiet -volname "Sweep $VERSION" -srcfolder "$WORK/dmg" -fs HFS+ -format UDZO -ov "$DMG"
fi

echo
echo "Built $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '), sha256 $(shasum -a 256 "$DMG" | cut -c1-16)…)"
if [[ -n "$IDENTITY" ]]; then
  echo "Signed with the release certificate ${IDENTITY:l}. Not notarized: the first launch needs Open Anyway."
else
  echo "Signed ad hoc: for testing on this Mac only. Installed copies of Sweep won't take it as an update."
fi
