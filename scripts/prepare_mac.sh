#!/usr/bin/env bash
set -euo pipefail
if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Run this through GitHub Actions on the xcode-27 runner (it needs Xcode)."
  exit 1
fi
xcodebuild -version
if ! command -v xcodegen > /dev/null 2>&1; then
  brew install xcodegen
fi
xcodegen generate --spec project.yml
mkdir -p build/logs build/artifacts
# Calculator engine tests: fractions, units, conversions, history.
swiftc ios/Engine/*.swift tests/main.swift tests/TrimTests.swift -o build/engine-tests
build/engine-tests | tee build/logs/engine-tests.log
