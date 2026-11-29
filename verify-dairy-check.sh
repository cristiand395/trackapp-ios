#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/Domain/DairyCheck.swift \
  Tests/DairyCheckRegression.swift \
  -o "$CHECK_DIR/dairy-check-regression"

"$CHECK_DIR/dairy-check-regression"
