#!/bin/bash
set -euo pipefail
root="$PWD"
probe="$root/.github/fileprobe"
out="$root/macprobe"
rm -rf "$out"; mkdir -p "$out"
port=18099
hub="http://127.0.0.1:$port"
python3 "$probe/slow.py" $port > "$out/server.log" 2>&1 &
server=$!
trap 'kill $server 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do curl -sf "$hub/sent" >/dev/null && break; sleep 0.3; done

viewer="Akai/UI/Shared/FileViewer"
work="$root/.fileprobe"; mkdir -p "$work/new" "$work/old"
cp "$viewer/FileTransfer.swift" "$viewer/FileViewerView.swift" "$work/new/"
for f in FileTransfer FileViewerView; do cp "$probe/old/$f.swift.txt" "$work/old/$f.swift"; done
cat > "$work/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>probe.file</string><key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict></dict></plist>
P
embed=(-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$work/Info.plist")
status=0
core() {
  local sdk=$1 target=$2 label=$3; shift 3
  for side in old new; do
    xcrun -sdk "$sdk" swiftc -swift-version 5 -parse-as-library -target "$target" "${embed[@]}" -o "$work/$label-$side" "$work/$side/FileTransfer.swift" "$probe/Stub.swift" "$probe/Main.swift"
    local code=0
    perl -e 'alarm shift; exec @ARGV' 120 "$@" "$work/$label-$side" "$hub" > "$out/core-$label-$side.txt" 2>&1 || code=$?
    echo "### $label $side: exit $code"; cat "$out/core-$label-$side.txt"
    if [ "$side" = new ] && [ "$code" != 0 ]; then status=1; fi
  done
}
swap() { cp "$work/$1/FileTransfer.swift" "$work/$1/FileViewerView.swift" "$viewer/"; }
flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO)
real() { echo $(( $(curl -s "$hub/sent?id=$1") / 1024 )); }

if [[ "${GITHUB_REF_NAME:-}" == *ios* ]]; then
  device=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
for runtime in sorted((r for r in devices if "iOS-" in r), reverse=True):
    for item in devices[runtime]:
        if item["name"] in ("iPhone 17 Pro", "iPhone 18 Pro"):
            print(item["udid"]); sys.exit()
')
  xcrun simctl boot "$device" || true
  xcrun simctl bootstatus "$device" -b
  core iphonesimulator arm64-apple-ios17.0-simulator ios xcrun simctl spawn "$device"
  xcrun simctl status_bar "$device" override --time 9:41 --batteryState charged --batteryLevel 100 || true
  for side in new old; do
    swap $side
    xcodebuild build "${flags[@]}" -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO | xcbeautify --quiet --renderer github-actions
    xcrun simctl uninstall "$device" dev.kireyeu.ikai || true
    xcrun simctl install "$device" .build/Build/Products/Debug-iphonesimulator/Neron.app
    xcrun simctl launch "$device" dev.kireyeu.ikai -AkaiDemo new; sleep 20
    for look in light dark; do
      [ "$side $look" = "old dark" ] && continue
      xcrun simctl terminate "$device" dev.kireyeu.ikai || true
      xcrun simctl ui "$device" appearance $look
      id="$side-$look"
      xcrun simctl launch "$device" dev.kireyeu.ikai -AkaiDemo chat -AkaiClaude on -AppleLanguages "(ru)" -AppleLocale ru_RU -AkaiFileProbe "$hub/plain?seconds=30&wait=6&id=$id"
      for n in $(seq 10 23); do
        sleep 2.5
        kb=$(real $id)
        xcrun simctl io "$device" screenshot "$out/ios-$id-$n-sent${kb}KB.png" >/dev/null 2>&1
      done
    done
  done
else
  core macosx arm64-apple-macos14.0 mac env
  for side in new old; do
    swap $side
    xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= CODE_SIGN_ENTITLEMENTS=.github/e2e/Akai-e2e.entitlements | xcbeautify --quiet --renderer github-actions
    id="$side-mac"
    .build/Build/Products/Debug/Neron.app/Contents/MacOS/Neron -AkaiDemo chat -AkaiClaude on -AppleLanguages "(ru)" -AppleLocale ru_RU -AkaiFileProbe "$hub/plain?seconds=30&wait=6&id=$id" > "$out/app-$side.log" 2>&1 &
    app=$!
    for n in $(seq 10 23); do
      sleep 2.5
      kb=$(real $id)
      screencapture -x "$out/$id-$n-sent${kb}KB.png" || true
    done
    kill $app 2>/dev/null || true
    rm -rf "$HOME/Library/Caches/dev.kireyeu.ikai/Files" "$HOME/Library/Containers/dev.kireyeu.ikai/Data/Library/Caches/Files" || true
  done
fi
{ echo "## File download probe"; grep -h "PASS\|FAIL\|FAILURES" "$out"/core-*-new.txt || true; } > "$out/summary.md"
ls "$out"
exit $status
