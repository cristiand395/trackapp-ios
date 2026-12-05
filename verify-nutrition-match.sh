#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/Domain/NutritionMatch.swift \
  Tests/NutritionMatchRegression.swift \
  -o "$CHECK_DIR/nutrition-match-regression"

"$CHECK_DIR/nutrition-match-regression"
