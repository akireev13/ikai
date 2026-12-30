#!/bin/bash
set -euo pipefail

selection=${1:-all}
phase=${2:-all}
name=${3:-probe}
iterations=""
if [[ "$selection" == *--x[0-9]* ]]; then
  iterations=${selection##*--x}
  iterations=${iterations%%[!0-9]*}
fi
lazy=0
if [[ "$selection" == *--*lazy* ]] || [ "$name" = probe-old ]; then
  lazy=1
fi
film=1
if [[ "$selection" == *--*both* ]] || [[ "$selection" == *--*nofilm* ]]; then
  film=0
fi
if [[ "$selection" == *--film* ]]; then
  film=1
fi
selection=${selection%%--*}
root="$PWD"
probe="$root/.github/uiprobe"
out="$root/$name"
channel="$root/.$name-channel"
results="$root/.$name.xcresult"
rm -rf "$out" "$channel" "$results"
mkdir -p "$out" "$channel"

limited() {
  perl -e 'alarm shift; exec @ARGV' "$@"
}

available() {
  (cd "$probe/Tests" && ls ./*Probe.swift | sed 's|^\./||; s|\.swift$||' | tr '\n' ' ')
}

only=()
if [ "$selection" != all ]; then
  IFS='+' read -ra parts <<< "$selection"
  for part in "${parts[@]}"; do
    name=${part%%.*}
    method=""
    if [ "$name" != "$part" ]; then
      method=${part#*.}
    fi
    key=$(printf '%s' "$name" | tr -d '_-' | tr '[:upper:]' '[:lower:]')
    match=""
    for file in "$probe"/Tests/*Probe.swift; do
      base=$(basename "$file" .swift)
      short=$(printf '%s' "${base%Probe}" | tr '[:upper:]' '[:lower:]')
      full=$(printf '%s' "$base" | tr '[:upper:]' '[:lower:]')
      if [ "$key" = "$short" ] || [ "$key" = "$full" ]; then
        match=$base
      fi
    done
    if [ -z "$match" ]; then
      echo "::error::No probe class for '$part'. Available: $(available)"
      exit 1
    fi
    only+=("-only-testing:ProbeTests/$match${method:+/$method}")
  done
fi
echo "Selection: ${selection} -> ${only[*]+${only[*]}}"

if [ "$phase" != test ]; then
command -v xcodegen >/dev/null || brew install xcodegen
(cd "$probe" && xcodegen generate --quiet)
grep -o 'systemAttachmentLifetime = "[a-zA-Z]*"\|preferredScreenCaptureFormat = "[a-zA-Z]*"' "$probe"/UIProbe.xcodeproj/xcshareddata/xcschemes/UIProbe.xcscheme || true

flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO ENABLE_DEBUG_DYLIB=NO "OTHER_LDFLAGS=\$(inherited) -Wl,-stack_size,0x100000")
xcodebuild build "${flags[@]}" -destination "generic/platform=iOS Simulator" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= | xcbeautify --renderer github-actions

device=$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
def version(runtime):
    return [int(part) for part in runtime.rsplit("iOS-", 1)[-1].split("-") if part.isdigit()]
runtimes = sorted((runtime for runtime in devices if "iOS-" in runtime and devices[runtime]), key=version, reverse=True)
for name in ("iPhone 18 Pro", "iPhone 17 Pro", "iPhone 17", ""):
    for runtime in runtimes:
        for item in devices[runtime]:
            if item["name"] == name or not name and item["name"].startswith("iPhone"):
                print(item["udid"])
                sys.exit()
')
xcodebuild -version
xcrun simctl list devices available | grep -B40 "$device" | grep -E "^--|$device" | tail -2
echo "Simulator: $device"
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true
xcrun simctl ui "$device" appearance light

xcodebuild build-for-testing -project "$probe/UIProbe.xcodeproj" -scheme UIProbe -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$root/.build-probe" COMPILER_INDEX_STORE_ENABLE=NO | xcbeautify --renderer github-actions
printf '%s' "$device" > "$root/.probe-device"
fi
if [ "$phase" = prepare ]; then
  exit 0
fi
device=$(cat "$root/.probe-device")
limited 60 xcrun simctl uninstall "$device" dev.kireyeu.ikai || true
limited 120 xcrun simctl install "$device" .build/Build/Products/Debug-iphonesimulator/Neron.app
limited 120 xcrun simctl launch "$device" dev.kireyeu.ikai -AkaiDemo new || true
sleep 15
limited 60 xcrun simctl terminate "$device" dev.kireyeu.ikai || true

load=0
for _ in $(seq 1 24); do
  load=$(sysctl -n vm.loadavg | awk '{print int($2)}')
  [ "$load" -lt 15 ] && break
  sleep 10
done
echo "Load before the tests: $load"

scroll_log() {
  ls -t "$HOME/Library/Developer/CoreSimulator/Devices/$device"/data/Containers/Data/Application/*/Documents/probe-scroll.txt 2>/dev/null | head -1
}

serve() {
  local recorder=""
  stop_recording() {
    if [ -n "$recorder" ] && kill -0 "$recorder" 2>/dev/null; then
      kill -INT "$recorder" || true
      for _ in $(seq 1 80); do
        kill -0 "$recorder" 2>/dev/null || break
        sleep 0.1
      done
      if kill -0 "$recorder" 2>/dev/null; then
        echo "host: the recorder did not stop, killing it"
        kill -KILL "$recorder" || true
      fi
      wait "$recorder" || true
    fi
    recorder=""
  }
  while [ ! -e "$channel/quit" ]; do
    for request in "$channel"/*.req; do
      [ -e "$request" ] || continue
      command="" argument=""
      read -r command argument < "$request" || true
      argument=${argument//../}
      echo "host: $command $argument"
      case "$command" in
        appearance)
          limited 20 xcrun simctl ui "$device" appearance "$argument" || true
          sleep 1
          ;;
        record)
          if [ "$film" = 0 ]; then
            mv "$request" "${request%.req}.done"
            continue
          fi
          stop_recording
          mkdir -p "$(dirname "$out/$argument")"
          : > "$channel/record.log"
          xcrun simctl io "$device" recordVideo --codec h264 --force "$out/$argument.mp4" > "$channel/record.log" 2>&1 &
          recorder=$!
          for _ in $(seq 1 40); do
            if grep -q "Recording started" "$channel/record.log"; then
              break
            fi
            sleep 0.1
          done
          ;;
        stop)
          stop_recording
          ;;
        shot)
          mkdir -p "$(dirname "$out/$argument")"
          limited 20 xcrun simctl io "$device" screenshot "$out/$argument.png" >/dev/null 2>&1 || true
          ;;
        scrolllog)
          mkdir -p "$(dirname "$out/$argument")"
          cp "$(scroll_log)" "$out/$argument.txt" 2>/dev/null || : > "$out/$argument.txt"
          ;;
        frames)
          since=${argument##* }
          argument=${argument% *}
          mkdir -p "$(dirname "$out/$argument")"
          cp "$(scroll_log)" "$out/$argument.txt" 2>/dev/null || : > "$out/$argument.txt"
          python3 "$root/.github/e2e/scroll_frames.py" "$out/$argument.txt" "$since" "$out/$argument.report" || true
          ;;
        sample)
          mkdir -p "$(dirname "$out/$argument")"
          app_pid=$(pgrep -f '/Neron\.app/Neron( |$)' | head -1 || true)
          if [ -n "$app_pid" ]; then
            ps -o pid=,%cpu=,state= -p "$app_pid" > "$out/$argument.txt" 2>&1 || true
            sample "$app_pid" 3 -mayDie -file "$out/$argument-stack.txt" >> "$out/$argument.txt" 2>&1 || true
          else
            echo "no app process" > "$out/$argument.txt"
          fi
          ;;
      esac
      mv "$request" "${request%.req}.done"
    done
    sleep 0.1
  done
  stop_recording
}
serve &
server=$!

fake_port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
fake_url="http://127.0.0.1:$fake_port"
python3 "$root/.github/e2e/fake_hub.py" --port "$fake_port" > "$out/fake-hub.log" 2>&1 &
fake=$!
stop_fake() {
  if [ -n "${fake:-}" ] && kill -0 "$fake" 2>/dev/null; then
    kill "$fake" 2>/dev/null || true
    wait "$fake" 2>/dev/null || true
  fi
  fake=""
}
trap stop_fake EXIT
for _ in $(seq 1 50); do
  curl -sf "$fake_url/health" >/dev/null && break
  sleep 0.2
done
if curl -sf "$fake_url/health" >/dev/null; then
  echo "Fake hub: $fake_url"
else
  echo "::warning::Fake hub did not start on $fake_url"
  cat "$out/fake-hub.log" || true
fi

runner_ip=$(curl -s --max-time 10 https://api.ipify.org || true)
python3 "$root/.github/e2e/machine.py" "$device" "$out" > "$out/machine-errors.txt" 2>&1 &
monitor=$!
left=$((${PROBE_LIMIT:-1980} - SECONDS))
marker=".$name.xcresult"
(
  sleep "$((left > 300 ? left : 300))"
  echo "::error::The probe ran out of time, stopping the tests"
  touch "$out/out-of-time"
  pkill -INT -f "xcodebuild test-without-building.*$marker" || true
  sleep 25
  pkill -KILL -f "xcodebuild test-without-building.*$marker" || true
  sleep 5
  pkill -KILL -f "tee $out/test.log" || true
) &
watchdog=$!
diagnostics=()
if [[ "$(xcodebuild -help 2>&1)" == *collect-test-diagnostics* ]]; then
  diagnostics=(-collect-test-diagnostics never)
fi
set +e
TEST_RUNNER_PROBE_LAZY="$lazy" TEST_RUNNER_PROBE_CHANNEL="$channel" TEST_RUNNER_PROBE_OUT="$out" TEST_RUNNER_PROBE_HUB="$fake_url" \
TEST_RUNNER_PROBE_REAL_KEY="${AKAI_E2E_KEY:-}" TEST_RUNNER_PROBE_REAL_SERVER="${AKAI_E2E_SERVER:-}" TEST_RUNNER_PROBE_RUNNER_IP="$runner_ip" \
xcodebuild test-without-building \
  -project "$probe/UIProbe.xcodeproj" -scheme UIProbe \
  -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath "$root/.build-probe" \
  -resultBundlePath "$results" \
  -parallel-testing-enabled NO \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 720 \
  ${diagnostics[@]+"${diagnostics[@]}"} \
  ${iterations:+-test-iterations "$iterations"} \
  ${only[@]+"${only[@]}"} 2>&1 | tee "$out/test.log" | xcbeautify --renderer github-actions
status=${PIPESTATUS[0]}
set -e
pkill -P "$watchdog" 2>/dev/null || true
kill "$watchdog" 2>/dev/null || true

pkill -P "$monitor" 2>/dev/null || true
kill "$monitor" 2>/dev/null || true
touch "$channel/quit"
for _ in $(seq 1 60); do
  kill -0 "$server" 2>/dev/null || break
  sleep 1
done
kill -KILL "$server" 2>/dev/null || true
wait "$server" || true
find "$out" -name '*.mp4' -size +300M | while read -r film; do
  if avconvert --preset PresetMediumQuality --source "$film" --output "${film%.mp4}-small.mp4" < /dev/null > /dev/null 2>&1 && [ -s "${film%.mp4}-small.mp4" ]; then
    rm "$film"
  fi
done
stop_fake
container=$(limited 60 xcrun simctl get_app_container "$device" dev.kireyeu.ikai data 2>/dev/null || true)
if [ -n "$container" ] && ls "$container"/Documents/probe-browser-*.txt >/dev/null 2>&1; then
  mkdir -p "$out/BrowserProbe"
  cp "$container"/Documents/probe-browser-*.txt "$out/BrowserProbe/" || true
fi
if [ -n "$container" ] && [ -e "$container/Documents/probe-scroll.txt" ]; then
  mkdir -p "$out/ScrollProbe"
  cp "$container/Documents/probe-scroll.txt" "$out/ScrollProbe/" || true
fi

mkdir -p "$out/crashes"
find "$HOME/Library/Logs/DiagnosticReports" -name 'Akai*.ips' -exec cp {} "$out/crashes/" \; 2>/dev/null || true

if [ -d "$results" ]; then
  xcrun xcresulttool get test-results tests --path "$results" > "$out/tests.json" 2>/dev/null || true
  xcrun xcresulttool get test-results summary --path "$results" > "$out/summary.json" 2>/dev/null || true
  if [ -z "$(find "$out" -name '*.png' -print -quit)" ]; then
    xcrun xcresulttool export attachments --path "$results" --output-path "$out/attachments" || true
  fi
fi

find "$out" -type f | sort | sed "s|^$out/||"
exit "$status"
