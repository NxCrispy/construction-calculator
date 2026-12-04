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
swiftc ios/Engine/*.swift tests/main.swift tests/TrimTests.swift tests/WallTests.swift tests/WallOpeningTests.swift tests/RoofBriefTests.swift tests/ConcreteTests.swift tests/PanelTests.swift tests/RoofTests.swift tests/RoofModelTests.swift tests/RoofFramingTests.swift tests/RoofLayoutTests.swift tests/RoofTraceTests.swift tests/RoofShapeTests.swift tests/SpacingTests.swift tests/SquareTests.swift tests/StairTests.swift tests/LayoutTests.swift -o build/engine-tests
build/engine-tests | tee build/logs/engine-tests.log
# Trim Designer: shared renderer and PDF export (writes sample drawings and PDFs for review).
swiftc ios/Engine/*.swift ios/Render/*.swift tests/render/*.swift -o build/trim-render
build/trim-render build/artifacts/trim | tee build/logs/trim-render.log
