#!/bin/zsh
# Builds a universal Sweep DMG into ./dist, ready to send or attach to a GitHub release.
#
#   ./scripts/make-dmg.sh
#
# Signing: a "Developer ID Application" identity, from RELEASE_IDENTITY or the first
# line of scripts/.release-identity (not committed). Without one the DMG is ad-hoc
# signed, and people who open it have to allow Sweep once in
# System Settings > Privacy & Security > Open Anyway.
#
# Notarization: a notarytool keychain profile, from NOTARY_PROFILE or the first line of
# scripts/.notary-profile (not committed). Create it once with
#   xcrun notarytool store-credentials sweep-notary --apple-id <apple id> --team-id <team id>
# With both, the app and the DMG are notarized and stapled, so they open like any
# App Store download.
set -euo pipefail

ROOT="${0:A:h:h}"
cfg() { [[ -f "$ROOT/scripts/$1" ]] && head -n1 "$ROOT/scripts/$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' || true; }
IDENTITY="${RELEASE_IDENTITY:-$(cfg .release-identity)}"
PROFILE="${NOTARY_PROFILE:-$(cfg .notary-profile)}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist")"
APP="$ROOT/build/Sweep.app"
DMG="$ROOT/dist/Sweep-$VERSION.dmg"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

notarize() {  # $1 file to submit, $2 file to staple
  echo "Notarizing $(basename "$1")… (usually a few minutes)"
  local out id
  out="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait --output-format json)"
  id="$(plutil -extract id raw - <<< "$out")"
  if [[ "$(plutil -extract status raw - <<< "$out")" != "Accepted" ]]; then
    xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2 || true
    echo "Notarization failed for $(basename "$1")" >&2
    exit 1
  fi
  xcrun stapler staple -q "$2"
}

# 1. Universal app, signed with the release identity (or ad-hoc).
RELEASE=1 SIGN_IDENTITY="${IDENTITY:--}" "$ROOT/scripts/build-app.sh"
codesign --verify --strict "$APP"

# 2. Notarize the app itself, so it opens offline once copied to Applications.
if [[ -n "$IDENTITY" && -n "$PROFILE" ]]; then
  ditto -c -k --keepParent "$APP" "$WORK/Sweep.zip"
  notarize "$WORK/Sweep.zip" "$APP"
fi

# 3. Disk image: the app next to a link to /Applications, on a drawn background.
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

# 4. Sign and notarize the image.
if [[ -n "$IDENTITY" ]]; then
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
  [[ -n "$PROFILE" ]] && notarize "$DMG" "$DMG"
fi

echo
echo "Built $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '), sha256 $(shasum -a 256 "$DMG" | cut -c1-16)…)"
if [[ -z "$IDENTITY" ]]; then
  echo "Ad-hoc signed: people opening it allow Sweep once in System Settings > Privacy & Security."
elif [[ -z "$PROFILE" ]]; then
  echo "Signed but not notarized: Gatekeeper will still block it on other Macs. Set up a notary profile (see the top of this script)."
else
  spctl --assess --type open --context context:primary-signature -v "$DMG" 2>&1 | sed 's/^/Gatekeeper: /'
fi
