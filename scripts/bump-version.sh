#!/bin/zsh
# Sets the version of the next release and raises the build number by one.
#   ./scripts/bump-version.sh 1.1.0
# The app compares this version with the newest GitHub release tag (v1.1.0) to find updates.
set -euo pipefail

ROOT="${0:A:h:h}"
PLIST="$ROOT/Resources/Info.plist"
NEW="${1:-}"
if [[ ! "$NEW" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]]; then
  echo "usage: $0 <major.minor.patch>" >&2
  exit 1
fi

OLD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
newer() {
  local a=(${(s:.:)1}) b=(${(s:.:)2})
  for i in 1 2 3; do
    (( ${a[i]:-0} > ${b[i]:-0} )) && return 0
    (( ${a[i]:-0} < ${b[i]:-0} )) && return 1
  done
  return 1
}
if ! newer "$NEW" "$OLD"; then
  echo "$NEW is not newer than $OLD" >&2
  exit 1
fi

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $NEW" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $((BUILD + 1))" "$PLIST"
echo "Sweep $OLD (build $BUILD) -> $NEW (build $((BUILD + 1)))"
echo "Next: ./scripts/make-dmg.sh, then publish a GitHub release tagged v$NEW with dist/Sweep-$NEW.dmg attached."
