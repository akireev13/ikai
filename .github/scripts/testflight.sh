#!/bin/bash
set -euo pipefail

platform="$1"
archive="$RUNNER_TEMP/Akai-$platform.xcarchive"
auth=(
  -allowProvisioningUpdates
  -authenticationKeyPath "$ASC_KEY_PATH"
  -authenticationKeyID "$ASC_KEY_ID"
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"
)

if [ "$platform" = iOS ]; then
  signing=(CODE_SIGNING_ALLOWED=NO)
else
  signing=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=-" DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
fi

xcodebuild archive \
  -project Akai.xcodeproj \
  -scheme Akai \
  -configuration Release \
  -destination "generic/platform=$platform" \
  -archivePath "$archive" \
  -clonedSourcePackagesDirPath .spm \
  "${signing[@]}" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  | xcbeautify --renderer github-actions

if [ "$platform" = iOS ]; then
  app=$(find "$archive/Products/Applications" -maxdepth 1 -name "*.app" | head -1)
  team=$(grep -m1 -o 'DEVELOPMENT_TEAM = [A-Z0-9]*' Akai.xcodeproj/project.pbxproj | awk '{print $3}')
  resolve() {
    sed "s/\$(AppIdentifierPrefix)/$team./g" "$1" > "$RUNNER_TEMP/$(basename "$1")"
    echo "$RUNNER_TEMP/$(basename "$1")"
  }
  for extension in "$app"/PlugIns/*.appex; do
    [ -e "$extension" ] || continue
    name=$(basename "$extension" .appex)
    if [ -f "$name/$name.entitlements" ]; then
      codesign --force --sign - --entitlements "$(resolve "$name/$name.entitlements")" --generate-entitlement-der "$extension"
    else
      codesign --force --sign - --generate-entitlement-der "$extension"
    fi
  done
  for name in NeronActivity NeronNotify; do
    if [ ! -d "$app/PlugIns/$name.appex" ]; then
      echo "::error::$name extension is missing from $app"
      exit 1
    fi
  done
  codesign --force --sign - --entitlements "$(resolve Akai/Akai-iOS.entitlements)" --generate-entitlement-der "$app"
  entitlements=$(codesign -d --entitlements - --xml "$app" 2>/dev/null || true)
  if [[ "$entitlements" != *aps-environment* ]]; then
    echo "::error::Push entitlement is missing from $app"
    exit 1
  fi
  if [[ "$entitlements" != *"$team.dev.kireyeu.ikai"* ]]; then
    echo "::error::Shared keychain group is missing from $app"
    exit 1
  fi
fi

if [ "$platform" = macOS ]; then
  app=$(find "$archive/Products/Applications" -maxdepth 1 -name "*.app" | head -1)
  push="$RUNNER_TEMP/Akai-macOS.entitlements"
  cp Akai/Akai.entitlements "$push"
  /usr/libexec/PlistBuddy -c "Add :com.apple.developer.aps-environment string development" "$push"
  codesign --force --sign - --entitlements "$push" --generate-entitlement-der "$app"
  entitlements=$(codesign -d --entitlements - --xml "$app" 2>/dev/null || true)
  if [[ "$entitlements" != *com.apple.developer.aps-environment* ]]; then
    echo "::error::Push entitlement is missing from $app"
    exit 1
  fi
fi

xcodebuild -exportArchive \
  -archivePath "$archive" \
  -exportOptionsPlist "$RUNNER_TEMP/ExportOptions.plist" \
  -exportPath "$RUNNER_TEMP/export-$platform" \
  "${auth[@]}" \
  | xcbeautify --renderer github-actions

echo "Uploaded $platform build $BUILD_NUMBER"
