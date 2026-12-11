#!/bin/zsh
# Builds Sweep.app into ./build.
#   ./scripts/build-app.sh            release build, ad-hoc signed
#   SIGN_IDENTITY="Apple Development: …" ./scripts/build-app.sh
#   SIGN_KEYCHAIN=<file> …            look the identity up in that keychain only
#   ./scripts/build-app.sh --run      build and open the app
#   RELEASE=1 ./scripts/build-app.sh  universal (Apple silicon + Intel), timestamped signature
#
# Tip: sign with a stable identity. Full Disk Access is tied to the signature,
# so with ad-hoc signing macOS asks for it again after every rebuild.
# Releases are built by scripts/make-dmg.sh, which signs with the release certificate.
set -euo pipefail

ROOT="${0:A:h:h}"
# A stable identity can also live in scripts/.sign-identity (not committed): one line,
# the identity name or its SHA-1 from `security find-identity -v -p codesigning`.
if [[ -z "${SIGN_IDENTITY:-}" && -f "$ROOT/scripts/.sign-identity" ]]; then
  SIGN_IDENTITY="$(head -n1 "$ROOT/scripts/.sign-identity" | tr -d '[:space:]')"
fi
APP="$ROOT/build/Sweep.app"
CONFIG="${CONFIG:-release}"
ARCHS=()
SIGN_FLAGS=(--force --options runtime)
[[ -n "${SIGN_KEYCHAIN:-}" ]] && SIGN_FLAGS+=(--keychain "$SIGN_KEYCHAIN")
if [[ "${RELEASE:-}" == 1 ]]; then
  ARCHS=(--arch arm64 --arch x86_64)
  [[ "${SIGN_IDENTITY:--}" != "-" ]] && SIGN_FLAGS+=(--timestamp)
fi

cd "$ROOT"
swift build -c "$CONFIG" "${ARCHS[@]}"
BIN="$(swift build -c "$CONFIG" "${ARCHS[@]}" --show-bin-path)/Sweep"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Sweep"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
rm -rf "$APP/Contents/Resources/Fonts" && cp -R "$ROOT/Resources/Fonts" "$APP/Contents/Resources/Fonts"

if [[ ! -f "$ROOT/build/AppIcon.icns" ]]; then
  "$ROOT/scripts/make-icon.sh"
fi
cp "$ROOT/build/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

codesign "${SIGN_FLAGS[@]}" --sign "${SIGN_IDENTITY:--}" "$APP" >/dev/null
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/Sweep"), signed with ${SIGN_IDENTITY:-ad-hoc})"

if [[ "${1:-}" == "--run" ]]; then
  pkill -x Sweep 2>/dev/null || true
  open "$APP"
fi
