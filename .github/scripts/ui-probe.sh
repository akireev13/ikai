#!/bin/bash
set -euo pipefail
out="$PWD/probe"
mkdir -p "$out"
if [ "${2:-all}" = prepare ]; then
  device=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
for runtime in sorted((r for r in devices if "iOS-26" in r), reverse=True):
    for item in devices[runtime]:
        if item["name"] in ("iPhone 17 Pro", "iPhone 17"):
            print(item["udid"]); sys.exit()
')
  printf '%s' "$device" > .probe-device
  xcrun simctl boot "$device" || true
  flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO ENABLE_DEBUG_DYLIB=NO)
  xcodebuild build "${flags[@]}" -destination "platform=iOS Simulator,id=$device" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= | xcbeautify --renderer github-actions
  xcrun simctl bootstatus "$device" -b
  exit 0
fi
python3 .github/zash_tel.py "$PWD/.build/Build/Products/Debug-iphonesimulator/Neron.app" "$out" 2>&1 | tee "$out/log.txt"
cat "$out/summary.md" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
