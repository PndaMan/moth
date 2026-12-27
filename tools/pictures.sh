#!/bin/bash
# Photographs every screen on an iPhone simulator.
#   tools/pictures.sh <Moth.app> <folder> [simulator id]
set -euo pipefail
app=$1 out=$2 id=${3:-booted}
here=$(cd "$(dirname "$0")/.." && pwd)
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
mkdir -p "$out"
[ "$id" = booted ] || xcrun simctl bootstatus "$id" -b >/dev/null
xcrun simctl status_bar "$id" override --time 21:04 --batteryState charged --batteryLevel 80 --cellularBars 4 --wifiBars 3
xcrun simctl ui "$id" appearance dark
xcrun simctl spawn "$id" defaults write -g AppleLocale en_ZA
xcrun simctl install "$id" "$app"

shoot() { # screen, file
  # A busy machine can take a while to draw the first frame. An all-black picture is a small file: open it again.
  for wait in 5 8 12; do
    xcrun simctl launch --terminate-running-process "$id" "$bundle" -demo -screen "$1" >/dev/null
    sleep "$wait"
    xcrun simctl io "$id" screenshot --type=png "$out/$2.png" >/dev/null 2>&1
    [ "$(stat -f %z "$out/$2.png")" -gt 120000 ] && break
  done
  sips -s format jpeg -s formatOptions 82 "$out/$2.png" --out "$out/$2.jpg" >/dev/null && unlink "$out/$2.png"
}

# The list of screens lives in the app, so a new screen gets its picture without a change here.
screens=$(sed -n '/static let all = \[/,/\]/p' "$here/App/Demo/DemoScreens.swift" | grep -o '"[a-z-]*"' | tr -d '"')
xcrun simctl launch "$id" "$bundle" -demo >/dev/null; sleep 5  # the first start is slow
# The keyboard explains itself once on a new phone.
xcrun simctl spawn "$id" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
for screen in $screens; do shoot "$screen" "$screen"; done

# Large type, for the screens with the most on them.
xcrun simctl ui "$id" content_size accessibility-large
for screen in setup editor before-after network settings bugs bugs-long all-bugs-long bug-long filter-picked; do shoot "$screen" "large-$screen"; done
xcrun simctl ui "$id" content_size accessibility-extra-extra-extra-large
for screen in bugs-long all-bugs-long bug-long filter; do shoot "$screen" "largest-$screen"; done
xcrun simctl ui "$id" content_size large

# The narrowest iPhone that runs iOS 26, where a title has the least room.
runtime=$(xcrun simctl list devices -j | python3 -c '
import json, sys
print(next(r for r, ds in json.load(sys.stdin)["devices"].items() for d in ds if d["udid"] == sys.argv[1]))' "$id")
small=$(xcrun simctl create narrow com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation "$runtime")
main=$id id=$small
xcrun simctl boot "$id"; xcrun simctl bootstatus "$id" -b >/dev/null
xcrun simctl status_bar "$id" override --time 21:04 --batteryState charged --batteryLevel 80 --wifiBars 3
xcrun simctl ui "$id" appearance dark
xcrun simctl spawn "$id" defaults write -g AppleLocale en_ZA
xcrun simctl install "$id" "$app"
xcrun simctl launch "$id" "$bundle" -demo >/dev/null; sleep 8
for screen in bugs-long all-bugs-long bug-long all-bugs filter-picked bugs; do shoot "$screen" "narrow-$screen"; done
xcrun simctl ui "$id" content_size accessibility-extra-extra-extra-large
for screen in bugs-long all-bugs-long bug-long; do shoot "$screen" "narrow-largest-$screen"; done
xcrun simctl shutdown "$id"
id=$main
ls "$out"
