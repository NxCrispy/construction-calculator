#!/usr/bin/env bash
set -euo pipefail
build_number="$GITHUB_RUN_NUMBER.$GITHUB_RUN_ATTEMPT"
xcodebuild \
  -project BuildCalc.xcodeproj -scheme BuildCalc -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath build/BuildCalc.xcarchive \
  APP_BUNDLE_ID="$APP_BUNDLE_ID" APPLE_TEAM_ID="$APPLE_TEAM_ID" \
  APP_PROFILE_UUID="$APP_PROFILE_UUID" \
  CURRENT_PROJECT_VERSION="$build_number" \
  DEBUG_INFORMATION_FORMAT=dwarf-with-dsym \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Apple Distribution" \
  archive 2>&1 | tee build/logs/archive.log
codesign --verify --deep --strict build/BuildCalc.xcarchive/Products/Applications/BuildCalc.app
python3 scripts/export_options.py
xcodebuild -exportArchive \
  -archivePath build/BuildCalc.xcarchive \
  -exportOptionsPlist build/ExportOptions.plist \
  -exportPath build/export \
  2>&1 | tee build/logs/export.log
test -f build/export/BuildCalc.ipa
cp build/export/BuildCalc.ipa build/artifacts/BuildCalc.ipa
