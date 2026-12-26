#!/bin/bash
# Photographs every screen on an iPhone simulator.
#   tools/pictures.sh <Moth.app> <folder> [simulator name]
set -euo pipefail
app=$1 out=$2 phone=${3:-iPhone 17 Pro}
here=$(cd "$(dirname "$0")/.." && pwd)
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
mkdir -p "$out"
id=$(xcrun simctl list devices available -j | python3 -c "
import json, sys
found = [d['udid'] for group in json.load(sys.stdin)['devices'].values() for d in group if d['name'] == sys.argv[1]]
print(found[-1])" "$phone")
xcrun simctl boot "$id" 2>/dev/null || true
xcrun simctl bootstatus "$id" -b >/dev/null
xcrun simctl status_bar "$id" override --time 21:04 --batteryState charged --batteryLevel 80 --cellularBars 4 --wifiBars 3
xcrun simctl ui "$id" appearance dark
xcrun simctl install "$id" "$app"

shoot() { # screen, file, wait
  xcrun simctl launch --terminate-running-process "$id" "$bundle" -demo -screen "$1" >/dev/null
  sleep "${3:-3}"
  xcrun simctl io "$id" screenshot --type=png "$out/$2.png" >/dev/null 2>&1
  sips -s format jpeg -s formatOptions 82 "$out/$2.png" --out "$out/$2.jpg" >/dev/null && unlink "$out/$2.png"
}

# The list of screens lives in the app, so a new screen gets its picture without a change here.
screens=$(sed -n '/static let all = \[/,/\]/p' "$here/App/Demo/DemoScreens.swift" | grep -o '"[a-z-]*"' | tr -d '"')
xcrun simctl launch "$id" "$bundle" -demo >/dev/null; sleep 5  # the first start is slow
for screen in $screens; do shoot "$screen" "$screen"; done

# Large type, for the screens with the most on them.
xcrun simctl ui "$id" content_size accessibility-large
for screen in setup editor voice network fixed settings bugs; do shoot "$screen" "large-$screen"; done
xcrun simctl ui "$id" content_size large
ls "$out"
