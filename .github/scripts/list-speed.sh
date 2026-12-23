#!/bin/bash
set -euo pipefail

root="$PWD"
out="$root/perf"
rm -rf "$out"
mkdir -p "$out"

fake_port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
fake_url="http://127.0.0.1:$fake_port"
python3 "$root/.github/e2e/fake_hub.py" --port "$fake_port" > "$out/fake-hub.log" 2>&1 &
fake=$!
trap 'kill "$fake" 2>/dev/null || true' EXIT

device=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
for runtime in sorted((name for name in devices if "iOS-" in name), reverse=True):
    for item in devices[runtime]:
        if item["name"] == "iPhone 17 Pro":
            print(item["udid"])
            sys.exit()
')
xcrun simctl boot "$device" || true
xcodebuild build -project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO \
  SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule GCC_OPTIMIZATION_LEVEL=s \
  -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO | xcbeautify --renderer github-actions
xcrun simctl bootstatus "$device" -b
xcrun simctl ui "$device" appearance dark
curl -sf --retry 20 --retry-connrefused --retry-delay 1 "$fake_url/health" >/dev/null

status=0
python3 "$root/.github/perf/list_speed.py" "$device" "$root/.build/Build/Products/Debug-iphonesimulator/Neron.app" "$fake_url" "$out" | tee "$out/speed.log" || status=$?
cat "$out/summary.md" >> "${GITHUB_STEP_SUMMARY:-/dev/null}" || true
cat "$out/summary.md" || true
exit "$status"
