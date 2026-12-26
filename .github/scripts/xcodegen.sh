#!/usr/bin/env bash
# Fetches the pinned XcodeGen and makes Moth.xcodeproj.
set -euo pipefail
curl -fsSL --retry 3 -o "$RUNNER_TEMP/xcodegen.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/${XCODEGEN_VERSION}/xcodegen.zip"
unzip -q "$RUNNER_TEMP/xcodegen.zip" -d "$RUNNER_TEMP"
"$RUNNER_TEMP/xcodegen/bin/xcodegen" generate --spec project.yml --quiet
