#!/bin/bash
set -euo pipefail

platforms=${1:-both}
out="$PWD/screens"
mkdir -p "$out"
flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO)
fake_port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
hub="http://127.0.0.1:$fake_port"
fake=""

fake_stop() {
  if [ -n "$fake" ] && kill -0 "$fake" 2>/dev/null; then
    kill "$fake" 2>/dev/null || true
    wait "$fake" 2>/dev/null || true
  fi
  fake=""
}

fake_start() {
  fake_stop
  python3 "$PWD/.github/e2e/fake_hub.py" --port "$fake_port" --scenario "$1" --join >> "$out/fake-hub.log" 2>&1 &
  fake=$!
  for _ in $(seq 1 50); do
    curl -sf "$hub/health" >/dev/null && return 0
    sleep 0.2
  done
  echo "::warning::Fake hub did not start on $hub"
}

trap fake_stop EXIT

if [ "$platforms" != macos ]; then
  xcodebuild build "${flags[@]}" -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO | xcbeautify --renderer github-actions
  device=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
fallback = ""
for runtime in sorted(devices, reverse=True):
    if "iOS" not in runtime:
        continue
    for item in devices[runtime]:
        if item["name"] == "iPhone 17 Pro":
            print(item["udid"])
            sys.exit()
        if not fallback and item["name"].startswith("iPhone"):
            fallback = item["udid"]
print(fallback)
')
  xcrun simctl boot "$device" || true
  xcrun simctl bootstatus "$device" -b
  xcrun simctl install "$device" .build/Build/Products/Debug-iphonesimulator/Neron.app
  xcrun simctl status_bar "$device" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true
  xcrun simctl launch "$device" dev.kireyeu.ikai -AkaiDemo new
  sleep 25

  shot() {
    local name=$1 appearance=$2 screen=$3 claude=$4
    xcrun simctl ui "$device" appearance "$appearance"
    xcrun simctl terminate "$device" dev.kireyeu.ikai >/dev/null 2>&1 || true
    xcrun simctl launch "$device" dev.kireyeu.ikai -AkaiDemo "$screen" -AkaiClaude "$claude" -AppleLanguages "(ru)" -AppleLocale ru_RU
    sleep 8
    xcrun simctl io "$device" screenshot "$out/$name.png"
    for _ in 1 2 3 4; do
      [ "$(stat -f%z "$out/$name.png")" -gt 80000 ] && break
      sleep 6
      xcrun simctl io "$device" screenshot "$out/$name.png"
    done
  }

  runshot() {
    local name=$1 appearance=$2 chat=$3
    shift 3
    fake_start "${scenario:-shots}"
    xcrun simctl ui "$device" appearance "$appearance"
    xcrun simctl terminate "$device" dev.kireyeu.ikai >/dev/null 2>&1 || true
    xcrun simctl launch "$device" dev.kireyeu.ikai -AkaiHubURL "$hub" -AkaiHubKey screens -AkaiOpenChat "$chat" -AppleLanguages "(ru)" -AppleLocale ru_RU -pushNotifications '<false/>' "$@"
    sleep 10
    xcrun simctl io "$device" screenshot "$out/$name.png"
    for _ in 1 2 3 4; do
      [ "$(stat -f%z "$out/$name.png")" -gt 80000 ] && break
      sleep 6
      xcrun simctl io "$device" screenshot "$out/$name.png"
    done
  }

  projectshot() {
    local name=$1 appearance=$2
    shift 2
    fake_start projects-shots
    xcrun simctl ui "$device" appearance "$appearance"
    xcrun simctl terminate "$device" dev.kireyeu.ikai >/dev/null 2>&1 || true
    xcrun simctl launch "$device" dev.kireyeu.ikai -AkaiHubURL "$hub" -AkaiHubKey screens -AppleLanguages "(ru)" -AppleLocale ru_RU "$@"
    sleep 10
    xcrun simctl io "$device" screenshot "$out/$name.png"
    for _ in 1 2 3 4; do
      [ "$(stat -f%z "$out/$name.png")" -gt 80000 ] && break
      sleep 6
      xcrun simctl io "$device" screenshot "$out/$name.png"
    done
  }

  xcrun simctl list runtimes | tee "$out/runtimes.txt"
  quiet=(-pushNotifications '<false/>')
  shop=prj_shop0000000000000000000
  side=(-AkaiOpenChat ses_prices -AkaiShowSidebar 1 -sidebar.openProjects $shop)
  record() {
    local name=$1
    sleep 4
    set -m
    xcrun simctl io "$device" recordVideo --codec h264 --force "$out/$name.mp4" &
    local pid=$!
    set +m
    sleep 14
    kill -INT "$pid" || true
    for _ in $(seq 1 20); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 1
    done
    kill -9 "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  }
  projectshot iphone-project-chat-dark dark -AkaiOpenChat ses_prices "${quiet[@]}"
  record after-dark
  projectshot old-iphone-project-chat-dark dark -AkaiOpenChat ses_prices "${quiet[@]}" -AkaiOldGlass 1
  record before-dark
  projectshot iphone-project-chat light -AkaiOpenChat ses_prices "${quiet[@]}"
  projectshot old-iphone-project-chat light -AkaiOpenChat ses_prices "${quiet[@]}" -AkaiOldGlass 1
  projectshot iphone-projects-sidebar light "${side[@]}" "${quiet[@]}"
  projectshot iphone-projects-sidebar-dark dark "${side[@]}" "${quiet[@]}"
  projectshot iphone-project light -AkaiOpenProject $shop "${quiet[@]}"
  projectshot iphone-project-dark dark -AkaiOpenProject $shop "${quiet[@]}"
  shot iphone-markdown-top light markdown-top on
  shot iphone-markdown-top-dark dark markdown-top on
  fake_stop
  xcrun simctl terminate "$device" dev.kireyeu.ikai >/dev/null 2>&1 || true
  xcrun simctl shutdown "$device" || true
fi

if [ "$platforms" = ios ]; then
  ls -la "$out"
  exit 0
fi

xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= | xcbeautify --renderer github-actions
app="$PWD/.build/Build/Products/Debug/Neron.app"
containers="$HOME/Library/Containers/dev.kireyeu.ikai/Data/Documents"
plutil -extract CFBundleName raw "$app/Contents/Info.plist" | sed 's/^/CFBundleName: /'
plutil -extract CFBundleDisplayName raw "$app/Contents/Info.plist" | sed 's/^/CFBundleDisplayName: /'
for lang in en ru; do
  find "$app/Contents/Resources" -path "*$lang.lproj/InfoPlist.strings" -exec plutil -convert json -o - {} \; | sed "s/^/$lang InfoPlist.strings: /"
done

macshot() {
  local name=$1 screen=$2 size=$3 style=${4:-Light} claude=${5:-off}
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Neron" -AkaiDemo "$screen" -AkaiSnapshot "$name" -AkaiClaude "$claude" -AkaiWindow "$size" -AppleInterfaceStyle "$style" -AppleLanguages "(ru)" -AppleLocale ru_RU &
  capture "$name" $!
}

macshot_hub() {
  local name=$1 chat=$2 style=${3:-Light}
  shift $(($# < 3 ? $# : 3))
  fake_start "${scenario:-shots}"
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Neron" -AkaiHubURL "$hub" -AkaiHubKey screens -AkaiOpenChat "$chat" -AkaiSnapshot "$name" -AkaiWindow fit -AppleInterfaceStyle "$style" -AppleLanguages "(ru)" -AppleLocale ru_RU "$@" &
  capture "$name" $!
}

macshot_project() {
  local name=$1 style=$2
  shift 2
  fake_start projects-shots
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Neron" -AkaiHubURL "$hub" -AkaiHubKey screens -AkaiSnapshot "$name" -AkaiWindow fit -AppleInterfaceStyle "$style" -AppleLanguages "(ru)" -AppleLocale ru_RU "$@" &
  capture "$name" $!
}


macshot_browser() {
  local name=$1 style=$2 url=$3
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Neron" -AkaiDemo chat -AkaiClaude on -AkaiSnapshot "$name" -AkaiWindow fit -AkaiBrowse "$url" -AppleInterfaceStyle "$style" -AppleLanguages "(ru)" -AppleLocale ru_RU &
  capture "$name" $!
}

capture() {
  local name=$1 pid=$2
  local wid=""
  for _ in $(seq 1 30); do
    sleep 1
    wid=$(cat "$containers/$name.window" 2>/dev/null || cat "$HOME/Documents/$name.window" 2>/dev/null || true)
    [ -n "$wid" ] && break
  done
  sleep 1
  cat "$containers/$name.info" 2>/dev/null || cat "$HOME/Documents/$name.info" 2>/dev/null || true
  cp "$containers/$name.info" "$out/" 2>/dev/null || cp "$HOME/Documents/$name.info" "$out/" 2>/dev/null || true
  if [ -n "$wid" ]; then
    screencapture -x -o -l"$wid" "$out/$name.png" || screencapture -x "$out/$name.png"
  else
    echo "::warning::No window for $name"
  fi
  screencapture -x "$out/$name-screen.png" || true
  kill "$pid" 2>/dev/null || true
  sleep 1
}

macshot mac-markdown-top markdown-top fit Light on
macshot mac-markdown-top-dark markdown-top fit Dark on
for style in Light Dark; do
  macshot_project mac-project-$style $style -AkaiOpenProject prj_shop0000000000000000000 -pushNotifications '<false/>'
  macshot_project mac-project-chat-$style $style -AkaiOpenChat ses_prices -sidebar.openProjects prj_shop0000000000000000000 -pushNotifications '<false/>'
  macshot_project old-mac-project-$style $style -AkaiOpenProject prj_shop0000000000000000000 -pushNotifications '<false/>' -AkaiOldGlass 1
done
fake_stop

ls -la "$out"
