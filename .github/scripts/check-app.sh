#!/bin/bash
# Looks at a built Moth.app the way Apple does, before Apple does.
#   check-app.sh Moth.app            every part is there and only for iPhone
#   check-app.sh Moth.app signed     and every part is signed with the App Group they share
set -euo pipefail
app=$1 signed=${2:-} bad=0 parts=0
work=$(mktemp -d)
wrong() { echo "::error::$1"; bad=1; }

for part in "$app" "$app"/PlugIns/*.appex; do
  name=$(basename "$part") parts=$((parts + 1))
  family=$(plutil -extract UIDeviceFamily json -o - "$part/Info.plist" || true)
  [ "$family" = "[1]" ] || wrong "$name is built for device family $family, not for iPhone alone"
  if [ "$signed" = signed ]; then
    group=$(plutil -extract MothAppGroup raw -o - "$part/Info.plist")
    # What it's signed with, and what Apple's profile allows. Neither is printed: they name the team.
    codesign -d --entitlements - --xml "$part" > "$work/signed.plist" 2>/dev/null || true
    security cms -D -i "$part/embedded.mobileprovision" > "$work/profile.plist" 2>/dev/null || true
    grep -qF "<string>$group</string>" "$work/signed.plist" || wrong "$name isn't signed with $group"
    grep -qF "<string>$group</string>" "$work/profile.plist" || wrong "$name has a profile without $group"
  fi
  echo "$name: ${family}${signed:+, checked for the App Group}"
done
[ "$parts" = 3 ] || wrong "Moth has 3 parts, this one $parts"
rm -r "$work"
exit $bad
