#!/usr/bin/env bash
set -euo pipefail
xcodebuild \
  -project BuildCalc.xcodeproj -scheme BuildCalc -configuration Debug \
  -destination "generic/platform=iOS Simulator" \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  build 2>&1 | tee build/logs/simulator-build.log
xcodebuild \
  -project BuildCalc.xcodeproj -scheme BuildCalc -configuration Debug \
  -destination "generic/platform=iOS" \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  build 2>&1 | tee build/logs/device-build.log
simulator_app="build/DerivedData/Build/Products/Debug-iphonesimulator/BuildCalc.app"
test -d "$simulator_app"
ditto -c -k --sequesterRsrc --keepParent "$simulator_app" build/artifacts/BuildCalc-simulator.zip
