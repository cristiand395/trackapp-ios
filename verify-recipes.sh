#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/Domain/RecipePlan.swift \
  Tests/RecipePlanRegression.swift \
  -o "$CHECK_DIR/recipes-regression"

"$CHECK_DIR/recipes-regression"
