#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/DesignSystem/Formatters.swift \
  TrackApp-IOS/Domain/LabMarkers.swift \
  TrackApp-IOS/Domain/LabIndices.swift \
  Tests/LabMathRegression.swift \
  -o "$CHECK_DIR/lab-math-regression"

"$CHECK_DIR/lab-math-regression"
