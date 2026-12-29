#!/bin/bash
set -euo pipefail
out="$PWD/macprobe"
mkdir -p "$out" .kc
python3 - <<'P'
t = open("Shared/Keychain.swift").read()
open(".kc/Keychain.swift", "w").write(t[:t.index("enum CredentialStore")])
open(".kc/main.swift", "w").write("""
import Foundation
import Security
func say(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what) }
func text(_ a: String) -> String { Keychain.data(for: a).map { String(decoding: $0, as: UTF8.self) } ?? "-" }
let a = "proba"
Keychain.set(nil, for: a)
say(text(a) == "-", "empty")
say(Keychain.set(Data("one".utf8), for: a) && text(a) == "one", "add")
say(Keychain.set(Data("two two".utf8), for: a) && text(a) == "two two", "update in place")
let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Keychain.service, kSecAttrAccount as String: a]
SecItemDelete(query as CFDictionary)
var old = query
old[kSecValueData as String] = Data("old".utf8)
old[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
say(SecItemAdd(old as CFDictionary, nil) == errSecSuccess, "item from 1.18")
say(Keychain.set(Data("new".utf8), for: a) && text(a) == "new", "update of the item from 1.18")
say(Keychain.set(nil, for: a) && text(a) == "-", "remove")
say(Keychain.set(nil, for: a), "remove again")
""")
P
swiftc -swift-version 5 -o .kc/kc .kc/Keychain.swift .kc/main.swift && .kc/kc 2>&1 | tee "$out/keychain.txt" || true
flags=(-project Akai.xcodeproj -scheme Akai -configuration Debug -clonedSourcePackagesDirPath .spm -derivedDataPath .build COMPILER_INDEX_STORE_ENABLE=NO)
xcodebuild build "${flags[@]}" -destination "generic/platform=macOS" CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= | xcbeautify --renderer github-actions
app="$PWD/.build/Build/Products/Debug/Neron.app"
containers="$HOME/Library/Containers/dev.kireyeu.ikai/Data/Documents"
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


macshot() {
  local name=$1 helper=$2 style=$3 lang=$4 region=$5
  rm -f "$containers/$name.window" "$HOME/Documents/$name.window" "$containers/$name.info" "$HOME/Documents/$name.info"
  "$app/Contents/MacOS/Neron" -AkaiDemo mac-access-commands -ZashHelper "$helper" -AkaiSnapshot "$name" -AkaiClaude on -AkaiWindow fit -AppleInterfaceStyle "$style" -AppleLanguages "($lang)" -AppleLocale "$region" &
  capture "$name" $!
}
macshot older-ru older Light ru ru_RU
macshot older-ru-dark older Dark ru ru_RU
macshot older-en older Light en en_US
macshot missing-ru missing Light ru ru_RU
macshot ready-ru ready Light ru ru_RU
cp "$out/keychain.txt" "$out/summary.md"
rm -f "$out"/*-screen.png
